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
        print(f"  [#{r['id']}] {r['name']} | à¸—à¸¸à¸™: à¸¿{r['costPrice']} | à¸‚à¸²à¸¢: à¸¿{r['retailPrice']} | à¸ªà¸•à¹‡à¸­à¸: {r['stockQuantity']}")

print("=== à¸„à¹‰à¸™à¸«à¸²à¹à¸„à¹‰à¸¡à¸£à¸±à¸”à¸—à¹ˆà¸­ / à¸à¸´à¹Šà¸šà¸ˆà¸±à¸šà¸—à¹ˆà¸­ 4\" ===")
search("à¹à¸„à¹‰à¸¡")
search("à¹à¸„à¸¡à¸›à¹Œ")
search("à¸à¸´à¹Šà¸š")
search("à¸à¸´à¹Šà¸›")
search("à¸£à¸±à¸”à¸—à¹ˆà¸­")
search("4\"")

print("\n=== à¸„à¹‰à¸™à¸«à¸²à¸šà¸­à¸¥à¸§à¸²à¸¥à¹Œà¸§ 2\" ===")
search("Lucky")
search("à¸šà¸­à¸¥à¸§à¸²à¸¥à¹Œà¸§ 2")

print("\n=== à¸„à¹‰à¸™à¸«à¸²à¸ªà¸´à¸™à¸„à¹‰à¸²à¸šà¸´à¸¥ 1 (à¸‚à¹‰à¸­à¸•à¹ˆà¸­, à¸‚à¹‰à¸­à¸‡à¸­, à¸à¸²à¸„à¸£à¸­à¸š) ===")
search("à¸‚à¹‰à¸­à¸‡à¸­ 1/2")
search("à¸‚à¹‰à¸­à¸‡à¸­1/2")
search("à¸‚à¹‰à¸­à¸•à¹ˆà¸­à¸•à¸£à¸‡ 1")
search("à¸‚à¹‰à¸­à¸‡à¸­ 1\"")
search("à¸‚à¹‰à¸­à¸‡à¸­ 1.5")
search("à¸‚à¹‰à¸­à¸‡à¸­ 1.1/2")
search("à¸à¸²à¸„à¸£à¸­à¸š 3")

