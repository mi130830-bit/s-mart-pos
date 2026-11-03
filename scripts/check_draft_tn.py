import sys
import json
sys.path.insert(0, '/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection

conn = get_db_connection()
with conn.cursor() as cur:
    cur.execute("SELECT * FROM product_barcode WHERE productId IN (3443, 3444, 3445)")
    print(json.dumps(cur.fetchall(), ensure_ascii=False, indent=2, default=str))
