import pymysql

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    charset='utf8mb4',
    cursorclass=pymysql.cursors.DictCursor
)

with conn.cursor() as cur:
    cur.execute('SELECT COUNT(*) as c FROM product WHERE (supplierId IS NULL OR supplierId = 0) AND isActive = 1 AND deletedAt IS NULL')
    print('1. Unlinked supplier count:', cur.fetchone()['c'])

    cur.execute('SELECT COUNT(*) as c FROM product WHERE (categoryId IS NULL OR categoryId = 0) AND isActive = 1 AND deletedAt IS NULL')
    print('2. Unlinked category count:', cur.fetchone()['c'])

    cur.execute('SELECT COUNT(*) as c FROM customer WHERE (line_user_id IS NULL OR line_user_id = "") AND (isDeleted = 0 OR isDeleted IS NULL)')
    print('3. Customers without LINE:', cur.fetchone()['c'])

    cur.execute('SELECT COUNT(*) as c FROM customer WHERE (line_user_id IS NOT NULL AND line_user_id != "") AND (isDeleted = 0 OR isDeleted IS NULL)')
    print('4. Customers WITH LINE:', cur.fetchone()['c'])

    cur.execute('''
        SELECT COUNT(*) as c FROM product p
        WHERE p.isActive = 1 AND p.deletedAt IS NULL
          AND NOT EXISTS (SELECT 1 FROM orderitem oi WHERE oi.productId = p.id)
          AND NOT EXISTS (SELECT 1 FROM purchase_order_item poi WHERE poi.productId = p.id)
          AND NOT EXISTS (SELECT 1 FROM stockledger sl WHERE sl.productId = p.id)
    ''')
    print('5. Total unlinked products (All products in shop):', cur.fetchone()['c'])

    cur.execute('''
        SELECT COUNT(*) as c FROM product p
        WHERE p.name LIKE '%à¸ªà¸µà¸œà¸ªà¸¡%' AND p.isActive = 1 AND p.deletedAt IS NULL
          AND NOT EXISTS (SELECT 1 FROM orderitem oi WHERE oi.productId = p.id)
          AND NOT EXISTS (SELECT 1 FROM purchase_order_item poi WHERE poi.productId = p.id)
          AND NOT EXISTS (SELECT 1 FROM stockledger sl WHERE sl.productId = p.id)
    ''')
    print('6. Unlinked à¸ªà¸µà¸œà¸ªà¸¡ remaining:', cur.fetchone()['c'])

conn.close()

