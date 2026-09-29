import sys
sys.path.append('/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection

conn = get_db_connection()
with conn.cursor() as cur:
    print("=== All เหล็กกล่อง in POS ===")
    cur.execute("""
        SELECT p.id, p.barcode, p.name, p.costPrice, p.retailPrice, p.stockQuantity, p.supplierId, u.name as unit_name
        FROM product p
        LEFT JOIN unit u ON u.id = p.unitId
        WHERE p.name LIKE '%เหล็กกล่อง%'
        ORDER BY p.id
    """)
    for r in cur.fetchall():
        print(f"ID {r['id']}: {r['name']} | Unit: {r['unit_name']} | Cost: {r['costPrice']} | Retail: {r['retailPrice']} | Stock: {r['stockQuantity']} | Supp: {r['supplierId']}")
