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
    cur.execute("SHOW TABLES")
    tables = [list(r.values())[0] for r in cur.fetchall()]
    print("Tables in sorborikan:", [t for t in tables if any(k in t for k in ['order', 'purchase', 'stock', 'receive', 'in'])])

    # Check sales in August 2026
    cur.execute("""
        SELECT COUNT(id) as total_bills, COALESCE(SUM(grandTotal), 0) as total_sales
        FROM `order`
        WHERE status != 'CANCELLED' AND MONTH(createdAt) = 8 AND YEAR(createdAt) = 2026
    """)
    print("\nAugust 2026 Sales:", cur.fetchall())

    # Check purchase_order in August 2026
    cur.execute("""
        SELECT 
            COUNT(id) as total_pos,
            COALESCE(SUM(totalAmount), 0) as total_purchase,
            COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) as total_paid,
            COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) as total_unpaid
        FROM purchase_order
        WHERE status != 'CANCELLED' AND MONTH(createdAt) = 8 AND YEAR(createdAt) = 2026
    """)
    print("\nAugust 2026 Purchase Orders:", cur.fetchall())

conn.close()

