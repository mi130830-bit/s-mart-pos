import os
import sys
import random
from decimal import Decimal
import time
import uuid

os.chdir('/opt/smartpos_ai')
sys.path.insert(0, '/opt/smartpos_ai')

import invoice_engine
from invoice_engine.engine import DRAFT_LOCK, get_db_connection
from invoice_engine.pos_matcher import save_supplier_learned_mapping
import telegram_ai_bot

chat_id = 5637538985
photo_path = '/tmp/homesquare_bill.jpg'

def generate_unique_barcode(cur):
    while True:
        code = str(random.randint(10000000, 99999999))
        cur.execute('''SELECT id FROM product WHERE barcode = %s
                       UNION ALL
                       SELECT productId FROM product_barcode WHERE barcode = %s
                       LIMIT 1''', (code, code))
        if not cur.fetchone():
            return code

conn = get_db_connection()
new_pid = None
try:
    with conn.cursor() as cur:
        conn.begin()
        print("1. Updating existing products [6328] and [6329]...")
        # Update 6329: ไม้มอบ สีสักอ่อน 006 HS
        cur.execute("""UPDATE product 
                       SET name = 'ไม้มอบ สีสักอ่อน 006 HS', unitId = 10, supplierId = 27, updatedAt = NOW() 
                       WHERE id = 6329""")
        # Update 6328: ไม้มอบ สีโอ๊คเงา 015 HS
        cur.execute("""UPDATE product 
                       SET name = 'ไม้มอบ สีโอ๊คเงา 015 HS', unitId = 10, supplierId = 27, updatedAt = NOW() 
                       WHERE id = 6328""")

        print("2. Checking/creating new product for สีไม้พยุงเงา 013 HS...")
        cur.execute("SELECT id, barcode FROM product WHERE name = 'ไม้มอบ สีพยุงเงา 013 HS' LIMIT 1")
        existing_new = cur.fetchone()
        if existing_new:
            new_pid = existing_new['id']
            new_barcode = existing_new['barcode']
            print(f"Product already exists: ID {new_pid} (barcode: {new_barcode})")
        else:
            new_barcode = generate_unique_barcode(cur)
            cur.execute("""INSERT INTO product 
                           (barcode, name, productType, categoryId, unitId, supplierId, costPrice, averageCostPrice, 
                            retailPrice, stockQuantity, trackStock, isActive, notes, createdAt, updatedAt, branchId)
                           VALUES (%s, %s, 29, 10, 10, 27, 39.77, 39.77, 65.00, 0, 1, 1, %s, NOW(), NOW(), 1)""",
                        (new_barcode, 'ไม้มอบ สีพยุงเงา 013 HS', 'สร้างโดยเจนนี่จากบิล IV-261010001 (HomeSquare)'))
            new_pid = cur.lastrowid
            print(f"Created new product: ID {new_pid} (barcode: {new_barcode})")

        conn.commit()
finally:
    conn.close()

print(f"\n3. Teaching Jennie synonyms for HomeSquare (Supplier ID 27)...")
# Save synonyms for 006 (PID 6329)
save_supplier_learned_mapping(27, 'ไม้มอบ สีสักอ่อน 006 HS', 6329, 1, invoice_unit='เส้น', invoice_code='B2002-006-3M')
save_supplier_learned_mapping(27, '[B2002-006-3M] ไม้มอบ 2 นิ้ว (45 มม. x 7 มม.) (006 สีไม้สักอ่อน, 3M)', 6329, 75, invoice_unit='กล่อง', invoice_code='B2002-006-3M')
save_supplier_learned_mapping(27, '006 สีไม้สักอ่อน', 6329, 1, invoice_unit='เส้น', invoice_code='B2002-006-3M')
save_supplier_learned_mapping(27, 'B2002-006-3M', 6329, 1, invoice_unit='เส้น', invoice_code='B2002-006-3M')

