import pymysql

conn = pymysql.connect(
    host='192.168.1.201', user='admin', password='1234', database='sorborikan',
    charset='utf8mb4', cursorclass=pymysql.cursors.DictCursor
)
cur = conn.cursor()
cur.execute('''
    SELECT id, barcode, name, costPrice, retailPrice, stockQuantity 
    FROM product 
    WHERE isActive=1 AND (
        name LIKE '%แค้ม%' 
        OR name LIKE '%แคมป์%' 
        OR name LIKE '%กิ๊บ%' 
        OR name LIKE '%กิ๊ป%' 
        OR name LIKE '%ก้ามปู%' 
        OR name LIKE '%รัดท่อ%'
    )
''')
rows = cur.fetchall()
print(f"Total found: {len(rows)}")
for r in rows:
    print(f"  [#{r['id']}] {r['name']} | ทุน: ฿{r['costPrice']} | ขาย: ฿{r['retailPrice']} | สต็อก: {r['stockQuantity']}")
