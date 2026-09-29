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
btn_approve = types.InlineKeyboardButton("📋 อนุมัติสร้างสินค้าและใบรับเข้ารอตรวจรับ", callback_data=f"approve_inv:{DRAFT_ID}")
btn_cancel = types.InlineKeyboardButton("❌ ปฏิเสธ / ยกเลิก", callback_data=f"cancel_inv:{DRAFT_ID}")
markup.row(btn_approve)
markup.row(btn_cancel)

cost_status = "ตรงตามระบบเดิม 100% (ไม่มีรายการปรับขึ้น)" if draft.get('priceChangeCount', 0) == 0 else f"⚠️ มี {draft.get('priceChangeCount')} รายการที่ราคาทุนปรับเปลี่ยน"
price_diff_text = ""
if draft.get('priceChanges'):
    price_diff_text = "\n⚠️ <b>แจ้งเตือนราคาทุนปรับเปลี่ยน:</b>\n"
    for pc in draft['priceChanges']:
        diff_sign = f"+฿{pc['diff']:.2f}" if pc['diff'] > 0 else f"-฿{abs(pc['diff']):.2f}"
        price_diff_text += f"  • <b>{pc['name']}</b>: <s>฿{pc['old_cost']:.2f}</s> ➔ <b>฿{pc['new_cost']:.2f}</b> ({diff_sign})\n"

items_list_text = "📦 <b>รายการสินค้าในบิล:</b>\n"
for item_idx, it in enumerate(draft['items'], 1):
    item_name = it.get('pos_name') or it.get('name')
    item_qty = it.get('qty', 0)
    item_cost = it.get('cost_price', 0)
    item_amount = it.get('amount', 0)
    qty_str = f"{int(item_qty)}" if item_qty == int(item_qty) else f"{item_qty:.2f}"
    pid_str = f"[{it['product_id']}] " if it.get('product_id') else ""
    items_list_text += f"  {item_idx}. {pid_str}<b>{item_name}</b>\n     └ จำนวน {qty_str} {it.get('unit')} @ ฿{item_cost:,.2f} = <b>฿{item_amount:,.2f}</b>\n"

card_text = (
    f"📦 <b>น้องเจนนี่ตรวจพบใบส่งของ {draft['supplierName']} ค่ะ!</b> 🧾✨\n"
    f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
    f"• 📄 <b>เลขที่บิล:</b> <code>{draft['invoiceNo']}</code> (บิลเงินสด)\n"
    f"• 📅 <b>วันที่:</b> {draft['invoiceDate']}\n"
    f"• 💰 <b>ยอดรวมสุทธิ:</b> <b>฿{draft['grandTotal']:,.2f}</b> (เงินสด ไม่มี VAT)\n"
    f"• 📦 <b>จำนวน:</b> <b>{draft['totalCount']} รายการ</b> (พบในสต็อก POS ครบ <b>{draft['foundCount']}/{draft['totalCount']}</b> 100%)\n"
    f"• 💵 <b>ราคาทุน:</b> {cost_status}{price_diff_text}\n"
    f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
    f"{items_list_text}"
    f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
    f"📑 <b>เอกสารสรุปตรวจรับ & บิลต้นฉบับ (PDF):</b>\n"
    f"🔗 <a href='{draft['pdfUrl']}'>คลิกเปิดดูไฟล์ PDF ที่นี่</a>\n\n"
    f"พี่ติตรวจสอบความถูกต้องแล้วกด <b>'อนุมัติสร้างใบสั่งซื้อ (PO)'</b> เพื่อส่งเข้ารอตรวจรับที่หน้าร้านได้เลยนะคะ 👇💖\n"
    f"<i>(🛡️ ระบบจะไม่แตะต้องสต็อกหรือราคาขาย จนกว่าพนักงานจะตรวจรับของจริงใน POS ค่ะ)</i>"
)

# Send photo first
with open('/tmp/chanayon_bill.jpg', 'rb') as pf:
    bot.send_photo(ADMIN_CHAT_ID, pf, caption=f"📸 <b>ภาพถ่ายบิล {draft['invoiceNo']} ({draft['supplierName']})</b>", parse_mode="HTML")

time.sleep(0.5)
bot.send_message(ADMIN_CHAT_ID, card_text, parse_mode="HTML", reply_markup=markup)
print(f"🚀 Sent Chanayon Review Card to {ADMIN_CHAT_ID} successfully!")
