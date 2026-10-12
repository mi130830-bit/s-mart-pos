import pymysql

conn = pymysql.connect(
    host='192.168.1.201', user='admin', password='1234', database='sorborikan',
    cursorclass=pymysql.cursors.DictCursor
)
cur = conn.cursor()
cur.execute('SELECT * FROM supplier LIMIT 1')
sample = cur.fetchone()
print("Supplier columns:", list(sample.keys()) if sample else "No rows")

cur.execute('SELECT * FROM supplier')
sups = cur.fetchall()

print("=== Search Results for Suppliers ===")
for s in sups:
    name = s.get('name') or ''
    if any(k in name for k in ['à¸ªà¸«', 'à¸›à¸¥à¸·à¹‰à¸¡', 'à¸ªà¸¸à¸£à¸´à¸¢', 'à¸­à¸²à¸£à¸µ', 'DSAI', 'à¹„à¸žà¸žà¹Œ']):
        print(s)

print("\n=== All Suppliers (first 30) ===")
for s in sups[:30]:
    print(f"ID {s['id']}: {s['name']}")

