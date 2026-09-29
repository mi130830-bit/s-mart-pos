import pymysql
import sys

conn = pymysql.connect(host='192.168.1.201', user='admin', password='1234', database='sorborikan')
cur = conn.cursor(pymysql.cursors.DictCursor)

# 1. Create backup table
print("Creating backup table...")
cur.execute("CREATE TABLE IF NOT EXISTS product_bak_chanayon_price_20260929 AS SELECT * FROM product")
cur.execute("SELECT count(*) as cnt FROM product_bak_chanayon_price_20260929")
bak_cnt = cur.fetchone()['cnt']
cur.execute("SELECT count(*) as cnt FROM product")
prod_cnt = cur.fetchone()['cnt']
print(f"Backup created: {bak_cnt} rows (Product rows: {prod_cnt})")

if bak_cnt != prod_cnt:
    print("ERROR: Backup count does not match product count!")
    sys.exit(1)

# Target updates:
# ID 2670: เหล็กกล่อง 1.5"x3" 1.2มม. -> retailPrice: 375.00, averageCostPrice: 270.91
# ID 2663: เหล็กกล่อง 2"x2" 1.2มม. -> retailPrice: 365.00, averageCostPrice: 278.47
# ID 2678: เหล็กฉาก 2" 3มม. -> retailPrice: 485.00, averageCostPrice: 370.00
# ID 2705: เหล็กเพลา 3/8 -> retailPrice: 195.00, averageCostPrice: 150.00
# ID 2706: เหล็กเพลา 1/2 -> retailPrice: 310.00, averageCostPrice: 235.00
# ID 2700: เหล็กแบน 1*1.8 -> retailPrice: 160.00, averageCostPrice: 117.55

updates = [
    {"id": 2670, "name": 'เหล็กกล่อง 1.5"x3" หนา 1.2มม. กัลวาไนซ์', "new_retail": 375.00, "wac": 270.91, "cost": 270.00},
    {"id": 2663, "name": 'เหล็กกล่อง 2"x2" หนา 1.2มม. กัลวาไนซ์ (ขาว)', "new_retail": 365.00, "wac": 278.47, "cost": 280.00},
    {"id": 2678, "name": 'เหล็กฉาก2 3มม.', "new_retail": 485.00, "wac": 370.00, "cost": 370.00},
    {"id": 2705, "name": 'เหล็กเพลา 3/8', "new_retail": 195.00, "wac": 150.00, "cost": 150.00},
    {"id": 2706, "name": 'เหล็กเพลา 1/2', "new_retail": 310.00, "wac": 235.00, "cost": 235.00},
    {"id": 2700, "name": 'เหล็กแบน 1*1.8', "new_retail": 160.00, "wac": 117.55, "cost": 120.00},
]

print("\nApplying updates and logging price history...")
for u in updates:
    pid = u["id"]
    cur.execute("SELECT costPrice, retailPrice, averageCostPrice FROM product WHERE id = %s", (pid,))
    curr = cur.fetchone()
    old_retail = float(curr['retailPrice'])
    old_cost = float(curr['costPrice'])
    new_retail = u["new_retail"]
    new_wac = u["wac"]
    new_cost = u["cost"]
    
    # Update product
    cur.execute("""
        UPDATE product 
        SET retailPrice = %s, averageCostPrice = %s, costPrice = %s 
        WHERE id = %s
    """, (new_retail, new_wac, new_cost, pid))
    
    # Log to product_price_history if retail changed
    if abs(old_retail - new_retail) > 0.01:
        cur.execute("""
            INSERT INTO product_price_history (
                productId, oldCostPrice, newCostPrice, oldRetailPrice, newRetailPrice,
                changeType, referenceId, note
            ) VALUES (
                %s, %s, %s, %s, %s,
                'MANUAL_EDIT', 'CHANAYON_REPRICE', %s
            )
        """, (pid, old_cost, new_cost, old_retail, new_retail, 'ปรับราคาขายตามสูตร x1.3 บิลชนะยนต์'))
        print(f"Updated #{pid} ({u['name']}): Retail ฿{old_retail} -> ฿{new_retail} (Logged to history)")
    else:
        print(f"Updated #{pid} ({u['name']}): Retail already ฿{new_retail}, updated WAC to ฿{new_wac}")

conn.commit()

# Verify
print("\n--- Verification from product table ---")
cur.execute("""
    SELECT id, name, costPrice, averageCostPrice, retailPrice, stockQuantity 
    FROM product 
    WHERE id IN (2670, 2663, 2678, 2705, 2706, 2700)
    ORDER BY id
""")
for r in cur.fetchall():
    print(r)

conn.close()
print("\nSUCCESS: All product prices updated successfully!")
