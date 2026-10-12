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
    cur.execute("DESCRIBE `order`")
    print("Order columns:", [r['Field'] for r in cur.fetchall()])

    cur.execute("DESCRIBE `purchase_order`")
    print("\nPO columns:", [r['Field'] for r in cur.fetchall()])

    # Check purchase orders matching image 2 (where total was 346,952.49)
    cur.execute("""
        SELECT id, documentNo, supplierId, totalAmount, isPaid, status, createdAt
        FROM purchase_order
        WHERE MONTH(createdAt) = 8 AND YEAR(createdAt) = 2026
        ORDER BY createdAt DESC
    """)
    rows = cur.fetchall()
    print(f"\nPO rows in August: {len(rows)}")
    total_all = sum(float(r['totalAmount']) for r in rows)
    paid = sum(float(r['totalAmount']) for r in rows if r['isPaid'] == 1)
    unpaid = sum(float(r['totalAmount']) for r in rows if r['isPaid'] == 0)
    print(f"Total: {total_all}, Paid: {paid}, Unpaid: {unpaid}")

conn.close()

