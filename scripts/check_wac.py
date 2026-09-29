import pymysql

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

items = [
    {"id": 2670, "name": 'เหล็กกล่อง 1.5"x3" 1.2มม.', "received_qty": 60, "new_cost": 270.0},
    {"id": 2663, "name": 'เหล็กกล่อง 2"x2" 1.2มม.', "received_qty": 59, "new_cost": 280.0},
    {"id": 2678, "name": 'เหล็กฉาก 2" 3มม.', "received_qty": 10, "new_cost": 370.0},
    {"id": 2705, "name": 'เหล็กเพลา 3/8', "received_qty": 10, "new_cost": 150.0},
    {"id": 2706, "name": 'เหล็กเพลา 1/2', "received_qty": 10, "new_cost": 235.0},
    {"id": 2700, "name": 'เหล็กแบน 1*1.8', "received_qty": 20, "new_cost": 120.0},
]

print("--- Product History & Old Cost ---")
for it in items:
    pid = it["id"]
    # Check price history for old cost
    cur.execute("SELECT * FROM product_price_history WHERE productId = %s AND changeType = 'PO_STOCK_IN' ORDER BY id DESC LIMIT 1", (pid,))
    hist = cur.fetchone()
    old_cost = float(hist['oldCostPrice']) if hist else None
    
    # Check current product row
    cur.execute("SELECT stockQuantity, costPrice, averageCostPrice, retailPrice FROM product WHERE id = %s", (pid,))
    p = cur.fetchone()
    curr_stock = float(p['stockQuantity'])
    curr_cost = float(p['costPrice'])
    curr_avg = float(p['averageCostPrice'])
    curr_retail = float(p['retailPrice'])
    
    # The stock BEFORE this PO was received:
    old_stock = curr_stock - it["received_qty"]
    
    print(f"Product {pid}: {it['name']}")
    print(f"  Old Cost (ก่อนบิลนี้): ฿{old_cost}")
    print(f"  Old Stock (สต็อกเดิมก่อนรับเข้า): {old_stock}")
    print(f"  New Cost (ทุนบิลนี้): ฿{it['new_cost']}")
    print(f"  Received Qty (รับเข้าบิลนี้): {it['received_qty']}")
    print(f"  Current Stock Total: {curr_stock}")
    print(f"  In DB: costPrice={curr_cost}, averageCostPrice={curr_avg}, retailPrice={curr_retail}")
    
    # Manual standard Weighted Average Cost:
    # (old_stock * old_cost + received_qty * new_cost) / (old_stock + received_qty)
    if old_stock > 0 and old_cost is not None:
        standard_wac = (old_stock * old_cost + it["received_qty"] * it["new_cost"]) / (old_stock + it["received_qty"])
    else:
        standard_wac = it["new_cost"]
    print(f"  Calculated True WAC: ฿{round(standard_wac, 2)}")
    print()

conn.close()
