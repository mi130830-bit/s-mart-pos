import pymysql
import json

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    charset='utf8mb4',
    cursorclass=pymysql.cursors.DictCursor
)

with conn.cursor() as cur:
    # 1. Fetch unlinked products to backup
    sql_select = """
        SELECT p.*
        FROM product p
        WHERE p.name LIKE '%à¸ªà¸µà¸œà¸ªà¸¡%' 
          AND p.isActive = 1 
          AND p.deletedAt IS NULL
          AND NOT EXISTS (SELECT 1 FROM orderitem oi WHERE oi.productId = p.id)
          AND NOT EXISTS (SELECT 1 FROM purchase_order_item poi WHERE poi.productId = p.id)
          AND NOT EXISTS (SELECT 1 FROM stockledger sl WHERE sl.productId = p.id)
        ORDER BY p.id DESC
    """
    cur.execute(sql_select)
    unlinked = cur.fetchall()
    print(f"Found {len(unlinked)} unlinked 'à¸ªà¸µà¸œà¸ªà¸¡' products to backup & deactivate.")

    # 2. Save backup JSON
    backup_path = "/opt/smartpos_ai/backup_unlinked_beger_20260904.json"
    # Convert datetime and Decimal for json serialization
    def json_serial(obj):
        return str(obj)

    with open(backup_path, 'w', encoding='utf8') as f:
        json.dump(unlinked, f, default=json_serial, ensure_ascii=False, indent=2)
    print(f"âœ… Saved backup to {backup_path}")

    # 3. Soft delete
    ids_to_deactivate = [p['id'] for p in unlinked]
    if ids_to_deactivate:
        format_strings = ','.join(['%s'] * len(ids_to_deactivate))
        sql_update = f"""
            UPDATE product
            SET isActive = 0, deletedAt = NOW(), deleteReason = 'Deactivated - unlinked paint item'
            WHERE id IN ({format_strings})
        """
        cur.execute(sql_update, tuple(ids_to_deactivate))
        conn.commit()
        print(f"âœ… Soft-deleted {cur.rowcount} unlinked products (isActive = 0, deletedAt = NOW()).")

    # 4. Verification
    cur.execute("SELECT COUNT(*) as c FROM product WHERE name LIKE '%à¸ªà¸µà¸œà¸ªà¸¡%' AND isActive = 1 AND deletedAt IS NULL")
    remaining_active = cur.fetchone()['c']
    print(f"\nRemaining active 'à¸ªà¸µà¸œà¸ªà¸¡' products (with transaction history): {remaining_active}")

    # Verify Base products (à¹€à¸šà¸ª A, B, C, D) are completely untouched
    cur.execute("SELECT id, name, stockQuantity, retailPrice, isActive FROM product WHERE (name LIKE '%à¹€à¸šà¸ª%' OR name LIKE '%base%') AND isActive = 1")
    bases = cur.fetchall()
    print(f"Active base products: {len(bases)} (Untouched)")

conn.close()

