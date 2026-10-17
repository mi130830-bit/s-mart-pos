import os
import sys
import time
import uuid
from decimal import Decimal

os.chdir('/opt/smartpos_ai')
sys.path.insert(0, '/opt/smartpos_ai')

import invoice_engine
from invoice_engine.engine import DRAFT_LOCK, get_db_connection
from invoice_engine.pos_matcher import save_supplier_learned_mapping
import telegram_ai_bot

chat_id = 5637538985
photo_path = '/tmp/odthon_bill.jpg'

conn = get_db_connection()
try:
    with conn.cursor() as cur:
        conn.begin()
        print("1. Consolidating 3-inch wheel products...")
        # Wheel IDs: 811 (main), 1580, 1579, 4023, 4024
        wheel_barcodes = {
            1580: '0001323',
            1579: '0001324',
            4023: '60677',
            4024: '60679'
        }

        # Clear barcodes on deactivated products to prevent unique index collisions
        for pid, bcode in wheel_barcodes.items():
            cur.execute("UPDATE product SET barcode = NULL, isActive = 0, stockQuantity = 0, updatedAt = NOW() WHERE id = %s", (pid,))
            # Insert into product_barcode for 811
            cur.execute("SELECT id FROM product_barcode WHERE barcode = %s", (bcode,))
            if not cur.fetchone():
                cur.execute("INSERT INTO product_barcode (productId, barcode, unitName, price, quantity) VALUES (811, %s, 'ลูก', 130.00, 1.0)", (bcode,))
                print(f"Mapped secondary barcode {bcode} to product 811")

        # Update 811 to be unified 3" wheel
        cur.execute("""UPDATE product 
                       SET name = 'ล้อร่องกลม/ฉาก 3"', 
                           costPrice = 105.00, 
                           retailPrice = 130.00, 
                           supplierId = 2, 
                           stockQuantity = 0, 
                           isActive = 1, 
                           updatedAt = NOW() 
                       WHERE id = 811""")
        print("Product [811] updated as unified 'ล้อร่องกลม/ฉาก 3\"' and stock zeroed!")

        print("\n2. Updating other existing products in DB...")
        # 6273: ตะปูดำ 25*20มม. -> ตะปูคอนกรีตดำ 25x2.0มม. META
        cur.execute("""UPDATE product 
                       SET name = 'ตะปูคอนกรีตดำ 25x2.0มม. META', 
                           costPrice = 12.95, 
                           supplierId = 2, 
                           updatedAt = NOW() 
                       WHERE id = 6273""")

        # Update supplierId = 2 for other items
        for pid in [3925, 3926, 4530, 1389, 6367, 1391, 876, 421, 1227]:
            cur.execute("UPDATE product SET supplierId = 2, updatedAt = NOW() WHERE id = %s", (pid,))

        conn.commit()
        print("Products updated successfully!")
finally:
    conn.close()

print("\n3. Teaching Jennie synonyms for ร้านอดทน (Supplier ID 2)...")
save_supplier_learned_mapping(2, 'ตะปูคอนกรีต META ( ดำ ) # 25x2.0 mm.', 6273, 1, invoice_unit='กล่อง', invoice_code='')
save_supplier_learned_mapping(2, 'ตะปูคอนกรีต META ( ดำ ) # 25x2.0 mm.(แถม)', 6273, 1, invoice_unit='กล่อง', invoice_code='')
save_supplier_learned_mapping(2, 'ล้อร่องกลม (U) เหล็กเหนียว หนา 1" # 3"', 811, 1, invoice_unit='ลูก', invoice_code='')
save_supplier_learned_mapping(2, 'ล้อร่องฉาก (V) เหล็กเหนียว หนา 1"x3"', 811, 1, invoice_unit='ลูก', invoice_code='')
save_supplier_learned_mapping(2, 'กระดาษกาวย่น Louis 20Y # 1 นิ้ว (72ม้วน)', 3925, 1, invoice_unit='ม้วน', invoice_code='')
save_supplier_learned_mapping(2, 'กระดาษกาวย่น Louis 20Y # 1.1/2 นิ้ว (48ม้วน)', 3926, 1, invoice_unit='ม้วน', invoice_code='')
save_supplier_learned_mapping(2, 'ขาประคอง 3" ล้อเดี่ยว', 4530, 1, invoice_unit='ชุด', invoice_code='')
save_supplier_learned_mapping(2, 'เชลแล็กทาไม้หัวสิงห์ # 2 [0.48L] (ประดู่)', 1389, 12, invoice_unit='โหล', invoice_code='')
save_supplier_learned_mapping(2, 'เชลแล็กทาไม้หัวสิงห์ # 5 [0.48L] (เชลแล็กขาว)', 6367, 12, invoice_unit='โหล', invoice_code='')
save_supplier_learned_mapping(2, 'แลคเกอร์หัวสิงห์ # 6 [0.48L] (แลคเกอร์สำเร็จ)', 1391, 12, invoice_unit='โหล', invoice_code='')
save_supplier_learned_mapping(2, 'ยูรีเทนสี 3IN1 GALANT GG-9901 [1.75ลิตร]', 876, 1, invoice_unit='กล.', invoice_code='')
save_supplier_learned_mapping(2, 'ยูรีเทนสี 3IN1 GALANT GG-9904 [1.75ลิตร]', 421, 1, invoice_unit='กล.', invoice_code='')
save_supplier_learned_mapping(2, 'แลคเกอร์ซีลเลอร์ LOBSTER L2000 [0.875L]', 1227, 1, invoice_unit='กป.', invoice_code='')
print("Synonyms saved successfully!")

