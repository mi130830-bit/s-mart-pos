import sys
sys.path.append('/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection

conn = get_db_connection()
with conn.cursor() as cur:
    cur.execute("""
        SELECT p.id, p.barcode, p.name, p.costPrice, p.retailPrice, p.stockQuantity, p.supplierId, u.name as unit_name
        FROM product p
        LEFT JOIN unit u ON u.id = p.unitId
        WHERE p.name LIKE '%à¸à¸²à¸„à¸£à¸­à¸š%' AND p.isActive = 1
    """)
    rows = cur.fetchall()
    print(f"Found {len(rows)} products with 'à¸à¸²à¸„à¸£à¸­à¸š':")
    for r in rows:
        print(f"ID {r['id']}: {r['name']} | Unit: {r['unit_name']} | Cost: {r['costPrice']} | Retail: {r['retailPrice']} | Stock: {r['stockQuantity']} | Supp: {r['supplierId']}")

