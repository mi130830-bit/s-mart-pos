import sys
sys.path.insert(0, '/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection
import pymysql

product_ids = [1783, 6172, 3011, 3124, 527, 5980, 6207, 2979, 6205, 2972, 4948]

conn = get_db_connection()
with conn.cursor(pymysql.cursors.DictCursor) as cur:
    cur.execute(f"SELECT p.id, p.name, p.barcode, p.retailPrice, p.costPrice, u.name as unitName FROM product p LEFT JOIN unit u ON u.id=p.unitId WHERE p.id IN ({','.join(map(str, product_ids))})")
    rows = cur.fetchall()
    by_id = {r['id']: r for r in rows}
    print("=== VERIFIED PRODUCTS IN POS ===")
    for pid in product_ids:
        if pid in by_id:
            r = by_id[pid]
            print(f"[{r['id']}] {r['name']} | barcode: {r['barcode']} | unit: {r['unitName']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")
