import sys
sys.path.insert(0, '/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection

conn = get_db_connection()
with conn.cursor() as cur:
    print("=== SEARCH ไม้มอบ / HOMESQUARE ===")
    cur.execute("SELECT id, name, barcode, costPrice, retailPrice, unitId, supplierId FROM product WHERE name LIKE '%ไม้มอบ%' OR supplierId=27")
    for r in cur.fetchall():
        print(r)
    
    print("\n=== SEARCH ตะปูสังกะสี / TN ===")
    cur.execute("SELECT id, name, barcode, costPrice, retailPrice, unitId, supplierId FROM product WHERE name LIKE '%ตะปูสังกะสี%' OR (name LIKE '%ตะปู%' AND supplierId=14)")
    for r in cur.fetchall():
        print(r)
conn.close()
