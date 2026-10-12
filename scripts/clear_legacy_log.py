import pymysql

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    cursorclass=pymysql.cursors.DictCursor,
    autocommit=True
)
cur = conn.cursor()
cur.execute("""
    UPDATE shop_work_logs
    SET stock_checked_at = NOW(),
        stock_check_note = 'Auto-cleared legacy unadjusted log from 2026-08-07'
    WHERE id = 1 AND stock_checked_at IS NULL
""")
print(f"Affected rows: {cur.rowcount}")

cur.execute("SELECT id, sync_id, stock_checked_at, stock_check_note FROM shop_work_logs WHERE id = 1")
print("Row 1 after update:", cur.fetchone())

cur.execute("SELECT COUNT(*) as pending_count FROM shop_work_logs WHERE stock_checked_at IS NULL")
print("Remaining pending work logs:", cur.fetchone()['pending_count'])
conn.close()

