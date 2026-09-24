import pymysql

conn = pymysql.connect(
    host='192.168.1.201', user='admin', password='1234', database='sorborikan',
    cursorclass=pymysql.cursors.DictCursor
)
cur = conn.cursor()

def search_prod(query):
    print(f"\n--- Search query: '{query}' ---")
    cur.execute("SELECT id, barcode, name, costPrice, retailPrice, stockQuantity, unitId FROM product WHERE name LIKE %s AND isActive = 1", (f"%{query}%",))
    rows = cur.fetchall()
    for r in rows[:15]:
        print(f"  [#{r['id']}] {r['name']} | ทุน: ฿{r['costPrice']} | ขาย: ฿{r['retailPrice']} | สต็อก: {r['stockQuantity']}")
    if not rows:
        print("  (ไม่พบรายการ)")

print("=== ค้นหาสินค้าใน POS ที่เกี่ยวข้องกับบิลทั้ง 3 ใบ ===")
# Bill 3: กิ๊บ / แค้มรัดท่อ 4"
search_prod("4\"")
search_prod("กิ๊บ")
search_prod("กิ๊ป")
search_prod("แค้ม")
search_prod("แคมป์")
search_prod("รัดท่อ")

# Bill 2: บอลวาล์ว 2"
search_prod("บอลวาล์ว 2")
search_prod("บอลวาล์ว2")
search_prod("LUCKY")

# Bill 1: ข้อต่อ / ข้องอ / ฝาครอบ
search_prod("ข้องอ 1/2")
search_prod("ข้องอ1/2")
search_prod("ข้อต่อตรง 1\"")
search_prod("ข้อต่อตรง1\"")
search_prod("ข้องอ 1\"")
search_prod("ข้องอ1\"")
search_prod("ข้องอ 1.5")
search_prod("ข้องอ 1.1/2")
search_prod("ฝาครอบ 3")
search_prod("ฝาครอบ3")
