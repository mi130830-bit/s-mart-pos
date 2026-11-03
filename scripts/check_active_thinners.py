import pymysql

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

cur.execute("""
    SELECT id, name, barcode, costPrice, retailPrice, stockQuantity, isActive 
    FROM product 
    WHERE name LIKE '%à¸—à¸´à¸™à¹€à¸™à¸­à¸£à¹Œ%' AND isActive = 1
""")
print("ALL Active Thinners in POS:")
for r in cur.fetchall():
    print(f"  #{r['id']}: {r['name']} | Stock: {r['stockQuantity']} | Cost: {r['costPrice']} | Retail: {r['retailPrice']}")

conn.close()

