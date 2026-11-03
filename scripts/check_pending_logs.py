import pymysql

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    cursorclass=pymysql.cursors.DictCursor
)
cur = conn.cursor()
cur.execute("DESCRIBE shop_work_logs")
cols = cur.fetchall()
for c in cols:
    print(c['Field'], c['Type'], c['Null'], c['Key'], c['Default'])

cur.execute("SELECT * FROM shop_work_logs WHERE stock_checked_at IS NULL")
rows = cur.fetchall()
print(f"\nTotal pending rows: {len(rows)}")
for r in rows:
    print(r)
conn.close()

