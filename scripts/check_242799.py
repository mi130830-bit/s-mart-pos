import pymysql
import json

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    charset='utf8mb4',
    cursorclass=pymysql.cursors.DictCursor
)

try:
    with conn.cursor() as cur:
        # 1. Product details
        cur.execute("SELECT * FROM product WHERE barcode = '242799'")
        products = cur.fetchall()
        print('=== PRODUCT ===')
        for p in products:
            for k, v in p.items():
                print(f"  {k}: {v}")
            print('-'*40)

        if products:
            pid = products[0]['id']
            # Check orders
            cur.execute("SELECT * FROM orderitem WHERE productId = %s LIMIT 10", (pid,))
            orders = cur.fetchall()
            print('\n=== ORDERS ===')
            print(f"Found {len(orders)} orders")
            for o in orders:
                for k, v in o.items():
                    print(f"  {k}: {v}")
                print('-'*30)

            # Check stock ledger
            cur.execute("SELECT * FROM stockledger WHERE productId = %s ORDER BY createdAt DESC LIMIT 10", (pid,))
            ledger = cur.fetchall()
            print('\n=== STOCK LEDGER ===')
            print(f"Found {len(ledger)} entries")
            for l in ledger:
                for k, v in l.items():
                    print(f"  {k}: {v}")
                print('-'*30)

            # Check price history
            cur.execute("SELECT * FROM product_price_history WHERE productId = %s ORDER BY createdAt DESC LIMIT 10", (pid,))
            price_hist = cur.fetchall()
            print('\n=== PRICE HISTORY ===')
            for ph in price_hist:
                for k, v in ph.items():
                    print(f"  {k}: {v}")
                print('-'*30)

            # Check audit logs
            cur.execute("SELECT * FROM audit_logs WHERE targetId = %s OR details LIKE %s ORDER BY timestamp DESC LIMIT 10", (str(pid), f"%{pid}%"))
            audit = cur.fetchall()
            print('\n=== AUDIT LOGS ===')
            for a in audit:
                for k, v in a.items():
                    print(f"  {k}: {v}")
                print('-'*30)

            # Check online orders / cart
            cur.execute("SHOW TABLES LIKE '%online%'")
            print('\n=== ONLINE ORDER TABLES ===')
            print(cur.fetchall())
            
            cur.execute("SELECT * FROM online_orders WHERE order_data LIKE %s OR order_data LIKE '%242799%'", (f"%{pid}%",))
            online = cur.fetchall()
            print(f"Found {len(online)} online orders")
            for oo in online:
                print(oo)

finally:
    conn.close()

