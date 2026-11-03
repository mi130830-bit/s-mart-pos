import sys
sys.path.insert(0, '/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection
import pymysql

conn = get_db_connection()
with conn.cursor(pymysql.cursors.DictCursor) as cur:
    print("=== 1. แร็ก 2 ช่อง ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice FROM product WHERE id=6172 OR name LIKE '%แลค%' OR name LIKE '%แร็ค%' OR name LIKE '%แร็ก%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== 2. บล็อกลอย / บล็อก / 403 ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice FROM product WHERE name LIKE '%บล็อกลอย%' OR name LIKE '%บ๊อกลอย%' OR name LIKE '%บล็อก%2*4%' OR name LIKE '%บ๊อก%2*4%' OR name LIKE '%บล็อก%4*4%' OR name LIKE '%บ็อก%4*4%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== 3. ท่อขาว 25 มม. ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice FROM product WHERE name LIKE '%ท่อขาว%25%' OR name LIKE '%ท่อ%25มม%' OR name LIKE '%ท่อ%25 mm%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== 4. ท่อขาว 16 มม. ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice FROM product WHERE name LIKE '%ท่อขาว%16%' OR name LIKE '%ท่อ%16มม%' OR name LIKE '%ท่อ%16 mm%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== 5. THW 1x2.5 แดง ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice FROM product WHERE name LIKE '%1*2.5%แดง%' OR name LIKE '%THW%2.5%' OR name LIKE '%สายไฟ1*2.5แดง%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== 6 & 7. VAF 2x2.5 (100ม. และ 50ม.) ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice FROM product WHERE name LIKE '%VAF%2*2.5%' OR name LIKE '%VAF%2x2.5%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== 8 & 9. VAF 2x1 (100ม. และ 30ม.) ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice FROM product WHERE name LIKE '%VAF%2*1%' OR name LIKE '%VAF%2x1%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== 10. แถวสุดท้าย (ราคา 420, ยอด 840, จำนวน 2) ===")
    cur.execute("SELECT id, name, barcode, retailPrice, costPrice FROM product WHERE name LIKE '%ลูกกอล์ฟ%' OR name LIKE '%ลูกแก้ว%' OR name LIKE '%ลูกเต๋า%' OR name LIKE '%ลูกถ้วย%' OR name LIKE '%หลอดลูก%'")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")

    print("\n=== สินค้าที่มีราคาต้นทุน 400 - 450 หรือที่เคยซื้อจากธงชัย ===")
    cur.execute("SELECT p.id, p.name, p.costPrice, p.retailPrice FROM product p WHERE (p.costPrice BETWEEN 380 AND 460) AND (p.name LIKE '%สาย%' OR p.name LIKE '%ไฟ%' OR p.name LIKE '%โคม%' OR p.name LIKE '%หลอด%' OR p.name LIKE '%ปลั๊ก%' OR p.name LIKE '%สวิต%' OR p.name LIKE '%เซฟ%') LIMIT 20")
    for r in cur.fetchall():
        print(f"[{r['id']}] {r['name']} | cost: ฿{r['costPrice']} | retail: ฿{r['retailPrice']}")
