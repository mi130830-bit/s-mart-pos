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
photo_path = '/tmp/tn_bill.jpg'

conn = get_db_connection()
try:
    with conn.cursor() as cur:
        conn.begin()
        print("1. Updating existing products [3443], [3444], [3445]...")
        # 1. 3444: 1กก.
        cur.execute("""UPDATE product 
                       SET name = 'ตะปูสังกะสีใหญ่ 2.5*11 (1กก.)', 
                           supplierId = 14, 
                           costPrice = 66.67, 
                           updatedAt = NOW() 
                       WHERE id = 3444""")
        # 2. 3443: 1/2กก.
        cur.execute("""UPDATE product 
                       SET name = 'ตะปูสังกะสีใหญ่ 2.5*11 (1/2กก.)', 
                           supplierId = 14, 
                           costPrice = 33.34, 
                           updatedAt = NOW() 
                       WHERE id = 3443""")
        # 3. 3445: ลัง 18กก.
        cur.execute("""UPDATE product 
                       SET name = 'ตะปูสังกะสีใหญ่ 2.5*11 (ลัง 18กก.)', 
                           supplierId = 14, 
                           costPrice = 1200.00, 
                           retailPrice = 1600.00,
                           updatedAt = NOW() 
                       WHERE id = 3445""")
        conn.commit()
        print("Products updated successfully!")
finally:
    conn.close()

print("\n2. Teaching Jennie synonyms for TN (Supplier ID 14)...")
save_supplier_learned_mapping(14, 'ตะปูสังกะสี ชุบซิงค์(2.5"x11)', 3444, 18, invoice_unit='ลัง', invoice_code='')
save_supplier_learned_mapping(14, 'ตะปูสังกะสี ชุบซิงค์ (2.5"x11)', 3444, 18, invoice_unit='ลัง', invoice_code='')
save_supplier_learned_mapping(14, 'ตะปูสังกะสี 2.5*11', 3444, 1, invoice_unit='กก.', invoice_code='')
save_supplier_learned_mapping(14, 'ตะปูสังกะสีใหญ่ 2.5*11', 3444, 1, invoice_unit='กก.', invoice_code='')
save_supplier_learned_mapping(14, 'ตะปูสังกะสีใหญ่ 2.5*11 (1กก.)', 3444, 1, invoice_unit='กก.', invoice_code='')
print("Synonyms saved successfully!")

print("\n3. Creating draft and PO directly...")
draft_id = "INV-" + uuid.uuid4().hex[:20]

items_mapped = [
    {
        "name": 'ตะปูสังกะสี ชุบซิงค์(2.5"x11)',
        "pos_name": "ตะปูสังกะสีใหญ่ 2.5*11 (1กก.)",
        "product_id": 3444,
        "barcode": "60037",
        "unit": "กก.",
        "invoice_unit": "ลัง",
        "qty": 54.0,
        "invoice_qty": 3.0,
        "quantity_factor": 18.0,
        "cost_price": 66.6667,
        "amount": 3600.0,
        "retail_price": 90.0,
        "old_cost": 66.67,
        "cost_diff": 0.0,
        "match_reason": "confirmed_user_choice",
        "candidates": []
    }
]

# Generate PDF
inv_no_clean = "IV2708597"
pdf_filename = f"{inv_no_clean}_{int(time.time())}.pdf"
local_pdf_path = f"/tmp/{pdf_filename}"
pdf_url = ""
try:
    from invoice_engine.pdf_generator import generate_invoice_pdf
    import subprocess
    generate_invoice_pdf(
        supplier_name="TN",
        inv_no="IV2708597",
        inv_date="2026-10-10",
        order_ref="สหหล่มสัก ขนส่ง",
        items=items_mapped,
        subtotal=3600.0,
        vat=0.0,
        grand_total=3600.0,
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
    "supplierId": 14,
    "supplierName": "TN",
    "invoiceNo": "IV2708597",
    "documentNo": "IV2708597",
    "invoiceDate": "2026-10-10",
    "dueDate": "2026-11-09",
    "creditDays": 30,
    "paymentTerms": "เครดิต 30 วัน",
    "orderRef": "สหหล่มสัก ขนส่ง",
    "subtotal": 3600.0,
    "vat": 0.0,
    "grandTotal": 3600.0,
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
    "sourceHash": "tn_iv2708597",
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
    items_summary += f"  • <b>{it['name']}</b>: {it['qty']:.0f} กก. (3 ลัง x 18 กก. @ ฿{it['cost']:.2f} = ฿{it['total']:,.2f})\n"

ans = (
    f"✅ <b>น้องเจนนี่สร้างใบสั่งซื้อ (PO) ร้าน T.N. เทรดดิ้ง ในระบบ POS เรียบร้อยแล้วค่ะพี่ติ!</b> 📋🎉\n\n"
    f"• 🆔 <b>รหัสใบสั่งซื้อ:</b> <b>PO #{po_id}</b> (สถานะ: รอตรวจรับ / ORDERED)\n"
    f"• 🏢 <b>ซัพพลายเออร์:</b> {draft['supplierName']} (ร้าน T.N. เทรดดิ้ง)\n"
    f"• 📄 <b>อ้างอิงบิล:</b> <code>{draft['invoiceNo']}</code> ({draft.get('orderRef')})\n"
    f"• 📅 <b>วันที่บิล:</b> {draft['invoiceDate']} (เครดิต: {draft.get('creditDays')} วัน | ครบกำหนด: {draft.get('dueDate')})\n"
    f"• 💵 <b>ยอดเงินรวม:</b> <b>฿{draft['grandTotal']:,.2f}</b>\n"
    f"• 📦 <b>รายการสินค้า (แปลงลังละ 18 กก.):</b>\n{items_summary}\n"
    f"🛡️ <b>การจัดการสินค้ากลุ่มตะปูสังกะสีใหญ่ 2.5*11:</b>\n"
    f"<i>- [3444] ตะปูสังกะสีใหญ่ 2.5*11 (1กก.) [ทุน ฿66.67 / ขาย ฿90.00 / บาร์โค้ด: 60037]\n"
    f"- [3443] ตะปูสังกะสีใหญ่ 2.5*11 (1/2กก.) [ทุน ฿33.34 / ขาย ฿45.00 / บาร์โค้ด: 60036]\n"
    f"- [3445] ตะปูสังกะสีใหญ่ 2.5*11 (ลัง 18กก.) [ทุน ฿1,200.00 / ขาย ฿1,600.00 / บาร์โค้ด: 60038]\n"
    f"- ผูกซัพพลายเออร์ TN (ID 14) ให้ทั้ง 3 รายการเรียบร้อยค่ะ!\n"
    f"พี่ติหรือพนักงานหน้าร้านสามารถไปที่เมนู <b>'รับสินค้าเข้าสต็อก' ➔ แถบ 'รายการใบสั่งซื้อ'</b> เพื่อตรวจรับของจริงได้เลยค่ะ 😊💖</i>"
)

try:
    if os.path.exists(photo_path):
        with open(photo_path, 'rb') as pf:
            telegram_ai_bot.bot.send_photo(chat_id, pf, caption="📸 <b>ภาพถ่ายบิลส่งของ ร้าน T.N. เทรดดิ้ง ค่ะ</b> 👇", parse_mode="HTML")
    telegram_ai_bot.bot.send_message(chat_id, ans, parse_mode="HTML")
    print("Telegram notification sent successfully!")
except Exception as te:
    print(f"Warning sending Telegram: {te}")
