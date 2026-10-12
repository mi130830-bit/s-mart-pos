import pymysql
import json
import math

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

# Let's inspect product columns first
cur.execute("DESCRIBE product")
columns = [c['Field'] for c in cur.fetchall()]
print("Product columns containing 'stock' or 'cost' or 'price':", [c for c in columns if any(k in c.lower() for k in ['stock', 'cost', 'price', 'qty'])])

# 6 items from Chanayon bill
# item 1: 2670, bill_cost: 270, bill_qty: 60
# item 2: 2663, bill_cost: 280, bill_qty: 59
# item 3: 2678, bill_cost: 370, bill_qty: 10
# item 4: 2705, bill_cost: 150, bill_qty: 10
# item 5: 2706, bill_cost: 235, bill_qty: 10
# item 6: 2700, bill_cost: 120, bill_qty: 20

items = [
    {"id": 2670, "bill_cost": 270.0, "bill_qty": 60},
    {"id": 2663, "bill_cost": 280.0, "bill_qty": 59},
    {"id": 2678, "bill_cost": 370.0, "bill_qty": 10},
    {"id": 2705, "bill_cost": 150.0, "bill_qty": 10},
    {"id": 2706, "bill_cost": 235.0, "bill_qty": 10},
    {"id": 2700, "bill_cost": 120.0, "bill_qty": 20},
]

ids_tuple = tuple(i["id"] for i in items)
cur.execute(f"SELECT id, name, costPrice, retailPrice, stockQuantity FROM product WHERE id IN {ids_tuple}")
db_products = {p["id"]: p for p in cur.fetchall()}

print("\n--- Current DB State & Calculations ---")
for it in items:
    pid = it["id"]
    p = db_products.get(pid, {})
    name = p.get("name")
    curr_cost = float(p.get("costPrice") or 0.0)
    curr_retail = float(p.get("retailPrice") or 0.0)
    curr_stock = float(p.get("stockQuantity") or 0.0)
    
    bill_cost = it["bill_cost"]
    bill_qty = it["bill_qty"]
    
    # Weighted Average Cost:
    # If curr_stock <= 0, then the remaining stock was 0 (or negative), so new average cost is just the new bill cost.
    # Otherwise: (curr_stock * curr_cost + bill_qty * bill_cost) / (curr_stock + bill_qty)
    effective_stock = max(0.0, curr_stock)
    total_qty = effective_stock + bill_qty
    if total_qty > 0:
        avg_cost = (effective_stock * curr_cost + bill_qty * bill_cost) / total_qty
    else:
        avg_cost = bill_cost
        
    # Markup x1.3 on avg_cost
    rec_retail_avg_raw = avg_cost * 1.3
    rec_retail_avg_ceil = math.ceil(rec_retail_avg_raw / 5.0) * 5.0
    
    # Markup x1.3 on bill_cost
    rec_retail_bill_raw = bill_cost * 1.3
    rec_retail_bill_ceil = math.ceil(rec_retail_bill_raw / 5.0) * 5.0
    
    print(json.dumps({
        "id": pid,
        "name": name,
        "current_stock": curr_stock,
        "current_cost": curr_cost,
        "current_retail": curr_retail,
        "bill_qty": bill_qty,
        "bill_cost": bill_cost,
        "avg_cost": round(avg_cost, 2),
        "rec_retail_from_avg": rec_retail_avg_ceil,
        "rec_retail_from_bill": rec_retail_bill_ceil
    }, ensure_ascii=False))

conn.close()

