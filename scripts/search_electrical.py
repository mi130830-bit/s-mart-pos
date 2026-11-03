import sys
sys.path.insert(0, '/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection
import pymysql

conn = get_db_connection()
with conn.cursor(pymysql.cursors.DictCursor) as cur:
    print("=== SEARCH FOR ROW 2 (บล็อก/กล่อง) ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice, unitId FROM product WHERE name LIKE '%บล็อก%' OR name LIKE '%บ๊อก%' OR name LIKE '%กล่อง%'")
    for r in cur.fetchall():
        if any(w in r['name'] for w in ['ลอย', '2*4', '4*4', 'พัก', 'มังกร', 'CHANG', 'ช้าง', 'Nano', '103', '403']):
            print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== SEARCH FOR ROW 3 & 4 (ท่อขาว 25mm, 16mm) ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice, unitId FROM product WHERE name LIKE '%ท่อขาว%' OR name LIKE '%ท่อร้อยสาย%' OR name LIKE '%ท่อ PVC ขาว%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== SEARCH FOR ROW 5 (THW 1x2.5 แดง) ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice, unitId FROM product WHERE name LIKE '%THW%' OR name LIKE '%1*2.5%' OR name LIKE '%1x2.5%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== SEARCH FOR ROW 6 & 7 (VAF 2x2.5) ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice, unitId FROM product WHERE name LIKE '%VAF%2*2.5%' OR name LIKE '%VAF%2x2.5%' OR name LIKE '%2*2.5%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== SEARCH FOR ROW 8 & 9 (VAF 2x1) ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice, unitId FROM product WHERE name LIKE '%VAF%2*1%' OR name LIKE '%VAF%2x1%' OR name LIKE '%2*1%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== SEARCH FOR ROW 10 (ลูก... / 2x20) ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice, unitId FROM product WHERE name LIKE '%ลูก%' OR name LIKE '%2*20%' OR name LIKE '%2x20%' OR costPrice = 420.0")
    for r in cur.fetchall():
        if any(w in r['name'] for w in ['ถ้วย', 'กอล์ฟ', 'แก้ว', 'เต๋า', 'แร็ค', 'เซรามิก', 'ฉนวน', 'ไฟ', 'หลอด']) or r['costPrice'] == 420.0:
            print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")
