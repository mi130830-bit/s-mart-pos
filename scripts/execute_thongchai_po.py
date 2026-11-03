import sys
sys.path.insert(0, '/opt/smartpos_ai')
import invoice_engine
from invoice_engine.engine import DRAFT_LOCK, get_db_connection
import json

draft_id = 'INV-342fc34e917245009195'

items_mapped = [
    {
        "name": "แร็ก 2 ช่อง",
        "pos_name": "ขาแลค2ช่อง",
        "product_id": 1783,
        "barcode": "965352",
        "unit": "อัน",
        "invoice_unit": "อัน",
        "qty": 50.0,
        "invoice_qty": 50.0,
        "quantity_factor": 1.0,
        "cost_price": 37.0,
        "amount": 1850.0,
        "retail_price": 60.0,
        "old_cost": 36.61,
        "cost_diff": 0.39,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "บล็อกลอย 2*4 O-Sawa",
        "pos_name": "บล็อกลอย2*4 O-Sawa",
        "product_id": 3011,
        "barcode": "40069",
        "unit": "อัน",
        "invoice_unit": "ลัง",
        "qty": 50.0,
        "invoice_qty": 1.0,
        "quantity_factor": 50.0,
        "cost_price": 17.0,
        "amount": 850.0,
        "retail_price": 25.0,
        "old_cost": 16.0,
        "cost_diff": 1.0,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "ท่อขาว 25mm 50x48",
        "pos_name": "ท่อขาว25มม. 3ม.ZB",
        "product_id": 3124,
        "barcode": "40206",
        "unit": "เส้น",
        "invoice_unit": "มัด",
        "qty": 150.0,
        "invoice_qty": 3.0,
        "quantity_factor": 50.0,
        "cost_price": 48.0,
        "amount": 7200.0,
        "retail_price": 65.0,
        "old_cost": 49.0,
        "cost_diff": -1.0,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "ท่อขาว 16mm 50x24",
        "pos_name": "ท่อขาว 16มม. 3 เมตร",
        "product_id": 527,
        "barcode": "8858928707196",
        "unit": "เส้น",
        "invoice_unit": "มัด",
        "qty": 250.0,
        "invoice_qty": 5.0,
        "quantity_factor": 50.0,
        "cost_price": 24.0,
        "amount": 6000.0,
        "retail_price": 32.0,
        "old_cost": 24.0,
        "cost_diff": 0.0,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "THW 1x2.5 แดง icon",
        "pos_name": "สายไฟ1*2.5แดง ม้วน",
        "product_id": 5980,
        "barcode": "00034",
        "unit": "ม้วน",
        "invoice_unit": "ม้วน",
        "qty": 5.0,
        "invoice_qty": 5.0,
        "quantity_factor": 1.0,
        "cost_price": 565.0,
        "amount": 2825.0,
        "retail_price": 1150.0,
        "old_cost": 880.0,
        "cost_diff": -315.0,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "VAF 2x2.5 100ม. KTO",
        "pos_name": "สายไฟVAF2*2.5 100ม. ม้วน",
        "product_id": 6207,
        "barcode": "791234",
        "unit": "ม้วน",
        "invoice_unit": "ม้วน",
        "qty": 5.0,
        "invoice_qty": 5.0,
        "quantity_factor": 1.0,
        "cost_price": 1800.0,
        "amount": 9000.0,
        "retail_price": 1725.0,
        "old_cost": 1515.0,
        "cost_diff": 285.0,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "VAF 2x2.5 50ม. STT",
        "pos_name": "สายไฟVAF2*2.5 50ม.",
        "product_id": 2979,
        "barcode": "40012",
        "unit": "ม้วน",
        "invoice_unit": "ม้วน",
        "qty": 5.0,
        "invoice_qty": 5.0,
        "quantity_factor": 1.0,
        "cost_price": 1000.0,
        "amount": 5000.0,
        "retail_price": 1150.0,
        "old_cost": 875.0,
        "cost_diff": 125.0,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "VAF 2x1 100ม. STT",
        "pos_name": "สายไฟVAF2*1 100ม. ม้วน",
        "product_id": 6205,
        "barcode": "949371",
        "unit": "ม้วน",
        "invoice_unit": "ม้วน",
        "qty": 2.0,
        "invoice_qty": 2.0,
        "quantity_factor": 1.0,
        "cost_price": 830.0,
        "amount": 1660.0,
        "retail_price": 800.0,
        "old_cost": 616.11,
        "cost_diff": 213.89,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "VAF 2x1 30ม. STT",
        "pos_name": "สายไฟVAF2*1 30ม.",
        "product_id": 2972,
        "barcode": "40001",
        "unit": "ม้วน",
        "invoice_unit": "ม้วน",
        "qty": 10.0,
        "invoice_qty": 10.0,
        "quantity_factor": 1.0,
        "cost_price": 255.0,
        "amount": 2550.0,
        "retail_price": 330.0,
        "old_cost": 193.88,
        "cost_diff": 61.12,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "ลูกถ้วย",
        "pos_name": "ลูกแลค",
        "product_id": 4948,
        "barcode": "053527",
        "unit": "ลูก",
        "invoice_unit": "ลัง",
        "qty": 96.0,
        "invoice_qty": 2.0,
        "quantity_factor": 48.0,
        "cost_price": 8.75,
        "amount": 840.0,
        "retail_price": 15.0,
        "old_cost": 8.75,
        "cost_diff": 0.0,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    }
]

