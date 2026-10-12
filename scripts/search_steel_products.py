import sys
sys.path.append('/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection

conn = get_db_connection()
with conn.cursor() as cur:
    print("=== Search All Steel Products in POS ===")
    cur.execute("""
        SELECT id, barcode, name, costPrice, retailPrice, stockQuantity, supplierId 
        FROM product 
        WHERE (name LIKE '%à¹€à¸«à¸¥à¹‡à¸%' OR name LIKE '%à¹€à¸žà¸¥à¸²%' OR name LIKE '%à¸‰à¸²à¸%') 
          AND (name LIKE '%à¸à¸¥à¹ˆà¸­à¸‡%' OR name LIKE '%à¹à¸›à¹Šà¸š%' OR name LIKE '%à¹à¸šà¸™%' OR name LIKE '%à¸‰à¸²à¸%' OR name LIKE '%à¹€à¸žà¸¥à¸²%' OR name LIKE '%2x%' OR name LIKE '%3x%' OR name LIKE '%2*%' OR name LIKE '%3*%')
          AND isActive=1
    """)
    for r in cur.fetchall():
        print(f"ID {r['id']}: {r['name']} | Cost: {r['costPrice']} | Retail: {r['retailPrice']} | Stock: {r['stockQuantity']} | Supp: {r['supplierId']}")

