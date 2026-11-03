import pymysql

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    cursorclass=pymysql.cursors.DictCursor
)

try:
    with conn.cursor() as cur:
        cur.execute("DESCRIBE shop_work_logs")
        cols = cur.fetchall()
        print("Columns:", [c['Field'] for c in cols])
        cur.execute("""
            SELECT * 
            FROM shop_work_logs 
            WHERE stock_checked_at IS NULL 
            ORDER BY id DESC LIMIT 5
        """)
        rows = cur.fetchall()
        print("=== UNCHECKED SHOP WORK LOGS ===")
        print(f"Total count unchecked: {len(rows)}")
        for r in rows:
            print(r)
finally:
    conn.close()


