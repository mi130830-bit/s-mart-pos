import pymysql

conn = pymysql.connect(
    host='192.168.1.201', user='admin', password='1234', database='sorborikan',
    charset='utf8mb4', cursorclass=pymysql.cursors.DictCursor
)
cur = conn.cursor()

def search(q):
    print(f"\nSearch: '{q}'")
    cur.execute("SELECT id, barcode, name, costPrice, retailPrice, stockQuantity FROM product WHERE isActive=1 AND name LIKE %s", (f"%{q}%",))
    for r in cur.fetchall():
        print(f"  [#{r['id']}] {r['name']} | ทุน: ฿{r['costPrice']} | ขาย: ฿{r['retailPrice']} | สต็อก: {r['stockQuantity']}")

print("=== ค้นหาแค้มรัดท่อ / กิ๊บจับท่อ 4\" ===")
search("แค้ม")
search("แคมป์")
search("กิ๊บ")
search("กิ๊ป")
search("รัดท่อ")
search("4\"")

print("\n=== ค้นหาบอลวาล์ว 2\" ===")
search("Lucky")
search("บอลวาล์ว 2")

print("\n=== ค้นหาสินค้าบิล 1 (ข้อต่อ, ข้องอ, ฝาครอบ) ===")
search("ข้องอ 1/2")
search("ข้องอ1/2")
search("ข้อต่อตรง 1")
search("ข้องอ 1\"")
search("ข้องอ 1.5")
search("ข้องอ 1.1/2")
search("ฝาครอบ 3")
