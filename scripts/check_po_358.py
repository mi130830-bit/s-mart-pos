import pymysql
import json

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

cur.execute("SELECT * FROM purchase_order WHERE id = 358")
po = cur.fetchone()
print("PO #358:", po)

cur.execute("SELECT * FROM purchase_order_item WHERE poId = 358")
items = cur.fetchall()
print("\nPO #358 Items:")
for it in items:
    print(it)

cur.execute("""
    SELECT * FROM product_price_history 
    WHERE productId IN (2670, 2663, 2678, 2705, 2706, 2700)
    ORDER BY id DESC
    LIMIT 15
""")
print("\nProduct Price History:")
for h in cur.fetchall():
    print(h)

conn.close()

