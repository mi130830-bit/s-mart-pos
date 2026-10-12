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
    print("--- Unpaid Purchase Orders by Supplier (à¹€à¸ˆà¹‰à¸²à¸«à¸™à¸µà¹‰à¸à¸²à¸£à¸„à¹‰à¸²à¸„à¹‰à¸²à¸‡à¸ˆà¹ˆà¸²à¸¢) ---")
    cur.execute("""
        SELECT 
            s.id, s.name, COUNT(po.id) as unpaid_pos,
            COALESCE(SUM(po.totalAmount), 0) as total_unpaid_amount
        FROM purchase_order po
        JOIN supplier s ON po.supplierId = s.id
        WHERE po.isPaid = 0 AND po.status != 'CANCELLED'
        GROUP BY s.id, s.name
        ORDER BY total_unpaid_amount DESC
        LIMIT 10;
    """)
    rows = cur.fetchall()
    for r in rows:
        print(f"â€¢ {r['name']}: à¸„à¹‰à¸²à¸‡à¸ˆà¹ˆà¸²à¸¢ {r['unpaid_pos']} à¹ƒà¸š | à¸¢à¸­à¸”à¸„à¹‰à¸²à¸‡ à¸¿{r['total_unpaid_amount']:,.2f}")

conn.close()

