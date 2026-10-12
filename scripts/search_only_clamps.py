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
        name LIKE '%à¹à¸„à¹‰à¸¡%' 
        OR name LIKE '%à¹à¸„à¸¡à¸›à¹Œ%' 
        OR name LIKE '%à¸à¸´à¹Šà¸š%' 
        OR name LIKE '%à¸à¸´à¹Šà¸›%' 
        OR name LIKE '%à¸à¹‰à¸²à¸¡à¸›à¸¹%' 
        OR name LIKE '%à¸£à¸±à¸”à¸—à¹ˆà¸­%'
    )
''')
rows = cur.fetchall()
print(f"Total found: {len(rows)}")
for r in rows:
    print(f"  [#{r['id']}] {r['name']} | à¸—à¸¸à¸™: à¸¿{r['costPrice']} | à¸‚à¸²à¸¢: à¸¿{r['retailPrice']} | à¸ªà¸•à¹‡à¸­à¸: {r['stockQuantity']}")

