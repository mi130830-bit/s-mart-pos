import sys
import json
import time

sys.path.append('/opt/smartpos_ai')
from invoice_engine.engine import get_invoice_drafts, save_invoice_draft
from telegram_ai_bot import bot
from telebot import types

ADMIN_CHAT_ID = "5637538985"
DRAFT_ID = "INV-0d199c5871964ee38753"

drafts = get_invoice_drafts()
draft = drafts.get(DRAFT_ID)
if not draft:
    print(f"Draft {DRAFT_ID} not found!")
    sys.exit(1)

draft["ownerChatId"] = ADMIN_CHAT_ID
save_invoice_draft(DRAFT_ID, draft)

markup = types.InlineKeyboardMarkup()
btn_approve = types.InlineKeyboardButton("ðŸ“‹ à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²à¹à¸¥à¸°à¹ƒà¸šà¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸£à¸­à¸•à¸£à¸§à¸ˆà¸£à¸±à¸š", callback_data=f"approve_inv:{DRAFT_ID}")
btn_cancel = types.InlineKeyboardButton("âŒ à¸›à¸à¸´à¹€à¸ªà¸˜ / à¸¢à¸à¹€à¸¥à¸´à¸", callback_data=f"cancel_inv:{DRAFT_ID}")
markup.row(btn_approve)
markup.row(btn_cancel)

cost_status = "à¸•à¸£à¸‡à¸•à¸²à¸¡à¸£à¸°à¸šà¸šà¹€à¸”à¸´à¸¡ 100% (à¹„à¸¡à¹ˆà¸¡à¸µà¸£à¸²à¸¢à¸à¸²à¸£à¸›à¸£à¸±à¸šà¸‚à¸¶à¹‰à¸™)" if draft.get('priceChangeCount', 0) == 0 else f"âš ï¸ à¸¡à¸µ {draft.get('priceChangeCount')} à¸£à¸²à¸¢à¸à¸²à¸£à¸—à¸µà¹ˆà¸£à¸²à¸„à¸²à¸—à¸¸à¸™à¸›à¸£à¸±à¸šà¹€à¸›à¸¥à¸µà¹ˆà¸¢à¸™"
price_diff_text = ""
if draft.get('priceChanges'):
    price_diff_text = "\nâš ï¸ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸£à¸²à¸„à¸²à¸—à¸¸à¸™à¸›à¸£à¸±à¸šà¹€à¸›à¸¥à¸µà¹ˆà¸¢à¸™:</b>\n"
    for pc in draft['priceChanges']:
        diff_sign = f"+à¸¿{pc['diff']:.2f}" if pc['diff'] > 0 else f"-à¸¿{abs(pc['diff']):.2f}"
        price_diff_text += f"  â€¢ <b>{pc['name']}</b>: <s>à¸¿{pc['old_cost']:.2f}</s> âž” <b>à¸¿{pc['new_cost']:.2f}</b> ({diff_sign})\n"

items_list_text = "ðŸ“¦ <b>à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸²à¹ƒà¸™à¸šà¸´à¸¥:</b>\n"
for item_idx, it in enumerate(draft['items'], 1):
    item_name = it.get('pos_name') or it.get('name')
    item_qty = it.get('qty', 0)
    item_cost = it.get('cost_price', 0)
    item_amount = it.get('amount', 0)
    qty_str = f"{int(item_qty)}" if item_qty == int(item_qty) else f"{item_qty:.2f}"
    pid_str = f"[{it['product_id']}] " if it.get('product_id') else ""
    items_list_text += f"  {item_idx}. {pid_str}<b>{item_name}</b>\n     â”” à¸ˆà¸³à¸™à¸§à¸™ {qty_str} {it.get('unit')} @ à¸¿{item_cost:,.2f} = <b>à¸¿{item_amount:,.2f}</b>\n"

