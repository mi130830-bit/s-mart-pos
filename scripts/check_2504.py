import pymysql
import json

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

cur.execute("SELECT * FROM product WHERE id = 2504")
print("Product 2504:", cur.fetchone())

cur.execute("SELECT * FROM stockledger WHERE productId = 2504 ORDER BY id DESC LIMIT 5")
print("\nLedger for 2504:")
for r in cur.fetchall():
    print(r)

cur.execute("SELECT * FROM product WHERE id = 6437")
print("\nProduct 6437 (ICS):", cur.fetchone())

cur.execute("SELECT * FROM stockledger WHERE productId = 6437 ORDER BY id DESC LIMIT 5")
print("\nLedger for 6437:")
for r in cur.fetchall():
    print(r)

# Check all products from supplier 13 (Incosource)
cur.execute("SELECT id, name, barcode, costPrice, retailPrice, stockQuantity FROM product WHERE supplierId = 13")
print("\nProducts with supplierId = 13:")
for r in cur.fetchall():
    print(r)

conn.close()

