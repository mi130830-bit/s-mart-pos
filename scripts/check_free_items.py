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
    cur.execute("""
        SELECT poi.id, poi.poId, poi.productId, poi.productName, poi.quantity, poi.costPrice, poi.total
        FROM purchase_order_item poi
        WHERE poi.costPrice = 0 OR poi.total = 0 OR poi.productName LIKE '%à¹à¸–à¸¡%' OR poi.productName LIKE '%à¹‚à¸›à¸£%'
        LIMIT 10
    """)
    rows = cur.fetchall()
    print("Zero-cost / promo items in PO items:", len(rows))
    for r in rows:
        print(f"  POItem {r['id']} | PO {r['poId']} | ProdId: {r['productId']} | Name: {r['productName']} | Qty: {r['quantity']} | Cost: {r['costPrice']}")

    cur.execute("SELECT id, name FROM product WHERE name LIKE '%à¹à¸–à¸¡%' OR name LIKE '%à¸”à¸­à¸¢à¸„à¸³%' OR name LIKE '%à¸¡à¸±à¸‡à¸„à¸¸à¸”%'")
    print("\nProducts with à¹à¸–à¸¡/à¸”à¸­à¸¢à¸„à¸³/à¸¡à¸±à¸‡à¸„à¸¸à¸”:", cur.fetchall())

