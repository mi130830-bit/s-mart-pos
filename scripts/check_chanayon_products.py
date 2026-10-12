import sys
sys.path.append('/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection

conn = get_db_connection()
with conn.cursor() as cur:
    print("=== Search Supplier ===")
    cur.execute("SELECT * FROM supplier WHERE name LIKE '%à¸Šà¸™à¸°à¸¢à¸™à¸•à¹Œ%'")
    suppliers = cur.fetchall()
    print("Suppliers found:", suppliers)

    print("\n=== Search POS Products for 6 Items ===")
    queries = [
        "name LIKE '%3*1.5%' OR name LIKE '%3x1.5%' OR name LIKE '%3*1 1/2%' OR name LIKE '%3x1 1/2%' OR name LIKE '%9.6%'",
        "name LIKE '%2*2%' OR name LIKE '%2x2%' OR name LIKE '%10.2%'",
        "name LIKE '%à¹€à¸«à¸¥à¹‡à¸à¸‰à¸²à¸%' OR name LIKE '%à¸‰à¸²à¸ 2%' OR name LIKE '%à¸‰à¸²à¸2%' OR (name LIKE '%L%' AND name LIKE '%2%')",
        "name LIKE '%à¹€à¸žà¸¥à¸²à¸‚à¸²à¸§%'",
        "name LIKE '%à¹€à¸«à¸¥à¹‡à¸à¹à¸šà¸™%' OR name LIKE '%à¹à¸šà¸™ 1%' OR name LIKE '%à¹à¸šà¸™1%'"
    ]
    for q in queries:
        print(f"\nQuery: {q}")
        cur.execute(f"SELECT id, barcode, name, costPrice, retailPrice, stockQuantity, supplierId, unitId FROM product WHERE ({q}) AND isActive=1 LIMIT 15")
        for r in cur.fetchall():
            print(f"ID {r['id']}: {r['name']} | Cost: {r['costPrice']} | Retail: {r['retailPrice']} | Stock: {r['stockQuantity']} | Supp: {r['supplierId']}")

