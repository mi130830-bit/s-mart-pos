import pymysql
import json
from decimal import Decimal

def default_json(obj):
    if isinstance(obj, Decimal):
        return float(obj)
    return str(obj)

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

cur.execute("SELECT id, name, barcode, costPrice, retailPrice, stockQuantity, isActive FROM product WHERE name LIKE '%ICS%' OR name LIKE '%AAA%'")
for p in cur.fetchall():
    print(json.dumps(p, ensure_ascii=False, default=default_json))

conn.close()