print("\n4. Creating draft and PO directly...")
draft_id = "INV-" + uuid.uuid4().hex[:20]

items_mapped = [
    {
        "name": "ตะปูคอนกรีต META (ดำ) # 25x2.0 mm. (ซื้อ 100 แถม 10)",
        "pos_name": "ตะปูคอนกรีตดำ 25x2.0มม. META",
        "product_id": 6273,
        "barcode": "080030",
        "unit": "กล่อง",
        "invoice_unit": "กล่อง",
        "qty": 110.0,
        "invoice_qty": 110.0,
        "quantity_factor": 1.0,
        "cost_price": 12.9545,
        "amount": 1425.0,
        "retail_price": 20.0,
        "old_cost": 14.0,
        "cost_diff": -1.05,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "ล้อร่องกลม(U) + ล้อร่องฉาก(V) 3\" เหล็กเหนียว (30+30)",
        "pos_name": "ล้อร่องกลม/ฉาก 3\"",
        "product_id": 811,
        "barcode": "0001663",
        "unit": "ลูก",
        "invoice_unit": "ลูก",
        "qty": 60.0,
        "invoice_qty": 60.0,
        "quantity_factor": 1.0,
        "cost_price": 105.0,
        "amount": 6300.0,
        "retail_price": 130.0,
        "old_cost": 97.5,
        "cost_diff": 7.5,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "กระดาษกาวย่น Louis 20Y # 1 นิ้ว (72ม้วน)",
        "pos_name": "กระดาษกาว1",
        "product_id": 3925,
        "barcode": "60570",
        "unit": "ม้วน",
        "invoice_unit": "ม้วน",
        "qty": 72.0,
        "invoice_qty": 72.0,
        "quantity_factor": 1.0,
        "cost_price": 12.5,
        "amount": 900.0,
        "retail_price": 20.0,
        "old_cost": 12.19,
        "cost_diff": 0.31,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "กระดาษกาวย่น Louis 20Y # 1.1/2 นิ้ว (48ม้วน)",
        "pos_name": "กระดาษกาว1.5*20หลา",
        "product_id": 3926,
        "barcode": "60571",
        "unit": "ม้วน",
        "invoice_unit": "ม้วน",
        "qty": 48.0,
        "invoice_qty": 48.0,
        "quantity_factor": 1.0,
        "cost_price": 18.75,
        "amount": 900.0,
        "retail_price": 25.0,
        "old_cost": 18.0,
        "cost_diff": 0.75,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "ขาประคอง 3\" ล้อเดี่ยว (ประกับขาล้อ)",
        "pos_name": "ประกับขาล้อ",
        "product_id": 4530,
        "barcode": "341450",
        "unit": "ชุด",
        "invoice_unit": "ชุด",
        "qty": 30.0,
        "invoice_qty": 30.0,
        "quantity_factor": 1.0,
        "cost_price": 38.0,
        "amount": 1140.0,
        "retail_price": 50.0,
        "old_cost": 32.0,
        "cost_diff": 6.0,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "เชลแล็กทาไม้หัวสิงห์ # 2 [0.48L] (ประดู่)",
        "pos_name": "แชล็ค หัวสิงห์#2 ประดู่ 0.48ลิตร",
        "product_id": 1389,
        "barcode": "8858776943531",
        "unit": "ขวด",
        "invoice_unit": "โหล",
        "qty": 12.0,
        "invoice_qty": 1.0,
        "quantity_factor": 12.0,
        "cost_price": 51.6667,
        "amount": 620.0,
        "retail_price": 65.0,
        "old_cost": 45.25,
        "cost_diff": 6.42,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "เชลแล็กทาไม้หัวสิงห์ # 5 [0.48L] (เชลแล็กขาว)",
        "pos_name": "แชล็คทาไม้#5 0.48L",
        "product_id": 6367,
        "barcode": "8858776943623",
        "unit": "ขวด",
        "invoice_unit": "โหล",
        "qty": 12.0,
        "invoice_qty": 1.0,
        "quantity_factor": 12.0,
        "cost_price": 61.6667,
        "amount": 740.0,
        "retail_price": 65.0,
        "old_cost": 50.0,
        "cost_diff": 11.67,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "แลคเกอร์หัวสิงห์ # 6 [0.48L] (แลคเกอร์สำเร็จ)",
        "pos_name": "แลคเกอร์เงา 0.48ลิตร",
        "product_id": 1391,
        "barcode": "8858776944514",
        "unit": "ขวด",
        "invoice_unit": "โหล",
        "qty": 12.0,
        "invoice_qty": 1.0,
        "quantity_factor": 12.0,
        "cost_price": 63.3333,
        "amount": 760.0,
        "retail_price": 80.0,
        "old_cost": 63.33,
        "cost_diff": 0.0,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "ยูรีเทนสี 3IN1 GALANT GG-9901 [1.75ลิตร]",
        "pos_name": "ยูรีเทน9901 1.75 สักทอง",
        "product_id": 876,
        "barcode": "8858776900558",
        "unit": "กล.",
        "invoice_unit": "กล.",
        "qty": 12.0,
        "invoice_qty": 12.0,
        "quantity_factor": 1.0,
        "cost_price": 364.0,
        "amount": 4368.0,
        "retail_price": 370.0,
        "old_cost": 281.0,
        "cost_diff": 83.0,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "ยูรีเทนสี 3IN1 GALANT GG-9904 [1.75ลิตร]",
        "pos_name": "ยูรีเทน 3in1 gg9904 ไม้ดู่ 1.75ล.",
        "product_id": 421,
        "barcode": "8858776900572",
        "unit": "กล.",
        "invoice_unit": "กล.",
        "qty": 6.0,
        "invoice_qty": 6.0,
        "quantity_factor": 1.0,
        "cost_price": 364.0,
        "amount": 2184.0,
        "retail_price": 370.0,
        "old_cost": 281.0,
        "cost_diff": 83.0,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "แลคเกอร์ซีลเลอร์ LOBSTER L2000 [0.875L]",
        "pos_name": "แชนดิ้งแลคเกอร์ L2000 0.875ลิตร",
        "product_id": 1227,
        "barcode": "8858776945610",
        "unit": "กป.",
        "invoice_unit": "กป.",
        "qty": 12.0,
        "invoice_qty": 12.0,
        "quantity_factor": 1.0,
        "cost_price": 135.0,
        "amount": 1620.0,
        "retail_price": 155.0,
        "old_cost": 115.42,
        "cost_diff": 19.58,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    }
]

