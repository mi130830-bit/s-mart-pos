import sys
sys.path.insert(0, '/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection
import pymysql

conn = get_db_connection()
with conn.cursor(pymysql.cursors.DictCursor) as cur:
    # 1. Supplier Thongchai
    cur.execute("SELECT * FROM supplier WHERE name LIKE '%ธงชัย%' OR name LIKE '%ธงไชย%'")
    sups = cur.fetchall()
    print("=== SUPPLIERS ===")
    for s in sups:
        print(s)

    # 2. Past POs from Thongchai
    if sups:
        s_id = sups[0]['id']
        cur.execute("SELECT id, documentNo, totalAmount, status, note, createdAt FROM purchase_order WHERE supplierId = %s ORDER BY id DESC LIMIT 5", (s_id,))
        pos = cur.fetchall()
        print(f"\n=== PAST POS FOR SUPPLIER {s_id} ===")
        for p in pos:
            print(p)
            cur.execute("SELECT productId, productName, quantity, costPrice, total FROM purchase_order_item WHERE poId = %s", (p['id'],))
            for it in cur.fetchall():
                print(f"   - [{it['productId']}] {it['productName']}: {it['quantity']} @ {it['costPrice']} = {it['total']}")

    # 3. Search products for each of the items
    queries = [
        "แร็ก", "แรค", "บล็อกลอย", "บ๊อกลอย", "กล่องลอย", "403", "103",
        "ท่อขาว 25", "ท่อขาว 16", "ท่อขาว", "THW 1x2.5", "THW 1*2.5", "THW 2.5",
        "VAF 2x2.5", "VAF 2*2.5", "VAF 2x1", "VAF 2*1", "ลูกกอล์ฟ", "ลูกแก้ว", "ลูกกลิ้ง", "ลูกถ้วย"
    ]
    print("\n=== PRODUCT SEARCH ===")
    for q in queries:
        cur.execute("SELECT id, name, barcode, retailPrice, costPrice, isActive FROM product WHERE name LIKE %s LIMIT 10", (f"%{q}%",))
        prods = cur.fetchall()
        if prods:
            print(f"-- Query '{q}' ({len(prods)} found):")
            for pr in prods:
                print(f"   [{pr['id']}] {pr['name']} | barcode: {pr['barcode']} | cost: ฿{pr['costPrice']} | retail: ฿{pr['retailPrice']}")

import invoice_engine
import json
drafts = invoice_engine.get_invoice_drafts()
for k, v in drafts.items():
    if '325dac29' in k:
        print(f"\n=== DRAFT {k} ===")
        print(json.dumps(v, ensure_ascii=False, indent=2, default=str))

