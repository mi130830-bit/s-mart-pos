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
# ID 2670: à¹€à¸«à¸¥à¹‡à¸à¸à¸¥à¹ˆà¸­à¸‡ 1.5"x3" 1.2à¸¡à¸¡. -> retailPrice: 375.00, averageCostPrice: 270.91
# ID 2663: à¹€à¸«à¸¥à¹‡à¸à¸à¸¥à¹ˆà¸­à¸‡ 2"x2" 1.2à¸¡à¸¡. -> retailPrice: 365.00, averageCostPrice: 278.47
# ID 2678: à¹€à¸«à¸¥à¹‡à¸à¸‰à¸²à¸ 2" 3à¸¡à¸¡. -> retailPrice: 485.00, averageCostPrice: 370.00
# ID 2705: à¹€à¸«à¸¥à¹‡à¸à¹€à¸žà¸¥à¸² 3/8 -> retailPrice: 195.00, averageCostPrice: 150.00
# ID 2706: à¹€à¸«à¸¥à¹‡à¸à¹€à¸žà¸¥à¸² 1/2 -> retailPrice: 310.00, averageCostPrice: 235.00
# ID 2700: à¹€à¸«à¸¥à¹‡à¸à¹à¸šà¸™ 1*1.8 -> retailPrice: 160.00, averageCostPrice: 117.55

updates = [
    {"id": 2670, "name": 'à¹€à¸«à¸¥à¹‡à¸à¸à¸¥à¹ˆà¸­à¸‡ 1.5"x3" à¸«à¸™à¸² 1.2à¸¡à¸¡. à¸à¸±à¸¥à¸§à¸²à¹„à¸™à¸‹à¹Œ', "new_retail": 375.00, "wac": 270.91, "cost": 270.00},
    {"id": 2663, "name": 'à¹€à¸«à¸¥à¹‡à¸à¸à¸¥à¹ˆà¸­à¸‡ 2"x2" à¸«à¸™à¸² 1.2à¸¡à¸¡. à¸à¸±à¸¥à¸§à¸²à¹„à¸™à¸‹à¹Œ (à¸‚à¸²à¸§)', "new_retail": 365.00, "wac": 278.47, "cost": 280.00},
    {"id": 2678, "name": 'à¹€à¸«à¸¥à¹‡à¸à¸‰à¸²à¸2 3à¸¡à¸¡.', "new_retail": 485.00, "wac": 370.00, "cost": 370.00},
    {"id": 2705, "name": 'à¹€à¸«à¸¥à¹‡à¸à¹€à¸žà¸¥à¸² 3/8', "new_retail": 195.00, "wac": 150.00, "cost": 150.00},
    {"id": 2706, "name": 'à¹€à¸«à¸¥à¹‡à¸à¹€à¸žà¸¥à¸² 1/2', "new_retail": 310.00, "wac": 235.00, "cost": 235.00},
    {"id": 2700, "name": 'à¹€à¸«à¸¥à¹‡à¸à¹à¸šà¸™ 1*1.8', "new_retail": 160.00, "wac": 117.55, "cost": 120.00},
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
        """, (pid, old_cost, new_cost, old_retail, new_retail, 'à¸›à¸£à¸±à¸šà¸£à¸²à¸„à¸²à¸‚à¸²à¸¢à¸•à¸²à¸¡à¸ªà¸¹à¸•à¸£ x1.3 à¸šà¸´à¸¥à¸Šà¸™à¸°à¸¢à¸™à¸•à¹Œ'))
        print(f"Updated #{pid} ({u['name']}): Retail à¸¿{old_retail} -> à¸¿{new_retail} (Logged to history)")
    else:
        print(f"Updated #{pid} ({u['name']}): Retail already à¸¿{new_retail}, updated WAC to à¸¿{new_wac}")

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

