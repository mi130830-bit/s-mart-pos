import pymysql

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

items = [
    {"id": 2670, "name": 'à¹€à¸«à¸¥à¹‡à¸à¸à¸¥à¹ˆà¸­à¸‡ 1.5"x3" 1.2à¸¡à¸¡.', "received_qty": 60, "new_cost": 270.0},
    {"id": 2663, "name": 'à¹€à¸«à¸¥à¹‡à¸à¸à¸¥à¹ˆà¸­à¸‡ 2"x2" 1.2à¸¡à¸¡.', "received_qty": 59, "new_cost": 280.0},
    {"id": 2678, "name": 'à¹€à¸«à¸¥à¹‡à¸à¸‰à¸²à¸ 2" 3à¸¡à¸¡.', "received_qty": 10, "new_cost": 370.0},
    {"id": 2705, "name": 'à¹€à¸«à¸¥à¹‡à¸à¹€à¸žà¸¥à¸² 3/8', "received_qty": 10, "new_cost": 150.0},
    {"id": 2706, "name": 'à¹€à¸«à¸¥à¹‡à¸à¹€à¸žà¸¥à¸² 1/2', "received_qty": 10, "new_cost": 235.0},
    {"id": 2700, "name": 'à¹€à¸«à¸¥à¹‡à¸à¹à¸šà¸™ 1*1.8', "received_qty": 20, "new_cost": 120.0},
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
    print(f"  Old Cost (à¸à¹ˆà¸­à¸™à¸šà¸´à¸¥à¸™à¸µà¹‰): à¸¿{old_cost}")
    print(f"  Old Stock (à¸ªà¸•à¹‡à¸­à¸à¹€à¸”à¸´à¸¡à¸à¹ˆà¸­à¸™à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²): {old_stock}")
    print(f"  New Cost (à¸—à¸¸à¸™à¸šà¸´à¸¥à¸™à¸µà¹‰): à¸¿{it['new_cost']}")
    print(f"  Received Qty (à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸šà¸´à¸¥à¸™à¸µà¹‰): {it['received_qty']}")
    print(f"  Current Stock Total: {curr_stock}")
    print(f"  In DB: costPrice={curr_cost}, averageCostPrice={curr_avg}, retailPrice={curr_retail}")
    
    # Manual standard Weighted Average Cost:
    # (old_stock * old_cost + received_qty * new_cost) / (old_stock + received_qty)
    if old_stock > 0 and old_cost is not None:
        standard_wac = (old_stock * old_cost + it["received_qty"] * it["new_cost"]) / (old_stock + it["received_qty"])
    else:
        standard_wac = it["new_cost"]
    print(f"  Calculated True WAC: à¸¿{round(standard_wac, 2)}")
    print()

conn.close()

