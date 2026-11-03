import pymysql

conn = pymysql.connect(
    host="192.168.1.201", user="admin", password="1234", database="sorborikan",
    cursorclass=pymysql.cursors.DictCursor
)
cur = conn.cursor()

cur.execute('SELECT id, name, supplierId, costPrice, retailPrice FROM product WHERE id IN (1355, 5674)')
print("Products 1355 & 5674:", cur.fetchall())

cur.execute('SELECT id, name, taxId FROM supplier WHERE id IN (5, 20)')
print("Suppliers 5 & 20:", cur.fetchall())

cur.execute('SELECT supplierId, count(*) as cnt FROM product GROUP BY supplierId')
print("Supplier product counts:", cur.fetchall())

conn.close()

