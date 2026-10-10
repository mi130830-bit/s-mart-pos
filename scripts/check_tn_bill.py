import sys
sys.path.insert(0, '/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection

conn = get_db_connection()
try:
    with conn.cursor() as cur:
        print("=== PAST PO ITEMS FOR WIRE & NAILS ===")
        cur.execute("""
            SELECT poi.poId, po.documentNo, po.createdAt, s.name as supplier, poi.productId, poi.productName, poi.quantity, poi.costPrice, poi.total
            FROM purchase_order_item poi
            JOIN purchase_order po ON po.id=poi.poId
            LEFT JOIN supplier s ON s.id=po.supplierId
            WHERE poi.productId IN (5052, 6135, 2733, 4733, 6144)
               OR poi.productName LIKE '%ลวด%'
               OR poi.productName LIKE '%3*10%'
            ORDER BY po.id DESC LIMIT 30
        """)
        for r in cur.fetchall():
            print(f"PO #{r['poId']} ({r['createdAt']}) | {r['supplier']} | Doc: {r['documentNo']}")
            print(f"  [{r['productId']}] {r['productName']} : qty {r['quantity']} @ ฿{r['costPrice']} = ฿{r['total']}")
finally:
    conn.close()