# Save synonyms for 013 (new_pid)
save_supplier_learned_mapping(27, 'ไม้มอบ สีพยุงเงา 013 HS', new_pid, 1, invoice_unit='เส้น', invoice_code='B2002-013-3M')
save_supplier_learned_mapping(27, '[B2002-013-3M] ไม้มอบ 2 นิ้ว (45 มม. x 7 มม.) (013 สีไม้พยุงเงา, 3M)', new_pid, 75, invoice_unit='กล่อง', invoice_code='B2002-013-3M')
save_supplier_learned_mapping(27, '013 สีไม้พยุงเงา', new_pid, 1, invoice_unit='เส้น', invoice_code='B2002-013-3M')
save_supplier_learned_mapping(27, 'B2002-013-3M', new_pid, 1, invoice_unit='เส้น', invoice_code='B2002-013-3M')

# Save synonyms for 015 (PID 6328)
save_supplier_learned_mapping(27, 'ไม้มอบ สีโอ๊คเงา 015 HS', 6328, 1, invoice_unit='เส้น', invoice_code='B2002-015-3M')
save_supplier_learned_mapping(27, '[B2002-015-3M] ไม้มอบ 2 นิ้ว (45 มม. x 7 มม.) (015 สีไม้อ๊อคเงา, 3M)', 6328, 75, invoice_unit='กล่อง', invoice_code='B2002-015-3M')
save_supplier_learned_mapping(27, '015 สีไม้อ๊อคเงา', 6328, 1, invoice_unit='เส้น', invoice_code='B2002-015-3M')
save_supplier_learned_mapping(27, 'B2002-015-3M', 6328, 1, invoice_unit='เส้น', invoice_code='B2002-015-3M')

print("Synonyms saved successfully!")

print("\n4. Creating draft and PO directly...")
draft_id = "INV-" + uuid.uuid4().hex[:20]

# Math:
# 150 * 39.7667 = 5965.005 -> money = 5965.01
# 150 * 39.7667 = 5965.005 -> money = 5965.01
# 150 * 39.7665 = 5964.975 -> money = 5964.98
# Total: 5965.01 + 5965.01 + 5964.98 = 17,895.00 exactly!
items_mapped = [
    {
        "name": "ไม้มอบ สีสักอ่อน 006 HS",
        "pos_name": "ไม้มอบ สีสักอ่อน 006 HS",
        "product_id": 6329,
        "barcode": "23144649",
        "unit": "เส้น",
        "invoice_unit": "เส้น",
        "qty": 150.0,
        "invoice_qty": 150.0,
        "quantity_factor": 1.0,
        "cost_price": 39.7667,
        "amount": 5965.01,
        "retail_price": 65.0,
        "old_cost": 40.0,
        "cost_diff": -0.23,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "ไม้มอบ สีพยุงเงา 013 HS",
        "pos_name": "ไม้มอบ สีพยุงเงา 013 HS",
        "product_id": new_pid,
        "barcode": new_barcode,
        "unit": "เส้น",
        "invoice_unit": "เส้น",
        "qty": 150.0,
        "invoice_qty": 150.0,
        "quantity_factor": 1.0,
        "cost_price": 39.7667,
        "amount": 5965.01,
        "retail_price": 65.0,
        "old_cost": 39.77,
        "cost_diff": 0.0,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    },
    {
        "name": "ไม้มอบ สีโอ๊คเงา 015 HS",
        "pos_name": "ไม้มอบ สีโอ๊คเงา 015 HS",
        "product_id": 6328,
        "barcode": "23077140",
        "unit": "เส้น",
        "invoice_unit": "เส้น",
        "qty": 150.0,
        "invoice_qty": 150.0,
        "quantity_factor": 1.0,
        "cost_price": 39.7665,
        "amount": 5964.98,
        "retail_price": 65.0,
        "old_cost": 40.0,
        "cost_diff": -0.23,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    }
]

