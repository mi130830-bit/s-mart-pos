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
    # 1. Total Sales in August 2026 (Excluding cancelled)
    cur.execute("""
        SELECT 
            COUNT(id) as total_bills,
            COALESCE(SUM(grandTotal), 0) as total_sales
        FROM `order`
        WHERE status != 'CANCELLED' 
          AND MONTH(createdAt) = 8 AND YEAR(createdAt) = 2026
    """)
    sales_res = cur.fetchone()
    print("August 2026 Sales:", sales_res)

    # 2. Purchase Orders (Stock In / รับของเข้า) in August 2026
    cur.execute("""
        SELECT 
            COUNT(id) as total_pos,
            COALESCE(SUM(totalAmount), 0) as total_po_amount,
            COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) as paid_amount,
            COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) as unpaid_amount
        FROM purchase_order
        WHERE status != 'CANCELLED'
          AND MONTH(createdAt) = 8 AND YEAR(createdAt) = 2026
    """)
    po_res = cur.fetchone()
    print("\nAugust 2026 PO / Stock In:", po_res)

    # 3. Check purchase orders with status = 'RECEIVED' or status != 'DRAFT'
    cur.execute("""
        SELECT status, isPaid, COUNT(id) as cnt, SUM(totalAmount) as sum_amt
        FROM purchase_order
        WHERE MONTH(createdAt) = 8 AND YEAR(createdAt) = 2026
        GROUP BY status, isPaid
    """)
    print("\nPO by status in August 2026:")
    for r in cur.fetchall():
        print("  -", r)

conn.close()

