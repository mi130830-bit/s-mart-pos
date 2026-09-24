import pymysql

conn = pymysql.connect(
    host='192.168.1.201', user='admin', password='1234', database='sorborikan',
    charset='utf8mb4', cursorclass=pymysql.cursors.DictCursor
)
cur = conn.cursor()
for word in ['แค้ม', 'แคม', 'กิ๊บ', 'กิ๊ป', 'กิ๊ฟ', 'รัดท่อ', 'ก้ามปู', 'ต่อตรง']:
    cur.execute('SELECT id, name, costPrice, retailPrice, stockQuantity FROM product WHERE isActive=1 AND name LIKE %s', (f'%{word}%',))
    rows = cur.fetchall()
    print(f"\n=== {word} ({len(rows)} รายการ) ===")
    for r in rows:
        print(f"  [#{r['id']}] {r['name']} | ทุน: ฿{r['costPrice']} | ขาย: ฿{r['retailPrice']} | สต็อก: {r['stockQuantity']}")
