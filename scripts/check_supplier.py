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
    if any(k in name for k in ['สห', 'ปลื้ม', 'สุริย', 'อารี', 'DSAI', 'ไพพ์']):
        print(s)

print("\n=== All Suppliers (first 30) ===")
for s in sups[:30]:
    print(f"ID {s['id']}: {s['name']}")