# Generate PDF
inv_no_clean = "ORTA6910000028"
pdf_filename = f"{inv_no_clean}_{int(time.time())}.pdf"
local_pdf_path = f"/tmp/{pdf_filename}"
pdf_url = ""
try:
    from invoice_engine.pdf_generator import generate_invoice_pdf
    import subprocess
    generate_invoice_pdf(
        supplier_name="อดทน",
        inv_no="ORTA6910000028",
        inv_date="2026-10-09",
        order_ref="ใบยืมสินค้า / ธานินทร์ 080-5555660",
        items=items_mapped,
        subtotal=20957.0,
        vat=0.0,
        grand_total=20957.0,
        output_path=local_pdf_path,
        image_path=[photo_path],
        notes=[]
    )
    subprocess.run(
        ["scp", "-o", "StrictHostKeyChecking=no", local_pdf_path, f"root@192.168.1.202:/opt/pos_backend/public/invoices/{pdf_filename}"],
        check=True, timeout=10
    )
    pdf_url = f"https://api.namecheap.work/public/invoices/{pdf_filename}"
    print(f"Generated and uploaded PDF: {pdf_url}")
except Exception as e:
    print(f"Warning PDF generation: {e}")

draft_data = {
    "draftId": draft_id,
    "supplierId": 2,
    "supplierName": "อดทน",
    "invoiceNo": "ORTA6910000028",
    "documentNo": "ORTA6910000028",
    "invoiceDate": "2026-10-09",
    "dueDate": "2026-11-08",
    "creditDays": 30,
    "paymentTerms": "เครดิต 30 วัน",
    "orderRef": "ใบยืมสินค้า / ธานินทร์ 080-5555660",
    "subtotal": 20957.0,
    "vat": 0.0,
    "grandTotal": 20957.0,
    "items": items_mapped,
    "foundCount": 11,
    "totalCount": 11,
    "priceChangeCount": 0,
    "priceChanges": [],
    "pdfUrl": pdf_url,
    "imagePaths": [photo_path],
    "handwrittenNotes": [],
    "status": "PENDING",
    "reviewIssues": [],
    "sourceHash": "odthon_orta6910000028",
    "ownerChatId": chat_id,
    "created_at": time.strftime('%Y-%m-%d %H:%M:%S'),
}

