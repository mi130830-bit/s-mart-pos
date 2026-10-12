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
        print(f"  [#{r['id']}] {r['name']} | à¸—à¸¸à¸™: à¸¿{r['costPrice']} | à¸‚à¸²à¸¢: à¸¿{r['retailPrice']} | à¸ªà¸•à¹‡à¸­à¸: {r['stockQuantity']}")
    if not rows:
        print("  (à¹„à¸¡à¹ˆà¸žà¸šà¸£à¸²à¸¢à¸à¸²à¸£)")

print("=== à¸„à¹‰à¸™à¸«à¸²à¸ªà¸´à¸™à¸„à¹‰à¸²à¹ƒà¸™ POS à¸—à¸µà¹ˆà¹€à¸à¸µà¹ˆà¸¢à¸§à¸‚à¹‰à¸­à¸‡à¸à¸±à¸šà¸šà¸´à¸¥à¸—à¸±à¹‰à¸‡ 3 à¹ƒà¸š ===")
# Bill 3: à¸à¸´à¹Šà¸š / à¹à¸„à¹‰à¸¡à¸£à¸±à¸”à¸—à¹ˆà¸­ 4"
search_prod("4\"")
search_prod("à¸à¸´à¹Šà¸š")
search_prod("à¸à¸´à¹Šà¸›")
search_prod("à¹à¸„à¹‰à¸¡")
search_prod("à¹à¸„à¸¡à¸›à¹Œ")
search_prod("à¸£à¸±à¸”à¸—à¹ˆà¸­")

# Bill 2: à¸šà¸­à¸¥à¸§à¸²à¸¥à¹Œà¸§ 2"
search_prod("à¸šà¸­à¸¥à¸§à¸²à¸¥à¹Œà¸§ 2")
search_prod("à¸šà¸­à¸¥à¸§à¸²à¸¥à¹Œà¸§2")
search_prod("LUCKY")

# Bill 1: à¸‚à¹‰à¸­à¸•à¹ˆà¸­ / à¸‚à¹‰à¸­à¸‡à¸­ / à¸à¸²à¸„à¸£à¸­à¸š
search_prod("à¸‚à¹‰à¸­à¸‡à¸­ 1/2")
search_prod("à¸‚à¹‰à¸­à¸‡à¸­1/2")
search_prod("à¸‚à¹‰à¸­à¸•à¹ˆà¸­à¸•à¸£à¸‡ 1\"")
search_prod("à¸‚à¹‰à¸­à¸•à¹ˆà¸­à¸•à¸£à¸‡1\"")
search_prod("à¸‚à¹‰à¸­à¸‡à¸­ 1\"")
search_prod("à¸‚à¹‰à¸­à¸‡à¸­1\"")
search_prod("à¸‚à¹‰à¸­à¸‡à¸­ 1.5")
search_prod("à¸‚à¹‰à¸­à¸‡à¸­ 1.1/2")
search_prod("à¸à¸²à¸„à¸£à¸­à¸š 3")
search_prod("à¸à¸²à¸„à¸£à¸­à¸š3")

