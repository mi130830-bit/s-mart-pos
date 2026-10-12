import pymysql

conn = pymysql.connect(
    host='192.168.1.201', user='admin', password='1234', database='sorborikan',
    charset='utf8mb4', cursorclass=pymysql.cursors.DictCursor
)
cur = conn.cursor()
for word in ['à¹à¸„à¹‰à¸¡', 'à¹à¸„à¸¡', 'à¸à¸´à¹Šà¸š', 'à¸à¸´à¹Šà¸›', 'à¸à¸´à¹Šà¸Ÿ', 'à¸£à¸±à¸”à¸—à¹ˆà¸­', 'à¸à¹‰à¸²à¸¡à¸›à¸¹', 'à¸•à¹ˆà¸­à¸•à¸£à¸‡']:
    cur.execute('SELECT id, name, costPrice, retailPrice, stockQuantity FROM product WHERE isActive=1 AND name LIKE %s', (f'%{word}%',))
    rows = cur.fetchall()
    print(f"\n=== {word} ({len(rows)} à¸£à¸²à¸¢à¸à¸²à¸£) ===")
    for r in rows:
        print(f"  [#{r['id']}] {r['name']} | à¸—à¸¸à¸™: à¸¿{r['costPrice']} | à¸‚à¸²à¸¢: à¸¿{r['retailPrice']} | à¸ªà¸•à¹‡à¸­à¸: {r['stockQuantity']}")

