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
    cur.execute("SELECT id, name, stockQuantity, retailPrice FROM product WHERE name LIKE '%toa%' OR name LIKE '%ทีโอเอ%' LIMIT 10")
    print("TOA Products:", len(cur.fetchall()))
    
    cur.execute("SELECT id, name, stockQuantity, retailPrice FROM product WHERE name LIKE '%จระเข้%' OR name LIKE '%เกเตอร์%' LIMIT 10")
    rows = cur.fetchall()
    print("Jorakay/Gator Products:", len(rows))
    for r in rows[:5]:
        print(f"  - [{r['id']}] {r['name']} (Stock: {r['stockQuantity']})")

    cur.execute("SELECT id, name, stockQuantity, retailPrice FROM product WHERE name LIKE '%ปูน%' LIMIT 10")
    rows = cur.fetchall()
    print("Cement Products:", len(rows))
    for r in rows[:5]:
        print(f"  - [{r['id']}] {r['name']} (Stock: {r['stockQuantity']})")

conn.close()

