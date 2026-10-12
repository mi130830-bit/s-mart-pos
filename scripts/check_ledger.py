import pymysql
import json

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

cur.execute("SELECT id, name, costPrice, averageCostPrice, retailPrice, stockQuantity FROM product WHERE id IN (2670, 2663, 2678, 2705, 2706, 2700)")
print("Product table:")
for r in cur.fetchall():
    print(r)

cur.execute("""
    SELECT sl.productId, sl.movementType, sl.quantity, sl.costPrice, sl.createdAt, sl.note
    FROM stockledger sl
    WHERE sl.productId IN (2670, 2663, 2678, 2705, 2706, 2700)
    ORDER BY sl.id DESC
    LIMIT 25
""")
print("\nRecent stockledger movements:")
for r in cur.fetchall():
    print(r)

conn.close()

