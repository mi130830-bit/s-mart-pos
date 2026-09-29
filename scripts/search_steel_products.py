import sys
sys.path.append('/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection

conn = get_db_connection()
with conn.cursor() as cur:
    print("=== Search All Steel Products in POS ===")
    cur.execute("""
        SELECT id, barcode, name, costPrice, retailPrice, stockQuantity, supplierId 
        FROM product 
        WHERE (name LIKE '%เหล็ก%' OR name LIKE '%เพลา%' OR name LIKE '%ฉาก%') 
          AND (name LIKE '%กล่อง%' OR name LIKE '%แป๊บ%' OR name LIKE '%แบน%' OR name LIKE '%ฉาก%' OR name LIKE '%เพลา%' OR name LIKE '%2x%' OR name LIKE '%3x%' OR name LIKE '%2*%' OR name LIKE '%3*%')
          AND isActive=1
    """)
    for r in cur.fetchall():
        print(f"ID {r['id']}: {r['name']} | Cost: {r['costPrice']} | Retail: {r['retailPrice']} | Stock: {r['stockQuantity']} | Supp: {r['supplierId']}")
