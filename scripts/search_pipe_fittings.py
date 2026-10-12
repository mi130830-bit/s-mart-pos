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
        print(f"  [#{r['id']}] {r['name']} | à¸—à¸¸à¸™: à¸¿{r['costPrice']} | à¸‚à¸²à¸¢: à¸¿{r['retailPrice']} | à¸ªà¸•à¹‡à¸­à¸: {r['stockQuantity']}")
    if not rows:
        print("  (à¹„à¸¡à¹ˆà¸žà¸šà¸£à¸²à¸¢à¸à¸²à¸£)")

print("=== 1. à¸ªà¸´à¸™à¸„à¹‰à¸² DSAI à¸—à¸±à¹‰à¸‡à¸«à¸¡à¸” ===")
search("DSAI")

print("\n=== 2. à¹à¸„à¹‰à¸¡à¸›à¹Œ / à¸à¸´à¹Šà¸š / à¸£à¸±à¸”à¸—à¹ˆà¸­ ===")
search("à¹à¸„à¹‰à¸¡")
search("à¹à¸„à¸¡à¸›à¹Œ")
search("à¸à¸´à¹Šà¸š")
search("à¸à¸´à¹Šà¸›")
search("à¸£à¸±à¸”à¸—à¹ˆà¸­")
search("à¸à¹‰à¸²à¸¡à¸›à¸¹")

print("\n=== 3. à¸à¸²à¸„à¸£à¸­à¸š ===")
search("à¸à¸²à¸„à¸£à¸­à¸š")

print("\n=== 4. à¸‚à¹‰à¸­à¸•à¹ˆà¸­à¸•à¸£à¸‡ / à¸‚à¹‰à¸­à¸‡à¸­ ===")
search("à¸‚à¹‰à¸­à¸•à¹ˆà¸­à¸•à¸£à¸‡")
search("à¸‚à¹‰à¸­à¸‡à¸­")

