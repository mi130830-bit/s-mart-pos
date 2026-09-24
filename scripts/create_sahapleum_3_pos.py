import os
import sys
import json
import time
import uuid
import re
import subprocess
from decimal import Decimal

sys.path.append('/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection, save_invoice_draft
from invoice_engine.pdf_builder import generate_invoice_pdf
from invoice_engine.receiving import validate_draft
from telegram_ai_bot import bot
from telebot import types

ADMIN_CHAT_ID = "5637538985"
SUPPLIER_ID = 26
SUPPLIER_NAME = "สหปลื้ม"

conn = get_db_connection()
with conn.cursor() as cur:
    cur.execute("SELECT id, barcode, name, costPrice, retailPrice, stockQuantity, unitId FROM product WHERE isActive = 1")
    all_products = {r['id']: r for r in cur.fetchall()}
    cur.execute("SELECT id, name FROM unit")
    all_units = {r['id']: r['name'] for r in cur.fetchall()}

def build_item(pid, inv_name, qty, unit, cost_price, amount, list_price, discounts):
    p = all_products[pid]
    old_cost = float(p['costPrice'] or 0.0)
    diff = round(cost_price - old_cost, 4)
    unit_name = all_units.get(p['unitId']) or unit
    return {
        'product_id': pid,
        'code': p.get('barcode') or '',
        'barcode': p.get('barcode') or '',
        'name': inv_name,
        'pos_name': p['name'],
        'qty': float(qty),
        'invoice_qty': float(qty),
        'quantity_factor': 1,
        'unit': unit_name,
        'invoice_unit': unit,
        'cost_price': float(cost_price),
        'old_cost': old_cost,
        'cost_diff': diff,
        'retail_price': float(p['retailPrice'] or 0.0),
        'current_stock': float(p['stockQuantity'] or 0.0),
        'amount': float(amount),
        'list_price': float(list_price),
        'discounts': discounts,
        'is_free': False,
        'match_reason': 'confirmed_supplier_mapping',
        'candidates': []
    }

bills_config = [
    # Bill 1: DSAI items
    {
        'invoice_no': 'IV3-6909/0809',
        'document_no': '690026753',
        'order_ref': 'OE3-6909/0629',
        'invoice_date': '2026-09-22',
        'due_date': '2026-09-22',
        'payment_terms': 'สด / สหอารีอินดัสทรี',
        'credit_days': 0,
        'subtotal': 4657.15,
        'vat': 326.00,
        'grand_total': 4983.15,
        'image_paths': ['/tmp/sahapleum_bill1_clear.jpg'],
        'items_def': [
            (5517, '1/2" ข้องอฉากหนา *DSAI* (220ต/ก)', 440.0, 'ตัว', 2.1926, 964.74, 4.20, [40, 2, 5]),
            (2760, '1" ข้อต่อตรงหนา *DSAI* (120ต/ก)', 240.0, 'ตัว', 3.8111, 914.66, 7.30, [40, 2, 5]),
            (5518, '1" ข้องอฉากหนา *DSAI* (70ต/ก)', 140.0, 'ตัว', 5.3250, 745.50, 10.20, [40, 2, 5]),
            (5587, '1.1/2" ข้องอฉากหนา *DSAI* (60ต/ก)', 120.0, 'ตัว', 11.4852, 1378.22, 22.00, [40, 2, 5]),
            (2914, '3" ฝาครอบ *DSAI* (18ต/ก)', 18.0, 'ตัว', 36.3350, 654.03, 69.60, [40, 2, 5])
        ]
    },
    # Bill 2: 2" LUCKY บอลวาล์ว
    {
        'invoice_no': 'IV2-6909/1053',
        'document_no': 'IV2-6909/1053',
        'order_ref': '-',
        'invoice_date': '2026-09-22',
        'due_date': '2026-09-27',
        'payment_terms': 'เครดิต 5 วัน / สุริยภัณฑ์ สตีลไพพ์',
        'credit_days': 5,
        'subtotal': 1551.50,
        'vat': 108.61,
        'grand_total': 1660.11,
        'image_paths': ['/tmp/sahapleum_bill2.jpg'],
        'items_def': [
            (513, '2" LUCKY บอลวาล์วPVC สวม(24ต/ล)@170', 24.0, 'ตัว', 64.6458, 1551.50, 170.00, [1])
        ]
    },
    # Bill 3: แค้มป์รัดท่อPVC4 (กิ๊บ 4")
    {
        'invoice_no': 'IV2-6909/1089',
        'document_no': 'IV2-6909/1089',
        'order_ref': 'OE2-6909/0780',
        'invoice_date': '2026-09-22',
        'due_date': '2026-09-27',
        'payment_terms': 'เครดิต 5 วัน / สุริยภัณฑ์ สตีลไพพ์',
        'credit_days': 5,
        'subtotal': 2552.03,
        'vat': 178.64,
        'grand_total': 2730.67,
        'image_paths': ['/tmp/sahapleum_bill3.jpg'],
        'items_def': [
            (4635, '4" กิ๊ปรัดท่อพีวีซีสีฟ้า นท* (25ตัว/ก) @ 43.20', 75.0, 'ตัว', 34.0271, 2552.03, 43.20, [14, 2])
        ]
    }
]

created_drafts = []

for idx, b_cfg in enumerate(bills_config, 1):
    items = []
    price_changes = []
    for it_def in b_cfg['items_def']:
        it = build_item(*it_def)
        items.append(it)
        if abs(it['cost_diff']) > 0.0001:
            price_changes.append({
                'name': it['pos_name'],
                'old_cost': it['old_cost'],
                'new_cost': it['cost_price'],
                'diff': it['cost_diff']
            })

    # PDF generation
    inv_no_clean = re.sub(r'[^A-Za-z0-9]', '_', b_cfg['invoice_no'])
    pdf_filename = f"{inv_no_clean}_{int(time.time())}_{idx}.pdf"
    local_pdf = f"/tmp/{pdf_filename}"
    generate_invoice_pdf(
        supplier_name=SUPPLIER_NAME,
        inv_no=b_cfg['invoice_no'],
        inv_date=b_cfg['invoice_date'],
        order_ref=b_cfg['order_ref'],
        items=items,
        subtotal=b_cfg['subtotal'],
        vat=b_cfg['vat'],
        grand_total=b_cfg['grand_total'],
        output_path=local_pdf,
        image_path=b_cfg['image_paths'],
        notes=[f"โอนเงิน/เงื่อนไข: {b_cfg['payment_terms']}"]
    )
    
    # Upload PDF to LXC 101
    try:
        subprocess.run(
            ["scp", "-o", "StrictHostKeyChecking=no", local_pdf, f"root@192.168.1.202:/opt/pos_backend/public/invoices/{pdf_filename}"],
            check=True, timeout=10
        )
        pdf_url = f"https://api.namecheap.work/public/invoices/{pdf_filename}"
    except Exception as e:
        print(f"⚠️ Error uploading PDF: {e}")
        pdf_url = ""

    draft_id = "INV-" + uuid.uuid4().hex[:20]
    draft_data = {
        "draftId": draft_id,
        "supplierId": SUPPLIER_ID,
        "supplierName": SUPPLIER_NAME,
        "invoiceNo": b_cfg['invoice_no'],
        "documentNo": b_cfg['document_no'],
        "invoiceDate": b_cfg['invoice_date'],
        "dueDate": b_cfg['due_date'],
        "creditDays": b_cfg['credit_days'],
        "paymentTerms": b_cfg['payment_terms'],
        "orderRef": b_cfg['order_ref'],
        "subtotal": b_cfg['subtotal'],
        "vat": b_cfg['vat'],
        "grandTotal": b_cfg['grand_total'],
        "items": items,
        "foundCount": len(items),
        "totalCount": len(items),
        "priceChangeCount": len(price_changes),
        "priceChanges": price_changes,
        "pdfUrl": pdf_url,
        "imagePaths": b_cfg['image_paths'],
        "handwrittenNotes": [f"เงื่อนไขชำระ: {b_cfg['payment_terms']}"],
        "status": "PENDING",
        "reviewIssues": [],
        "ownerChatId": ADMIN_CHAT_ID,
        "parserVersion": "vision-v1",
        "created_at": time.strftime('%Y-%m-%d %H:%M:%S')
    }

    validate_draft(draft_data)
    save_invoice_draft(draft_id, draft_data)
    created_drafts.append(draft_data)
    print(f"✅ Created Draft {idx}: {draft_id} for Invoice {b_cfg['invoice_no']}")

# Now send Telegram review cards to พี่ติ
for idx, res in enumerate(created_drafts, 1):
    markup = types.InlineKeyboardMarkup()
    btn_approve = types.InlineKeyboardButton("📋 อนุมัติสร้างสินค้าและใบรับเข้ารอตรวจรับ", callback_data=f"approve_inv:{res['draftId']}")
    btn_cancel = types.InlineKeyboardButton("❌ ปฏิเสธ / ยกเลิก", callback_data=f"cancel_inv:{res['draftId']}")
    markup.row(btn_approve)
    markup.row(btn_cancel)

    cost_status = "ตรงตามระบบเดิม 100% (ไม่มีรายการปรับขึ้น)" if res['priceChangeCount'] == 0 else f"⚠️ มี {res['priceChangeCount']} รายการที่ราคาทุนปรับเปลี่ยน"
    price_diff_text = ""
    if res.get('priceChanges'):
        price_diff_text = "\n⚠️ <b>แจ้งเตือนราคาทุนปรับเปลี่ยน:</b>\n"
        for pc in res['priceChanges']:
            diff_sign = f"+฿{pc['diff']:.2f}" if pc['diff'] > 0 else f"-฿{abs(pc['diff']):.2f}"
            price_diff_text += f"  • <b>{pc['name']}</b>: <s>฿{pc['old_cost']:.2f}</s> ➔ <b>฿{pc['new_cost']:.2f}</b> ({diff_sign})\n"

    items_list_text = "📦 <b>รายการสินค้าในบิล:</b>\n"
    for item_idx, it in enumerate(res['items'], 1):
        item_name = it.get('pos_name') or it.get('name')
        item_qty = it.get('qty', 0)
        item_cost = it.get('cost_price', 0)
        item_amount = it.get('amount', 0)
        qty_str = f"{int(item_qty)}" if item_qty == int(item_qty) else f"{item_qty:.2f}"
        pid_str = f"[{it['product_id']}] " if it.get('product_id') else ""
        items_list_text += f"  {item_idx}. {pid_str}<b>{item_name}</b>\n     └ จำนวน {qty_str} {it.get('unit')} @ ฿{item_cost:,.2f} = <b>฿{item_amount:,.2f}</b>\n"

    credit_info = ""
    cdays = res.get('creditDays')
    if cdays:
        due_str = f" (ครบกำหนด {res.get('dueDate')})" if res.get('dueDate') else ""
        credit_info = f"• ⏳ <b>เครดิต:</b> {cdays} วัน{due_str}\n"

    card_text = (
        f"📦 <b>น้องเจนนี่ตรวจพบใบส่งของ {res['supplierName']} ค่ะ! (ใบที่ {idx}/3)</b> 🧾✨\n"
        f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
        f"• 📄 <b>เลขที่บิล:</b> <code>{res['invoiceNo']}</code>\n"
        f"• 📅 <b>วันที่:</b> {res['invoiceDate']} (Ref: {res['orderRef']})\n"
        f"{credit_info}"
        f"• 💰 <b>ยอดรวมสุทธิ:</b> <b>฿{res['grandTotal']:,.2f}</b> (ก่อน VAT ฿{res['subtotal']:,.2f} + VAT 7% ฿{res['vat']:,.2f})\n"
        f"• 📦 <b>จำนวน:</b> <b>{res['totalCount']} รายการ</b> (พบในสต็อก POS ครบ <b>{res['foundCount']}/{res['totalCount']}</b>)\n"
        f"• 💵 <b>ราคาทุน:</b> {cost_status}{price_diff_text}\n"
        f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
        f"{items_list_text}"
        f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
        f"📑 <b>เอกสารสรุปตรวจรับ & บิลต้นฉบับ (PDF):</b>\n"
        f"🔗 <a href='{res['pdfUrl']}'>คลิกเปิดดูไฟล์ PDF ที่นี่</a>\n\n"
        f"พี่ติตรวจสอบความถูกต้องแล้วกด <b>'อนุมัติสร้างใบสั่งซื้อ (PO)'</b> เพื่อส่งเข้ารอตรวจรับที่หน้าร้านได้เลยนะคะ 👇💖\n"
        f"<i>(🛡️ ระบบจะไม่แตะต้องสต็อกหรือราคาขาย จนกว่าพนักงานจะตรวจรับของจริงใน POS ค่ะ)</i>"
    )

    # Send original photo first
    for img_p in res['imagePaths']:
        if os.path.exists(img_p):
            with open(img_p, 'rb') as pf:
                bot.send_photo(ADMIN_CHAT_ID, pf, caption=f"📸 <b>ภาพถ่ายบิล {res['invoiceNo']} ({res['supplierName']})</b>", parse_mode="HTML")
            time.sleep(0.5)

    # Send review card
    bot.send_message(ADMIN_CHAT_ID, card_text, parse_mode="HTML", reply_markup=markup)
    print(f"🚀 Sent Telegram Review Card for Draft {idx} ({res['invoiceNo']}) to {ADMIN_CHAT_ID}!")
    time.sleep(1)

print("\n🎉 ALL 3 INVOICE PO DRAFTS GENERATED & SENT SUCCESSFULLY!")
