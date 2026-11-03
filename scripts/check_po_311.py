import pymysql
import json
from decimal import Decimal

def default_json(obj):
    if isinstance(obj, Decimal):
        return float(obj)
    return str(obj)

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

# Check PO #311
cur.execute("SELECT * FROM purchase_order WHERE id = 311")
print("PO #311:", cur.fetchone())

cur.execute("SELECT * FROM purchase_order_item WHERE poId = 311")
print("\nPO #311 Items:")
for it in cur.fetchall():
    print(json.dumps(it, ensure_ascii=False, default=default_json))

# Check product 6437
cur.execute("SELECT id, name, costPrice, retailPrice FROM product WHERE id = 6437")
print("\nProduct 6437 in DB:", cur.fetchone())

conn.close()

