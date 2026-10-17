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
photo_path = '/tmp/saharee_bill.jpg'

conn = get_db_connection()
supplier_id = None
try:
    with conn.cursor() as cur:
        conn.begin()
        print("1. Checking/creating supplier 'บจก.สหอารีย์อินดัสทรี'...")
        cur.execute("SELECT id FROM supplier WHERE name = 'บจก.สหอารีย์อินดัสทรี' LIMIT 1")
        row = cur.fetchone()
        if row:
            supplier_id = row['id']
            print(f"Supplier exists: ID {supplier_id}")
        else:
            cur.execute("""INSERT INTO supplier 
                           (name, code, phone, address, creditDays)
                           VALUES ('บจก.สหอารีย์อินดัสทรี', 'SAI', '02-8858921', '', 5)""")
            supplier_id = cur.lastrowid
            print(f"Created supplier: ID {supplier_id}")

        print("\n2. Updating product [2736] ท่อpvc3/4\" 8.5...")
        cur.execute("""UPDATE product 
                       SET costPrice = 28.09, 
                           supplierId = %s, 
                           updatedAt = NOW() 
                       WHERE id = 2736""", (supplier_id,))
        conn.commit()
        print("Product [2736] updated!")
finally:
    conn.close()

print(f"\n3. Teaching Jennie synonyms for บจก.สหอารีย์อินดัสทรี (Supplier ID {supplier_id})...")
save_supplier_learned_mapping(supplier_id, '3/4" ท่อฟ้า (8.5) ปลายเรียบ DSAI. (25ส/มัด) @ 63.5', 2736, 1, invoice_unit='เส้น', invoice_code='3-SAI')
save_supplier_learned_mapping(supplier_id, '3/4" ท่อฟ้า (8.5) ปลายเรียบ DSAI.', 2736, 1, invoice_unit='เส้น', invoice_code='3-SAI')
save_supplier_learned_mapping(supplier_id, '3/4" ท่อฟ้า (8.5)', 2736, 1, invoice_unit='เส้น', invoice_code='3-SAI')
save_supplier_learned_mapping(supplier_id, 'ท่อpvc3/4" 8.5', 2736, 1, invoice_unit='เส้น', invoice_code='3-SAI')
print("Synonyms saved successfully!")

print("\n4. Creating draft and PO directly...")
draft_id = "INV-" + uuid.uuid4().hex[:20]

items_mapped = [
    {
        "name": '3/4" ท่อฟ้า (8.5) ปลายเรียบ DSAI. (25ส/มัด)',
        "pos_name": 'ท่อpvc3/4" 8.5',
        "product_id": 2736,
        "barcode": "30003",
        "unit": "เส้น",
        "invoice_unit": "เส้น",
        "qty": 100.0,
        "invoice_qty": 100.0,
        "quantity_factor": 1.0,
        "cost_price": 26.2527,
        "amount": 2625.27,
        "retail_price": 45.0,
        "old_cost": 34.14,
        "cost_diff": -7.89,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    }
]

# Generate PDF
inv_no_clean = "IV3_6910_0431"
pdf_filename = f"{inv_no_clean}_{int(time.time())}.pdf"
local_pdf_path = f"/tmp/{pdf_filename}"
pdf_url = ""
try:
    from invoice_engine.pdf_generator import generate_invoice_pdf
    import subprocess
    generate_invoice_pdf(
        supplier_name="บจก.สหอารีย์อินดัสทรี",
        inv_no="IV3-6910/0431",
        inv_date="2026-10-14",
        order_ref="สหหล่มสักขนส่ง / 3-SAI",
        items=items_mapped,
        subtotal=2625.27,
        vat=183.77,
        grand_total=2809.04,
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
    "supplierId": supplier_id,
    "supplierName": "บจก.สหอารีย์อินดัสทรี",
    "invoiceNo": "IV3-6910/0431",
    "documentNo": "IV3-6910/0431",
    "invoiceDate": "2026-10-14",
    "dueDate": "2026-10-19",
    "creditDays": 5,
    "paymentTerms": "S6 (ครบกำหนด 19/10/2569)",
    "orderRef": "สหหล่มสักขนส่ง / 3-SAI",
    "subtotal": 2625.27,
    "vat": 183.77,
    "grandTotal": 2809.04,
    "items": items_mapped,
    "foundCount": 1,
    "totalCount": 1,
    "priceChangeCount": 0,
    "priceChanges": [],
    "pdfUrl": pdf_url,
    "imagePaths": [photo_path],
    "handwrittenNotes": [],
    "status": "PENDING",
    "reviewIssues": [],
    "sourceHash": "saharee_iv3_6910_0431",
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
    items_summary += f"  • <b>{it['name']}</b>: {it['qty']:.0f} เส้น (@ ฿{it['cost']:.2f} = ฿{it['total']:,.2f})\n"

ans = (
    f"✅ <b>น้องเจนนี่สร้างใบสั่งซื้อ (PO) บจก.สหอารีย์อินดัสทรี ในระบบ POS เรียบร้อยแล้วค่ะพี่ติ!</b> 📋🎉\n\n"
    f"• 🆔 <b>รหัสใบสั่งซื้อ:</b> <b>PO #{po_id}</b> (สถานะ: รอตรวจรับ / ORDERED)\n"
    f"• 🏢 <b>ซัพพลายเออร์:</b> {draft['supplierName']} (รหัสซัพพลายเออร์: {supplier_id})\n"
    f"• 📄 <b>อ้างอิงบิล:</b> <code>{draft['invoiceNo']}</code> ({draft.get('orderRef')})\n"
    f"• 📅 <b>วันที่บิล:</b> {draft['invoiceDate']} (ครบกำหนด: {draft.get('dueDate')})\n"
    f"• 💵 <b>ยอดรวมก่อน VAT:</b> ฿{draft['subtotal']:,.2f}\n"
    f"• 🧾 <b>ภาษีมูลค่าเพิ่ม (VAT 7%):</b> ฿{draft['vat']:,.2f}\n"
    f"• 💰 <b>ยอดสุทธิทั้งสิ้น:</b> <b>฿{draft['grandTotal']:,.2f}</b> (เฉลี่ยรวม VAT: <b>฿28.09 / เส้น</b>)\n"
    f"• 📦 <b>รายการท่อ PVC 8.5 (100 เส้น / 4 มัด):</b>\n{items_summary}\n"
    f"🛡️ <b>การจัดการสินค้า:</b>\n"
    f"<i>- จับคู่เข้ากับสินค้าเดิม [2736] <b>ท่อpvc3/4\" 8.5</b> (บาร์โค้ด: 30003)\n"
    f"- ปรับปรุงต้นทุนเฉลี่ยเป็น ฿28.09 และผูกซัพพลายเออร์เรียบร้อยค่ะ!\n"
    f"พี่ติหรือพนักงานหน้าร้านสามารถไปที่เมนู <b>'รับสินค้าเข้าสต็อก' ➔ แถบ 'รายการใบสั่งซื้อ'</b> เพื่อตรวจรับของจริงได้เลยค่ะ 😊💖</i>"
)

try:
    if os.path.exists(photo_path):
        with open(photo_path, 'rb') as pf:
            telegram_ai_bot.bot.send_photo(chat_id, pf, caption="📸 <b>ภาพถ่ายบิลส่งของ บจก.สหอารีย์อินดัสทรี ค่ะ</b> 👇", parse_mode="HTML")
    telegram_ai_bot.bot.send_message(chat_id, ans, parse_mode="HTML")
    print("Telegram notification sent successfully!")
except Exception as te:
    print(f"Warning sending Telegram: {te}")