card_text = (
    f"ðŸ“¦ <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸•à¸£à¸§à¸ˆà¸žà¸šà¹ƒà¸šà¸ªà¹ˆà¸‡à¸‚à¸­à¸‡ {draft['supplierName']} à¸„à¹ˆà¸°!</b> ðŸ§¾âœ¨\n"
    f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
    f"â€¢ ðŸ“„ <b>à¹€à¸¥à¸‚à¸—à¸µà¹ˆà¸šà¸´à¸¥:</b> <code>{draft['invoiceNo']}</code> (à¸šà¸´à¸¥à¹€à¸‡à¸´à¸™à¸ªà¸”)\n"
    f"â€¢ ðŸ“… <b>à¸§à¸±à¸™à¸—à¸µà¹ˆ:</b> {draft['invoiceDate']}\n"
    f"â€¢ ðŸ’° <b>à¸¢à¸­à¸”à¸£à¸§à¸¡à¸ªà¸¸à¸—à¸˜à¸´:</b> <b>à¸¿{draft['grandTotal']:,.2f}</b> (à¹€à¸‡à¸´à¸™à¸ªà¸” à¹„à¸¡à¹ˆà¸¡à¸µ VAT)\n"
    f"â€¢ ðŸ“¦ <b>à¸ˆà¸³à¸™à¸§à¸™:</b> <b>{draft['totalCount']} à¸£à¸²à¸¢à¸à¸²à¸£</b> (à¸žà¸šà¹ƒà¸™à¸ªà¸•à¹‡à¸­à¸ POS à¸„à¸£à¸š <b>{draft['foundCount']}/{draft['totalCount']}</b> 100%)\n"
    f"â€¢ ðŸ’µ <b>à¸£à¸²à¸„à¸²à¸—à¸¸à¸™:</b> {cost_status}{price_diff_text}\n"
    f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
    f"{items_list_text}"
    f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
    f"ðŸ“‘ <b>à¹€à¸­à¸à¸ªà¸²à¸£à¸ªà¸£à¸¸à¸›à¸•à¸£à¸§à¸ˆà¸£à¸±à¸š & à¸šà¸´à¸¥à¸•à¹‰à¸™à¸‰à¸šà¸±à¸š (PDF):</b>\n"
    f"ðŸ”— <a href='{draft['pdfUrl']}'>à¸„à¸¥à¸´à¸à¹€à¸›à¸´à¸”à¸”à¸¹à¹„à¸Ÿà¸¥à¹Œ PDF à¸—à¸µà¹ˆà¸™à¸µà¹ˆ</a>\n\n"
    f"à¸žà¸µà¹ˆà¸•à¸´à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸„à¸§à¸²à¸¡à¸–à¸¹à¸à¸•à¹‰à¸­à¸‡à¹à¸¥à¹‰à¸§à¸à¸” <b>'à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­ (PO)'</b> à¹€à¸žà¸·à¹ˆà¸­à¸ªà¹ˆà¸‡à¹€à¸‚à¹‰à¸²à¸£à¸­à¸•à¸£à¸§à¸ˆà¸£à¸±à¸šà¸—à¸µà¹ˆà¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸° ðŸ‘‡ðŸ’–\n"
    f"<i>(ðŸ›¡ï¸ à¸£à¸°à¸šà¸šà¸ˆà¸°à¹„à¸¡à¹ˆà¹à¸•à¸°à¸•à¹‰à¸­à¸‡à¸ªà¸•à¹‡à¸­à¸à¸«à¸£à¸·à¸­à¸£à¸²à¸„à¸²à¸‚à¸²à¸¢ à¸ˆà¸™à¸à¸§à¹ˆà¸²à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸ˆà¸°à¸•à¸£à¸§à¸ˆà¸£à¸±à¸šà¸‚à¸­à¸‡à¸ˆà¸£à¸´à¸‡à¹ƒà¸™ POS à¸„à¹ˆà¸°)</i>"
)

# Send photo first
with open('/tmp/chanayon_bill.jpg', 'rb') as pf:
    bot.send_photo(ADMIN_CHAT_ID, pf, caption=f"ðŸ“¸ <b>à¸ à¸²à¸žà¸–à¹ˆà¸²à¸¢à¸šà¸´à¸¥ {draft['invoiceNo']} ({draft['supplierName']})</b>", parse_mode="HTML")

time.sleep(0.5)
bot.send_message(ADMIN_CHAT_ID, card_text, parse_mode="HTML", reply_markup=markup)
print(f"ðŸš€ Sent Chanayon Review Card to {ADMIN_CHAT_ID} successfully!")

