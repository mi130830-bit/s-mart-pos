import pymysql

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

cur.execute("""
    SELECT sl.id, sl.productId, p.name, sl.transactionType, sl.quantityChange, sl.note, sl.createdAt
    FROM stockledger sl
    JOIN product p ON sl.productId = p.id
    WHERE sl.productId IN (2670, 2663, 2678, 2705, 2706, 2700)
    ORDER BY sl.id DESC
    LIMIT 20
""")
print("Recent Stockledger entries for 6 items:")
for r in cur.fetchall():
    print(r)

cur.execute("SHOW TABLES LIKE '%purchase%'")
print("\nPurchase tables:", [list(r.values())[0] for r in cur.fetchall()])

cur.execute("""
    SELECT id, poNumber, supplierId, status, createdAt 
    FROM purchase_order 
    ORDER BY id DESC LIMIT 5
""")
print("\nRecent purchase_order rows:")
for r in cur.fetchall():
    print(r)

conn.close()

