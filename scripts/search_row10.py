import sys
sys.path.insert(0, '/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection
import pymysql

conn = get_db_connection()
with conn.cursor(pymysql.cursors.DictCursor) as cur:
    print("=== SEARCH FOR กอล์ฟ / G45 / หลอด ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice, unitId FROM product WHERE name LIKE '%กอล์ฟ%' OR name LIKE '%golf%' OR name LIKE '%g45%' OR name LIKE '%g40%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== SEARCH FOR ลูกถ้วย / ลูกแลค / ลูกรอก ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice, unitId FROM product WHERE name LIKE '%ลูกถ้วย%' OR name LIKE '%ลูกแลค%' OR name LIKE '%ลูกแก้ว%' OR name LIKE '%ลูกเต๋า%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== SEARCH FOR ALL PRODUCTS WITH COST 420 or 400-450 ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice, unitId FROM product WHERE costPrice BETWEEN 400 AND 440")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")
