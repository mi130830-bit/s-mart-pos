import pymysql
import json
from decimal import Decimal

def default_json(obj):
    if isinstance(obj, Decimal):
        return float(obj)
    return str(obj)

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

# Search thinner products
cur.execute("SELECT id, name, barcode, costPrice, retailPrice, stockQuantity, isActive FROM product WHERE name LIKE '%à¸—à¸´à¸™à¹€à¸™à¸­à¸£à¹Œ%' OR name LIKE '%2K%' OR barcode LIKE '%93886907619%' OR barcode LIKE '%1007345%'")
products = cur.fetchall()
print(f"Products found ({len(products)} items):")
for p in products:
    print(json.dumps(p, ensure_ascii=False, default=default_json))

# Also search purchase order history for Incosource (supplierId = 13)
cur.execute("SELECT id, poNumber, supplierId, totalAmount, status, createdAt FROM purchase_order WHERE supplierId = 13 ORDER BY id DESC LIMIT 10")
print("\nRecent POs for Incosource (ID 13):")
for r in cur.fetchall():
    print(json.dumps(r, ensure_ascii=False, default=default_json))

conn.close()

