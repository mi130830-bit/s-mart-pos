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
    # Check purchase orders in August
    cur.execute("""
        SELECT 
            status, isPaid, COUNT(id) as cnt, SUM(totalAmount) as total
        FROM purchase_order
        WHERE createdAt >= '2026-08-01 00:00:00' AND createdAt <= '2026-08-31 23:59:59'
        GROUP BY status, isPaid
    """)
    for r in cur.fetchall():
        print("PO breakdown:", r)

    # Let's check status IN ('DRAFT', 'ORDERED', 'RECEIVED') or date filter
    cur.execute("""
        SELECT 
            COALESCE(SUM(totalAmount), 0) as total,
            COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) as paid,
            COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) as unpaid
        FROM purchase_order
        WHERE createdAt >= '2026-08-01 00:00:00' AND createdAt <= '2026-08-31 23:59:59'
          AND status != 'CANCELLED'
    """)
    print("\nAll non-cancelled August POs:", cur.fetchone())

    # Check if there are POs from specific supplier or status
    cur.execute("""
        SELECT id, documentNo, totalAmount, isPaid, status, createdAt
        FROM purchase_order
        WHERE createdAt >= '2026-08-01 00:00:00' AND createdAt <= '2026-08-31 23:59:59'
        ORDER BY createdAt DESC
    """)
    rows = cur.fetchall()
    print(f"\nTotal PO rows: {len(rows)}")
    for r in rows:
        print(f"  [{r['id']}] {r['documentNo']} | ฿{r['totalAmount']} | isPaid={r['isPaid']} | status={r['status']} | {r['createdAt']}")

conn.close()

