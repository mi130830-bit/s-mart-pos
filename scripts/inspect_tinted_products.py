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
    # 1. Check all products with 'สีผสม'
    cur.execute("""
        SELECT id, name, barcode, retailPrice, stockQuantity, isActive, deletedAt
        FROM product
        WHERE name LIKE '%สีผสม%'
        ORDER BY id ASC
    """)
    rows = cur.fetchall()
    print(f"Total products with 'สีผสม': {len(rows)}")

    # 2. Check how many of them have been ordered in orderitem
    cur.execute("""
        SELECT p.id, p.name, COUNT(oi.id) as order_count, SUM(oi.quantity) as total_sold
        FROM product p
        JOIN orderitem oi ON p.id = oi.productId
        WHERE p.name LIKE '%สีผสม%'
        GROUP BY p.id, p.name
    """)
    sold_rows = cur.fetchall()
    print(f"Products with 'สีผสม' that have order history in orderitem: {len(sold_rows)}")
    for r in sold_rows[:10]:
        print(f"  - [{r['id']}] {r['name']} | Orders: {r['order_count']} | Sold Qty: {r['total_sold']}")

    # 3. Check Base products (เบส A, B, C, D)
    cur.execute("""
        SELECT id, name, stockQuantity, retailPrice, isActive
        FROM product
        WHERE (name LIKE '%เบส%' OR name LIKE '%base%')
    """)
    base_rows = cur.fetchall()
    print(f"\nBase products (NOT to be deleted): {len(base_rows)}")
    for r in base_rows:
        print(f"  - [{r['id']}] {r['name']} | Stock: {r['stockQuantity']}")

conn.close()

