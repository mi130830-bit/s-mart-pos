import pymysql

conn = pymysql.connect(
    host='192.168.1.201', user='admin', password='1234', database='sorborikan',
    charset='utf8mb4', cursorclass=pymysql.cursors.DictCursor
)
cur = conn.cursor()

def search(q):
    print(f"\n--- Search query: '{q}' ---")
    cur.execute("SELECT id, barcode, name, costPrice, retailPrice, stockQuantity FROM product WHERE isActive=1 AND name LIKE %s", (f"%{q}%",))
    rows = cur.fetchall()
    for r in rows:
        print(f"  [#{r['id']}] {r['name']} | ทุน: ฿{r['costPrice']} | ขาย: ฿{r['retailPrice']} | สต็อก: {r['stockQuantity']}")
    if not rows:
        print("  (ไม่พบรายการ)")

print("=== 1. สินค้า DSAI ทั้งหมด ===")
search("DSAI")

print("\n=== 2. แค้มป์ / กิ๊บ / รัดท่อ ===")
search("แค้ม")
search("แคมป์")
search("กิ๊บ")
search("กิ๊ป")
search("รัดท่อ")
search("ก้ามปู")

print("\n=== 3. ฝาครอบ ===")
search("ฝาครอบ")

print("\n=== 4. ข้อต่อตรง / ข้องอ ===")
search("ข้อต่อตรง")
search("ข้องอ")
