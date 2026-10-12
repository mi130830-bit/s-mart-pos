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
    cur.execute("DESCRIBE product")
    for r in cur.fetchall():
        print(f"  {r['Field']}: {r['Type']}")

    print("\nSample tinted products:")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice, stockQuantity, isActive, deletedAt FROM product WHERE name LIKE '%สีผสม%' LIMIT 10")
    for r in cur.fetchall():
        print("  ", r)

conn.close()

