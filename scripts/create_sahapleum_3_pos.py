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
SUPPLIER_NAME = "à¸ªà¸«à¸›à¸¥à¸·à¹‰à¸¡"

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
        'payment_terms': 'à¸ªà¸” / à¸ªà¸«à¸­à¸²à¸£à¸µà¸­à¸´à¸™à¸”à¸±à¸ªà¸—à¸£à¸µ',
        'credit_days': 0,
        'subtotal': 4657.15,
        'vat': 326.00,
        'grand_total': 4983.15,
        'image_paths': ['/tmp/sahapleum_bill1_clear.jpg'],
        'items_def': [
            (5517, '1/2" à¸‚à¹‰à¸­à¸‡à¸­à¸‰à¸²à¸à¸«à¸™à¸² *DSAI* (220à¸•/à¸)', 440.0, 'à¸•à¸±à¸§', 2.1926, 964.74, 4.20, [40, 2, 5]),
            (2760, '1" à¸‚à¹‰à¸­à¸•à¹ˆà¸­à¸•à¸£à¸‡à¸«à¸™à¸² *DSAI* (120à¸•/à¸)', 240.0, 'à¸•à¸±à¸§', 3.8111, 914.66, 7.30, [40, 2, 5]),
            (5518, '1" à¸‚à¹‰à¸­à¸‡à¸­à¸‰à¸²à¸à¸«à¸™à¸² *DSAI* (70à¸•/à¸)', 140.0, 'à¸•à¸±à¸§', 5.3250, 745.50, 10.20, [40, 2, 5]),
            (5587, '1.1/2" à¸‚à¹‰à¸­à¸‡à¸­à¸‰à¸²à¸à¸«à¸™à¸² *DSAI* (60à¸•/à¸)', 120.0, 'à¸•à¸±à¸§', 11.4852, 1378.22, 22.00, [40, 2, 5]),
            (2914, '3" à¸à¸²à¸„à¸£à¸­à¸š *DSAI* (18à¸•/à¸)', 18.0, 'à¸•à¸±à¸§', 36.3350, 654.03, 69.60, [40, 2, 5])
        ]
    },
    # Bill 2: 2" LUCKY à¸šà¸­à¸¥à¸§à¸²à¸¥à¹Œà¸§
    {
        'invoice_no': 'IV2-6909/1053',
        'document_no': 'IV2-6909/1053',
        'order_ref': '-',
        'invoice_date': '2026-09-22',
        'due_date': '2026-09-27',
        'payment_terms': 'à¹€à¸„à¸£à¸”à¸´à¸• 5 à¸§à¸±à¸™ / à¸ªà¸¸à¸£à¸´à¸¢à¸ à¸±à¸“à¸‘à¹Œ à¸ªà¸•à¸µà¸¥à¹„à¸žà¸žà¹Œ',
        'credit_days': 5,
        'subtotal': 1551.50,
        'vat': 108.61,
        'grand_total': 1660.11,
        'image_paths': ['/tmp/sahapleum_bill2.jpg'],
        'items_def': [
            (513, '2" LUCKY à¸šà¸­à¸¥à¸§à¸²à¸¥à¹Œà¸§PVC à¸ªà¸§à¸¡(24à¸•/à¸¥)@170', 24.0, 'à¸•à¸±à¸§', 64.6458, 1551.50, 170.00, [1])
        ]
    },
    # Bill 3: à¹à¸„à¹‰à¸¡à¸›à¹Œà¸£à¸±à¸”à¸—à¹ˆà¸­PVC4 (à¸à¸´à¹Šà¸š 4")
    {
        'invoice_no': 'IV2-6909/1089',
        'document_no': 'IV2-6909/1089',
        'order_ref': 'OE2-6909/0780',
        'invoice_date': '2026-09-22',
        'due_date': '2026-09-27',
        'payment_terms': 'à¹€à¸„à¸£à¸”à¸´à¸• 5 à¸§à¸±à¸™ / à¸ªà¸¸à¸£à¸´à¸¢à¸ à¸±à¸“à¸‘à¹Œ à¸ªà¸•à¸µà¸¥à¹„à¸žà¸žà¹Œ',
        'credit_days': 5,
        'subtotal': 2552.03,
        'vat': 178.64,
        'grand_total': 2730.67,
        'image_paths': ['/tmp/sahapleum_bill3.jpg'],
        'items_def': [
            (4635, '4" à¸à¸´à¹Šà¸›à¸£à¸±à¸”à¸—à¹ˆà¸­à¸žà¸µà¸§à¸µà¸‹à¸µà¸ªà¸µà¸Ÿà¹‰à¸² à¸™à¸—* (25à¸•à¸±à¸§/à¸) @ 43.20', 75.0, 'à¸•à¸±à¸§', 34.0271, 2552.03, 43.20, [14, 2])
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
        notes=[f"à¹‚à¸­à¸™à¹€à¸‡à¸´à¸™/à¹€à¸‡à¸·à¹ˆà¸­à¸™à¹„à¸‚: {b_cfg['payment_terms']}"]
    )
    
    # Upload PDF to LXC 101
    try:
        subprocess.run(
            ["scp", "-o", "StrictHostKeyChecking=no", local_pdf, f"root@192.168.1.202:/opt/pos_backend/public/invoices/{pdf_filename}"],
            check=True, timeout=10
        )
        pdf_url = f"https://api.namecheap.work/public/invoices/{pdf_filename}"
    except Exception as e:
        print(f"âš ï¸ Error uploading PDF: {e}")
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
        "handwrittenNotes": [f"à¹€à¸‡à¸·à¹ˆà¸­à¸™à¹„à¸‚à¸Šà¸³à¸£à¸°: {b_cfg['payment_terms']}"],
        "status": "PENDING",
        "reviewIssues": [],
        "ownerChatId": ADMIN_CHAT_ID,
        "parserVersion": "vision-v1",
        "created_at": time.strftime('%Y-%m-%d %H:%M:%S')
    }

    validate_draft(draft_data)
    save_invoice_draft(draft_id, draft_data)
    created_drafts.append(draft_data)
    print(f"âœ… Created Draft {idx}: {draft_id} for Invoice {b_cfg['invoice_no']}")

