import pymysql

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    charset='utf8mb4',
    cursorclass=pymysql.cursors.DictCursor
)

with conn.cursor() as cur:
    sql = """
        SELECT p.id, p.barcode, p.name, p.stockQuantity, p.retailPrice, p.costPrice, p.createdAt
        FROM product p
        WHERE p.name LIKE '%à¸ªà¸µà¸œà¸ªà¸¡%' 
          AND p.isActive = 1 
          AND p.deletedAt IS NULL
          AND NOT EXISTS (SELECT 1 FROM orderitem oi WHERE oi.productId = p.id)
          AND NOT EXISTS (SELECT 1 FROM purchase_order_item poi WHERE poi.productId = p.id)
          AND NOT EXISTS (SELECT 1 FROM stockledger sl WHERE sl.productId = p.id)
        ORDER BY p.id DESC
    """
    cur.execute(sql)
    rows = cur.fetchall()
    print(f"Total unlinked 'à¸ªà¸µà¸œà¸ªà¸¡' to deactivate: {len(rows)}")
    for r in rows[:15]:
        print(f"  [{r['id']}] {r['name']} | Barcode: {r['barcode']} | Created: {r['createdAt']}")

    # Check non-beger if any
    non_beger = [r for r in rows if 'beger' not in r['name'].lower() and 'à¹€à¸šà¹€à¸¢à¸­à¸£à¹Œ' not in r['name'].lower()]
    print(f"Non-beger among unlinked: {len(non_beger)}")
    for r in non_beger:
        print(f"  [Non-Beger] [{r['id']}] {r['name']}")

conn.close()