with DRAFT_LOCK:
    drafts = invoice_engine.get_invoice_drafts()
    draft = drafts.get(draft_id)
    if not draft:
        print("Draft not found:", draft_id)
        sys.exit(1)

    print("Updating draft metadata & items...")
    draft['supplierId'] = 1
    draft['supplierName'] = 'ธงชัย'
    draft['invoiceDate'] = '2026-10-12'
    draft['orderRef'] = 'ร้านธงชัย (ใบส่งของ 12 ต.ค. 69)'
    draft['items'] = items_mapped
    draft['foundCount'] = len(items_mapped)
    draft['totalCount'] = len(items_mapped)
    draft['subtotal'] = 37775.0
    draft['grandTotal'] = 37775.0
    draft['priceChangeCount'] = sum(1 for it in items_mapped if it.get('cost_diff', 0) > 0)
    draft['priceChanges'] = [
        {"name": it['pos_name'], "old_cost": it['old_cost'], "new_cost": it['cost_price'], "diff": it['cost_diff']}
        for it in items_mapped if it.get('cost_diff', 0) != 0
    ]

    invoice_engine.save_invoice_draft(draft_id, draft)

print("Saved draft. Now creating PO in POS...")
res = invoice_engine.create_purchase_order_from_invoice(draft_id)
print("\n=== CREATE PO RESULT ===")
print("Success:", res.get('success'))
print("PO ID:", res.get('po_id'))
if res.get('warning'):
    print("Warning:", res.get('warning'))
if res.get('error'):
    print("Error:", res.get('error'))

if res.get('success'):
    po_id = res.get('po_id')
    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            cur.execute("""
                SELECT po.id, po.documentNo, s.name as supplier, po.totalAmount, po.status, po.note, po.createdAt
                FROM purchase_order po
                JOIN supplier s ON s.id=po.supplierId
                WHERE po.id = %s
            """, (po_id,))
            po_row = cur.fetchone()
            print("\n=== PO ROW IN DB ===")
            print(po_row)

            cur.execute("""
                SELECT id, productId, productName, quantity, costPrice, total
                FROM purchase_order_item
                WHERE poId = %s
            """, (po_id,))
            items = cur.fetchall()
            print("\n=== PO ITEMS IN DB ===")
            for it in items:
                print(f"  - [{it['productId']}] {it['productName']}: {it['quantity']} @ ฿{it['costPrice']} = ฿{it['total']}")
    finally:
        conn.close()