# Now send Telegram review cards to à¸žà¸µà¹ˆà¸•à¸´
for idx, res in enumerate(created_drafts, 1):
    markup = types.InlineKeyboardMarkup()
    btn_approve = types.InlineKeyboardButton("ðŸ“‹ à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²à¹à¸¥à¸°à¹ƒà¸šà¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸£à¸­à¸•à¸£à¸§à¸ˆà¸£à¸±à¸š", callback_data=f"approve_inv:{res['draftId']}")
    btn_cancel = types.InlineKeyboardButton("âŒ à¸›à¸à¸´à¹€à¸ªà¸˜ / à¸¢à¸à¹€à¸¥à¸´à¸", callback_data=f"cancel_inv:{res['draftId']}")
    markup.row(btn_approve)
    markup.row(btn_cancel)

    cost_status = "à¸•à¸£à¸‡à¸•à¸²à¸¡à¸£à¸°à¸šà¸šà¹€à¸”à¸´à¸¡ 100% (à¹„à¸¡à¹ˆà¸¡à¸µà¸£à¸²à¸¢à¸à¸²à¸£à¸›à¸£à¸±à¸šà¸‚à¸¶à¹‰à¸™)" if res['priceChangeCount'] == 0 else f"âš ï¸ à¸¡à¸µ {res['priceChangeCount']} à¸£à¸²à¸¢à¸à¸²à¸£à¸—à¸µà¹ˆà¸£à¸²à¸„à¸²à¸—à¸¸à¸™à¸›à¸£à¸±à¸šà¹€à¸›à¸¥à¸µà¹ˆà¸¢à¸™"
    price_diff_text = ""
    if res.get('priceChanges'):
        price_diff_text = "\nâš ï¸ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸£à¸²à¸„à¸²à¸—à¸¸à¸™à¸›à¸£à¸±à¸šà¹€à¸›à¸¥à¸µà¹ˆà¸¢à¸™:</b>\n"
        for pc in res['priceChanges']:
            diff_sign = f"+à¸¿{pc['diff']:.2f}" if pc['diff'] > 0 else f"-à¸¿{abs(pc['diff']):.2f}"
            price_diff_text += f"  â€¢ <b>{pc['name']}</b>: <s>à¸¿{pc['old_cost']:.2f}</s> âž” <b>à¸¿{pc['new_cost']:.2f}</b> ({diff_sign})\n"

    items_list_text = "ðŸ“¦ <b>à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸²à¹ƒà¸™à¸šà¸´à¸¥:</b>\n"
    for item_idx, it in enumerate(res['items'], 1):
        item_name = it.get('pos_name') or it.get('name')
        item_qty = it.get('qty', 0)
        item_cost = it.get('cost_price', 0)
        item_amount = it.get('amount', 0)
        qty_str = f"{int(item_qty)}" if item_qty == int(item_qty) else f"{item_qty:.2f}"
        pid_str = f"[{it['product_id']}] " if it.get('product_id') else ""
        items_list_text += f"  {item_idx}. {pid_str}<b>{item_name}</b>\n     â”” à¸ˆà¸³à¸™à¸§à¸™ {qty_str} {it.get('unit')} @ à¸¿{item_cost:,.2f} = <b>à¸¿{item_amount:,.2f}</b>\n"

    credit_info = ""
    cdays = res.get('creditDays')
    if cdays:
        due_str = f" (à¸„à¸£à¸šà¸à¸³à¸«à¸™à¸” {res.get('dueDate')})" if res.get('dueDate') else ""
        credit_info = f"â€¢ â³ <b>à¹€à¸„à¸£à¸”à¸´à¸•:</b> {cdays} à¸§à¸±à¸™{due_str}\n"

    card_text = (
        f"ðŸ“¦ <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸•à¸£à¸§à¸ˆà¸žà¸šà¹ƒà¸šà¸ªà¹ˆà¸‡à¸‚à¸­à¸‡ {res['supplierName']} à¸„à¹ˆà¸°! (à¹ƒà¸šà¸—à¸µà¹ˆ {idx}/3)</b> ðŸ§¾âœ¨\n"
        f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
        f"â€¢ ðŸ“„ <b>à¹€à¸¥à¸‚à¸—à¸µà¹ˆà¸šà¸´à¸¥:</b> <code>{res['invoiceNo']}</code>\n"
        f"â€¢ ðŸ“… <b>à¸§à¸±à¸™à¸—à¸µà¹ˆ:</b> {res['invoiceDate']} (Ref: {res['orderRef']})\n"
        f"{credit_info}"
        f"â€¢ ðŸ’° <b>à¸¢à¸­à¸”à¸£à¸§à¸¡à¸ªà¸¸à¸—à¸˜à¸´:</b> <b>à¸¿{res['grandTotal']:,.2f}</b> (à¸à¹ˆà¸­à¸™ VAT à¸¿{res['subtotal']:,.2f} + VAT 7% à¸¿{res['vat']:,.2f})\n"
        f"â€¢ ðŸ“¦ <b>à¸ˆà¸³à¸™à¸§à¸™:</b> <b>{res['totalCount']} à¸£à¸²à¸¢à¸à¸²à¸£</b> (à¸žà¸šà¹ƒà¸™à¸ªà¸•à¹‡à¸­à¸ POS à¸„à¸£à¸š <b>{res['foundCount']}/{res['totalCount']}</b>)\n"
        f"â€¢ ðŸ’µ <b>à¸£à¸²à¸„à¸²à¸—à¸¸à¸™:</b> {cost_status}{price_diff_text}\n"
        f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
        f"{items_list_text}"
        f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
        f"ðŸ“‘ <b>à¹€à¸­à¸à¸ªà¸²à¸£à¸ªà¸£à¸¸à¸›à¸•à¸£à¸§à¸ˆà¸£à¸±à¸š & à¸šà¸´à¸¥à¸•à¹‰à¸™à¸‰à¸šà¸±à¸š (PDF):</b>\n"
        f"ðŸ”— <a href='{res['pdfUrl']}'>à¸„à¸¥à¸´à¸à¹€à¸›à¸´à¸”à¸”à¸¹à¹„à¸Ÿà¸¥à¹Œ PDF à¸—à¸µà¹ˆà¸™à¸µà¹ˆ</a>\n\n"
        f"à¸žà¸µà¹ˆà¸•à¸´à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸„à¸§à¸²à¸¡à¸–à¸¹à¸à¸•à¹‰à¸­à¸‡à¹à¸¥à¹‰à¸§à¸à¸” <b>'à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­ (PO)'</b> à¹€à¸žà¸·à¹ˆà¸­à¸ªà¹ˆà¸‡à¹€à¸‚à¹‰à¸²à¸£à¸­à¸•à¸£à¸§à¸ˆà¸£à¸±à¸šà¸—à¸µà¹ˆà¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸° ðŸ‘‡ðŸ’–\n"
        f"<i>(ðŸ›¡ï¸ à¸£à¸°à¸šà¸šà¸ˆà¸°à¹„à¸¡à¹ˆà¹à¸•à¸°à¸•à¹‰à¸­à¸‡à¸ªà¸•à¹‡à¸­à¸à¸«à¸£à¸·à¸­à¸£à¸²à¸„à¸²à¸‚à¸²à¸¢ à¸ˆà¸™à¸à¸§à¹ˆà¸²à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸ˆà¸°à¸•à¸£à¸§à¸ˆà¸£à¸±à¸šà¸‚à¸­à¸‡à¸ˆà¸£à¸´à¸‡à¹ƒà¸™ POS à¸„à¹ˆà¸°)</i>"
    )

    # Send original photo first
    for img_p in res['imagePaths']:
        if os.path.exists(img_p):
            with open(img_p, 'rb') as pf:
                bot.send_photo(ADMIN_CHAT_ID, pf, caption=f"ðŸ“¸ <b>à¸ à¸²à¸žà¸–à¹ˆà¸²à¸¢à¸šà¸´à¸¥ {res['invoiceNo']} ({res['supplierName']})</b>", parse_mode="HTML")
            time.sleep(0.5)

    # Send review card
    bot.send_message(ADMIN_CHAT_ID, card_text, parse_mode="HTML", reply_markup=markup)
    print(f"ðŸš€ Sent Telegram Review Card for Draft {idx} ({res['invoiceNo']}) to {ADMIN_CHAT_ID}!")
    time.sleep(1)

print("\nðŸŽ‰ ALL 3 INVOICE PO DRAFTS GENERATED & SENT SUCCESSFULLY!")

