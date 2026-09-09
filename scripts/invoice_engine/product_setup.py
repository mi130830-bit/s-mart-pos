"""Telegram review flow for resolving invoice lines without guessing a SKU."""
from decimal import Decimal
import threading
from .receiving import number, money


def install(bot, types):
    from . import engine
    pending = {}
    pending_lock = threading.RLock()

    def own(draft, chat_id, user_id):
        return (draft.get('ownerChatId') == chat_id and
                draft.get('ownerUserId') in (None, user_id) and
                draft.get('status') == 'PENDING' and not draft.get('poId'))

    def setup(call):
        try:
            _, draft_id, index_text = call.data.split(':')
            index = int(index_text)
            with engine.DRAFT_LOCK:
                draft = engine.get_invoice_drafts().get(draft_id, {})
                if not own(draft, call.message.chat.id, call.from_user.id):
                    raise ValueError('บิลนี้ไม่พร้อมแก้ไข หรือไม่ได้อยู่ในห้องนี้')
                item = draft['items'][index]
            bot.answer_callback_query(call.id)
            conn = engine.get_db_connection()
            try:
                with conn.cursor() as cur:
                    cur.execute('SELECT name FROM unit ORDER BY name')
                    units = ', '.join(r['name'] for r in cur.fetchall())
                    cur.execute('SELECT name FROM product_type ORDER BY name')
                    groups = ', '.join(r['name'] for r in cur.fetchall())
            finally:
                conn.close()
            prompt = bot.send_message(call.message.chat.id,
                f"รายการ {index+1}: {item.get('name', '')}\n"
                "ตอบกลับข้อความนี้เพื่อเลือกสินค้า:\n"
                "สินค้าเดิม: เดิม | บาร์โค้ด | ตัวคูณจำนวน\n"
                "สินค้าใหม่: ใหม่ | ชื่อสินค้า | หน่วย | หมวด | ราคาขายต่อหน่วย | ตัวคูณจำนวน\n"
                "ตัวอย่าง: ใหม่ | ลูกบิด Kingdom 587SS-ET | ชุด | อุปกรณ์ช่าง | 120 | 1\n"
                "ตัวคูณ 12 หมายถึงบิล 1 โหล รับเป็น 12 คู่/ขวด; ถ้าหน่วยเดิมใช้ 1\n"
                f"หน่วยที่มี: {units}\nหมวดที่มี: {groups}\n"
                "ขั้นตอนนี้เตรียมรายการก่อน กดอนุมัติใบรับเข้าจึงบันทึกจริง",
                reply_markup=types.ForceReply(selective=True))
            with pending_lock:
                pending[(call.message.chat.id, prompt.message_id)] = (call.from_user.id, draft_id, index)
        except (ValueError, IndexError, KeyError) as exc:
            bot.answer_callback_query(call.id, str(exc)[:180], show_alert=True)
        except Exception:
            bot.send_message(call.message.chat.id, 'เปิดการตั้งค่าสินค้าไม่ได้ กรุณาลองใหม่')

    def is_reply(message):
        reply = message.reply_to_message
        with pending_lock:
            return bool(reply and (message.chat.id, reply.message_id) in pending)

    def answer(message):
        key = (message.chat.id, message.reply_to_message.message_id)
        with pending_lock:
            user_id, draft_id, index = pending[key]
        if user_id != message.from_user.id:
            bot.send_message(message.chat.id, 'ให้ผู้เปิดรายการเป็นผู้ตอบกลับค่ะ')
            return
        try:
            fields = [s.strip() for s in message.text.split('|')]
            if (fields[0] == 'ใหม่' and len(fields) != 6) or (fields[0] == 'เดิม' and len(fields) != 3) or fields[0] not in ('ใหม่', 'เดิม'):
                raise ValueError('รูปแบบไม่ครบ กรุณาตอบกลับตามตัวอย่าง')
            factor = number(fields[-1], 'ตัวคูณจำนวน', True)
            conn = engine.get_db_connection()
            try:
                with conn.cursor() as cur:
                    if fields[0] == 'ใหม่':
                        name, unit, group = fields[1:4]
                        retail = money(number(fields[4], 'ราคาขาย', True))
                        if retail <= 0 or len(name) > 191 or not name:
                            raise ValueError('ชื่อหรือราคาขายไม่ถูกต้อง')
                        cur.execute('SELECT id FROM product WHERE name=%s LIMIT 1', (name,))
                        if cur.fetchone():
                            raise ValueError('มีชื่อสินค้านี้แล้ว กรุณาเลือกสินค้าเดิม')
                        cur.execute('SELECT id FROM unit WHERE name=%s', (unit,))
                        unit_row = cur.fetchone()
                        cur.execute('SELECT id FROM product_type WHERE name=%s', (group,))
                        group_row = cur.fetchone()
                        if not unit_row or not group_row:
                            raise ValueError('หน่วยหรือหมวดไม่ตรงรายการที่มี')
                        spec = dict(name=name, unit_id=unit_row['id'], product_type=group_row['id'],
                                    retail_price=float(retail), confirmed=True)
                    else:
                        cur.execute('SELECT id,name,retailPrice FROM product WHERE barcode=%s AND isActive=1', (fields[1],))
                        product = cur.fetchone()
                        if not product:
                            raise ValueError('ไม่พบสินค้าที่เปิดใช้งานตามบาร์โค้ดนี้')
            finally:
                conn.close()
            with engine.DRAFT_LOCK:
                draft = engine.get_invoice_drafts().get(draft_id, {})
                if not own(draft, message.chat.id, user_id):
                    raise ValueError('บิลนี้ถูกปิดหรืออนุมัติไปแล้ว')
                item = draft['items'][index]
                original_qty = item.get('invoice_qty', item['qty'])
                qty = number(original_qty, 'จำนวน', True) * factor
                amount = number(item['amount'], 'ยอดเงิน')
                cost = (amount / qty).quantize(Decimal('0.0001'))
                if qty != qty.quantize(Decimal('0.0001')) or money(qty * cost) != money(amount):
                    raise ValueError('หน่วยแปลงแล้วเก็บยอดบิลไม่ได้ กรุณาตรวจจำนวน')
                item.update(invoice_qty=original_qty, quantity_factor=float(factor), qty=float(qty), cost_price=float(cost))
                if fields[0] == 'ใหม่':
                    item.update(product_id=None, pos_name=name, new_product=spec, retail_price=float(retail))
                else:
                    item.pop('new_product', None)
                    item.update(product_id=product['id'], pos_name=product['name'], retail_price=float(product['retailPrice']))
                engine.save_invoice_draft(draft_id, draft)
            with pending_lock:
                pending.pop(key, None)
            markup = types.InlineKeyboardMarkup()
            markup.row(types.InlineKeyboardButton('อนุมัติสร้างสินค้าและใบรับเข้ารอตรวจรับ', callback_data=f'approve_inv:{draft_id}'))
            add_buttons(markup, types, draft)
            lines = []
            for n, row in enumerate(draft['items'], 1):
                state = 'สินค้าใหม่ (บาร์โค้ดว่าง)' if row.get('new_product') else ('สินค้าเดิม' if row.get('product_id') else 'ยังไม่เลือกสินค้า')
                lines.append(f"{n}. {row.get('pos_name') or row.get('name')} — {state}\nจำนวน {row['qty']:g} × ทุน {row['cost_price']:.4f} = {row['amount']:,.2f}")
            # Plain text avoids treating supplier/OCR text as Telegram markup.
            summary = '\n'.join(lines)
            for start in range(0, len(summary), 3500):
                bot.send_message(message.chat.id, summary[start:start+3500])
            bot.send_message(message.chat.id,
                f"รวม {draft['grandTotal']:,.2f} บาท\nเตรียมรายการแล้ว ตรวจทุกรายการก่อนอนุมัติ\nสินค้าใหม่เริ่มสต็อก 0; รับเข้าจริงจาก POS",
                reply_markup=markup)
        except Exception as exc:
            bot.send_message(message.chat.id, f'ยังไม่ได้บันทึก: {exc}\nตอบกลับข้อความคำถามเดิมเพื่อลองอีกครั้ง')

    bot.register_callback_query_handler(setup, func=lambda call: call.data.startswith('invproduct:'))
    bot.register_message_handler(answer, func=is_reply, content_types=['text'])


def add_buttons(markup, types, draft):
    for index, item in enumerate(draft.get('items', [])):
        markup.row(types.InlineKeyboardButton(
            f"สินค้าแถว {index+1}: เลือกเดิม / สร้างใหม่",
            callback_data=f"invproduct:{draft['draftId']}:{index}"))
