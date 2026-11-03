import sys
sys.path.insert(0, '/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection

conn = get_db_connection()
with conn.cursor() as cur:
    cur.execute("SELECT * FROM product WHERE id IN (6328, 6329)")
    for r in cur.fetchall():
        print(r)
conn.close()
