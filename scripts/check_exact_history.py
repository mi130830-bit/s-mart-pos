import pymysql

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

# Let's inspect the exact stock ledger transactions before PO #358 for these items to know the exact stock history
items = [2670, 2663, 2678, 2705, 2706, 2700]
for pid in items:
    cur.execute("SELECT id, name, costPrice, averageCostPrice, retailPrice, stockQuantity FROM product WHERE id = %s", (pid,))
    p = cur.fetchone()
    print("PRODUCT:", p)
    cur.execute("SELECT * FROM stockledger WHERE productId = %s ORDER BY id DESC LIMIT 5", (pid,))
    for l in cur.fetchall():
        print("  LEDGER:", l['id'], l['transactionType'], l['quantityChange'], l['note'], l['createdAt'])

conn.close()