# Generate PDF
inv_no_clean = "IV_261010001"
pdf_filename = f"{inv_no_clean}_{int(time.time())}.pdf"
local_pdf_path = f"/tmp/{pdf_filename}"
pdf_url = ""
try:
    from invoice_engine.pdf_generator import generate_invoice_pdf
    import subprocess
    generate_invoice_pdf(
        supplier_name="HomeSquare",
        inv_no="IV-261010001",
        inv_date="2026-10-10",
        order_ref="QO-261009001 (HomeSquare โปร 5 แถม 1)",
        items=items_mapped,
        subtotal=17895.0,
        vat=0.0,
        grand_total=17895.0,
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
    "supplierId": 27,
    "supplierName": "HomeSquare",
    "invoiceNo": "IV-261010001",
    "documentNo": "IV-261010001",
    "invoiceDate": "2026-10-10",
    "dueDate": "2026-11-09",
    "creditDays": 30,
    "paymentTerms": "เครดิต 30 วัน",
    "orderRef": "QO-261009001 (HomeSquare โปร 5 แถม 1)",
    "subtotal": 17895.0,
    "vat": 0.0,
    "grandTotal": 17895.0,
    "items": items_mapped,
    "foundCount": 3,
    "totalCount": 3,
    "priceChangeCount": 0,
    "priceChanges": [],
    "pdfUrl": pdf_url,
    "imagePaths": [photo_path],
    "handwrittenNotes": [],
    "status": "PENDING",
    "reviewIssues": [],
    "sourceHash": "homesquare_iv261010001",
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

# Send Telegram notification
items_summary = ""
for it in created:
    items_summary += f"  • <b>{it['name']}</b>: {it['qty']:.0f} เส้น (@ ฿{it['cost']:.2f} = ฿{it['total']:,.2f})\n"

ans = (
    f"✅ <b>น้องเจนนี่สร้างใบสั่งซื้อ (PO) HomeSquare ในระบบ POS เรียบร้อยแล้วค่ะพี่ติ!</b> 📋🎉\n\n"
    f"• 🆔 <b>รหัสใบสั่งซื้อ:</b> <b>PO #{po_id}</b> (สถานะ: รอตรวจรับ / ORDERED)\n"
    f"• 🏢 <b>ซัพพลายเออร์:</b> {draft['supplierName']}\n"
    f"• 📄 <b>อ้างอิงบิล:</b> <code>{draft['invoiceNo']}</code> ({draft.get('orderRef')})\n"
    f"• 📅 <b>วันที่บิล:</b> {draft['invoiceDate']} (เครดิต: 30 วัน | ครบกำหนด: {draft.get('dueDate')})\n"
    f"• 💵 <b>ยอดเงินรวม:</b> <b>฿{draft['grandTotal']:,.2f}</b>\n"
    f"• 📦 <b>รายการไม้มอบ (โปร 5 แถม 1 เฉลี่ย ฿39.77/เส้น):</b>\n{items_summary}\n"
    f"📑 <b>เอกสารสรุปตรวจรับ & บิลต้นฉบับ (PDF):</b>\n"
    f"🔗 <a href='{draft.get('pdfUrl', '')}'>เปิดดูไฟล์ PDF ที่นี่</a>\n\n"
    f"🛡️ <b>การจัดการสินค้า:</b>\n"
    f"<i>- สินค้าเดิม [6329] และ [6328] ปรับชื่อเพิ่มรหัสสีและลงท้าย HS เรียบร้อย\n"
    f"- สินค้าใหม่ <b>ไม้มอบ สีพยุงเงา 013 HS</b> สร้างพร้อมสุ่มบาร์โค้ด <code>{new_barcode}</code> เรียบร้อยค่ะ!\n"
    f"พี่ติหรือพนักงานหน้าร้านสามารถไปที่เมนู <b>'รับสินค้าเข้าสต็อก' ➔ แถบ 'รายการใบสั่งซื้อ'</b> เพื่อตรวจรับของจริงได้เลยค่ะ 😊💖</i>"
)

try:
    if os.path.exists(photo_path):
        with open(photo_path, 'rb') as pf:
            telegram_ai_bot.bot.send_photo(chat_id, pf, caption="📸 <b>ภาพถ่ายบิลส่งของ HomeSquare ค่ะ</b> 👇", parse_mode="HTML")
    telegram_ai_bot.bot.send_message(chat_id, ans, parse_mode="HTML")
    print("Telegram notification sent successfully!")
except Exception as te:
    print(f"Warning sending Telegram: {te}")