with DRAFT_LOCK:
    invoice_engine.save_invoice_draft(draft_id, draft_data)

print(f"Draft saved: {draft_id} | Total: ฿{draft_data['grandTotal']:,.2f}")

po_result = invoice_engine.create_purchase_order_from_invoice(draft_id)
if not po_result.get('success'):
    print(f"FAILED to create PO: {po_result.get('error')}")
    sys.exit(1)

po_id = po_result['po_id']
draft = po_result['draft']
created = po_result['created_items']
print(f"SUCCESS: Created PO #{po_id} in POS!")

items_summary = ""
for it in created:
    items_summary += f"  • <b>{it['name']}</b>: {it['qty']:.0f} (@ ฿{it['cost']:.2f} = ฿{it['total']:,.2f})\n"

ans = (
    f"✅ <b>น้องเจนนี่สร้างใบสั่งซื้อ (PO) ร้านอดทน ในระบบ POS เรียบร้อยแล้วค่ะพี่ติ!</b> 📋🎉\n\n"
    f"• 🆔 <b>รหัสใบสั่งซื้อ:</b> <b>PO #{po_id}</b> (สถานะ: รอตรวจรับ / ORDERED)\n"
    f"• 🏢 <b>ซัพพลายเออร์:</b> {draft['supplierName']} (ร้านอดทน / ID 2)\n"
    f"• 📄 <b>อ้างอิงบิล:</b> <code>{draft['invoiceNo']}</code> ({draft.get('orderRef')})\n"
    f"• 📅 <b>วันที่บิล:</b> {draft['invoiceDate']} (เครดิต: {draft.get('creditDays')} วัน | ครบกำหนด: {draft.get('dueDate')})\n"
    f"• 💵 <b>ยอดเงินรวม:</b> <b>฿{draft['grandTotal']:,.2f}</b>\n"
    f"• 📦 <b>รายการสินค้า (11 รายการ ยุบรวมและเฉลี่ยโปรสมบูรณ์):</b>\n{items_summary}\n"
    f"🛡️ <b>การจัดการล้อ 3 นิ้ว:</b>\n"
    f"<i>- รวมรหัส [811] เป็น 'ล้อร่องกลม/ฉาก 3\"' (สต็อกเดิมปรับ 0)\n"
    f"- ปรับสต็อกล้อ 3\" ยี่ห้ออื่นๆ 4 ตัวเป็น 0 และนำบาร์โค้ดมาผูกเป็นบาร์โค้ดสำรองของ [811] เรียบร้อยค่ะ!\n"
    f"พี่ติหรือพนักงานหน้าร้านสามารถไปที่เมนู <b>'รับสินค้าเข้าสต็อก' ➔ แถบ 'รายการใบสั่งซื้อ'</b> เพื่อตรวจรับของจริงได้เลยค่ะ 😊💖</i>"
)

try:
    if os.path.exists(photo_path):
        with open(photo_path, 'rb') as pf:
            telegram_ai_bot.bot.send_photo(chat_id, pf, caption="📸 <b>ภาพถ่ายบิลส่งของ ร้านอดทน ค่ะ</b> 👇", parse_mode="HTML")
    telegram_ai_bot.bot.send_message(chat_id, ans, parse_mode="HTML")
    print("Telegram notification sent successfully!")
except Exception as te:
    print(f"Warning sending Telegram: {te}")
