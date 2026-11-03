import pymysql
import json
from decimal import Decimal

def default_json(obj):
    if isinstance(obj, Decimal):
        return float(obj)
    return str(obj)

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

cur.execute("SELECT * FROM stockledger WHERE productId = 2504 ORDER BY id DESC LIMIT 15")
print("Ledger for 2504:")
for r in cur.fetchall():
    print(json.dumps(r, ensure_ascii=False, default=default_json))

# Also check product price history for 2504
cur.execute("SELECT * FROM product_price_history WHERE productId = 2504 ORDER BY id DESC LIMIT 5")
print("\nPrice history for 2504:")
for r in cur.fetchall():
    print(json.dumps(r, ensure_ascii=False, default=default_json))

conn.close()

