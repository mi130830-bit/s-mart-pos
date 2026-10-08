"""Telegram review flow for resolving invoice lines without guessing a SKU."""
from decimal import Decimal
import threading
from .receiving import number, money


def install(bot, types):
    from . import engine
    import re
    import time

    pending = {}
    chat_pending = {}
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
            inv_unit = str(item.get('unit', '')).strip()
            is_dozen = 'โหล' in inv_unit
            suggested_factor = 12 if is_dozen else 1
            raw_qty = float(item.get('qty', 1)) * suggested_factor
            raw_amount = float(item.get('amount', 0))
            cost_unit = raw_amount / raw_qty if raw_qty > 0 else 0
            suggested_retail = round(cost_unit * 1.30)
            if suggested_retail < 10 and cost_unit > 0:
                suggested_retail = round(cost_unit * 1.30, 1)

            prompt_msg = (
                f"📦 รายการ {index+1}: {item.get('name', '')}\n"
                f"• จำนวนในบิล: {item.get('qty')} {inv_unit or 'หน่วย'}\n"
                f"• ทุนต่อหน่วย: ฿{cost_unit:.2f}"
                + (f" (แตก 1 โหล = 12 หน่วย)" if is_dozen else "")
                + f" ➔ ราคาขายแนะนำ: ฿{suggested_retail:,.2f}\n\n"
                "👉 วิธีตอบกลับแบบง่าย (สร้างสินค้าใหม่):\n"
                "พิมพ์: หน่วย/หมวด (หรือ หน่วย | หมวด)\n"
                "เช่น: อัน/ทั่วไป  หรือ  อัน/อุปกรณ์ช่าง  หรือ  ลัง/ตะปู สกรู\n"
                "*(ระบบจะดึงชื่อสินค้าและคิดราคาขายแนะนำให้อัตโนมัติค่ะ ✨)*\n\n"
                "💡 หรือระบุราคาขายเอง: หน่วย/หมวด/ราคาขาย\n"
                "💡 หรือผูกสินค้าเดิม: เดิม/บาร์โค้ด\n\n"
                f"หน่วยที่มี: {units}\nหมวดที่มี: {groups}"
            )
            prompt = bot.send_message(call.message.chat.id, prompt_msg,
                reply_markup=types.ForceReply(selective=True))
            with pending_lock:
                pending[(call.message.chat.id, prompt.message_id)] = (call.from_user.id, draft_id, index)
                chat_pending[call.message.chat.id] = (call.from_user.id, draft_id, index, time.time())
        except (ValueError, IndexError, KeyError) as exc:
            bot.answer_callback_query(call.id, str(exc)[:180], show_alert=True)
        except Exception:
            bot.send_message(call.message.chat.id, 'เปิดการตั้งค่าสินค้าไม่ได้ กรุณาลองใหม่')

    def is_reply(message):
        if not message.text:
            return False
        reply = message.reply_to_message
        with pending_lock:
            if reply and (message.chat.id, reply.message_id) in pending:
                return True
            rec = chat_pending.get(message.chat.id)
            if rec:
                user_id, draft_id, index, prompt_time = rec
                if time.time() - prompt_time < 900:  # 15 นาที
                    text = message.text.strip()
                    if any(sep in text for sep in ['/', '|', ',']) or text.startswith(('เดิม', 'ใหม่')):
                        return True
                    first_word = text.split()[0] if text.split() else ''
                    common_units = ['อัน', 'ชิ้น', 'ด้าม', 'ชุด', 'กล่อง', 'ลัง', 'ขวด', 'แกลลอน', 'ถุง', 'กิโลกรัม', 'เมตร', 'ใบ', 'หลอด', 'ม้วน', 'แผ่น']
                    if first_word in common_units:
                        return True
        return False

    def answer(message):
        reply_msg_id = getattr(message.reply_to_message, 'message_id', None)
        key = (message.chat.id, reply_msg_id)
        with pending_lock:
            if key in pending:
                user_id, draft_id, index = pending[key]
            elif message.chat.id in chat_pending:
                user_id, draft_id, index, _ = chat_pending[message.chat.id]
            else:
                return
        if user_id != message.from_user.id:
            bot.send_message(message.chat.id, 'ให้ผู้เปิดรายการเป็นผู้ตอบกลับค่ะ')
            return
        try:
            raw_text = message.text.strip()
            if '|' in raw_text:
                fields = [s.strip() for s in raw_text.split('|')]
            elif '/' in raw_text:
                fields = [s.strip() for s in raw_text.split('/')]
            elif ',' in raw_text:
                fields = [s.strip() for s in raw_text.split(',')]
            else:
                fields = [s.strip() for s in raw_text.split()]

            if not fields or not fields[0]:
                raise ValueError('กรุณาระบุข้อมูล เช่น: อัน/ทั่วไป หรือ อัน/อุปกรณ์ช่าง')

            with engine.DRAFT_LOCK:
                draft = engine.get_invoice_drafts().get(draft_id, {})
                if not own(draft, message.chat.id, user_id):
                    raise ValueError('บิลนี้ถูกปิดหรืออนุมัติไปแล้ว')
                item = draft['items'][index]

            is_existing = fields[0] == 'เดิม'
            if fields[0] == 'ใหม่':
                fields = fields[1:]

            conn = engine.get_db_connection()
            try:
                with conn.cursor() as cur:
                    if is_existing:
                        # เดิม | บาร์โค้ด  หรือ  เดิม | บาร์โค้ด | ตัวคูณ
                        if len(fields) < 2 or not fields[1]:
                            raise ValueError('กรุณาระบุบาร์โค้ด เช่น: เดิม | 0001662')
                        barcode = fields[1]
                        factor_val = fields[2] if len(fields) >= 3 else (12 if 'โหล' in str(item.get('unit', '')) else 1)
                        factor = number(factor_val, 'ตัวคูณจำนวน', True)
                        cur.execute('SELECT id,name,retailPrice FROM product WHERE barcode=%s AND isActive=1', (barcode,))
                        product = cur.fetchone()
                        if not product:
                            raise ValueError(f'ไม่พบสินค้าที่เปิดใช้งานตามบาร์โค้ด "{barcode}"')
                    else:
                        # สินค้าใหม่:
                        # 1. เต็มรูป 6 ช่องเดิม (หัก 'ใหม่' เหลือ 5): ชื่อ | หน่วย | หมวด | ราคาขาย | ตัวคูณ
                        # 2. 4 ช่อง: ชื่อ | หน่วย | หมวด | ราคาขาย
                        # 3. 3 ช่อง: หน่วย | หมวด | ราคาขาย
                        # 4. 2 ช่อง (ง่ายสุดๆ): หน่วย | หมวด
                        inv_unit = str(item.get('unit', '')).strip()
                        default_factor = 12 if 'โหล' in inv_unit else 1

                        if len(fields) == 5:
                            name, unit, group = fields[0], fields[1], fields[2]
                            retail_val = fields[3]
                            factor_val = fields[4]
                        elif len(fields) == 4:
                            name, unit, group = fields[0], fields[1], fields[2]
                            retail_val = fields[3]
                            factor_val = default_factor
                        elif len(fields) == 3:
                            name = str(item.get('name', '')).strip()
                            unit, group = fields[0], fields[1]
                            retail_val = fields[2]
                            factor_val = default_factor
                        elif len(fields) == 2:
                            name = str(item.get('name', '')).strip()
                            unit, group = fields[0], fields[1]
                            factor_val = default_factor
                            factor_num = float(number(factor_val, 'ตัวคูณจำนวน', True))
                            cost_unit = float(item['amount']) / (float(item['qty']) * factor_num)
                            calc_retail = round(cost_unit * 1.30)
                            retail_val = str(calc_retail if calc_retail >= 10 else round(cost_unit * 1.30, 1))
                        else:
                            raise ValueError('รูปแบบไม่ถูกต้อง พิมพ์สั้นๆ แค่: หน่วย | หมวด (เช่น อัน | อุปกรณ์ช่าง)')

                        factor = number(factor_val, 'ตัวคูณจำนวน', True)
                        retail = money(number(retail_val, 'ราคาขาย', True))
                        if retail <= 0 or len(name) > 191 or not name:
                            raise ValueError('ชื่อหรือราคาขายไม่ถูกต้อง')

                        cur.execute('SELECT id FROM product WHERE name=%s LIMIT 1', (name,))
                        if cur.fetchone():
                            raise ValueError(f'มีชื่อสินค้า "{name}" อยู่แล้ว กรุณาเลือกสินค้าเดิม')

                        cur.execute('SELECT id FROM unit WHERE name=%s LIMIT 1', (unit,))
                        unit_row = cur.fetchone()
                        if not unit_row:
                            cur.execute('SELECT id FROM unit WHERE name LIKE %s LIMIT 1', (f"%{unit}%",))
                            unit_row = cur.fetchone()

                        cur.execute('SELECT id FROM product_type WHERE name=%s LIMIT 1', (group,))
                        group_row = cur.fetchone()
                        if not group_row:
                            cur.execute('SELECT id FROM product_type WHERE name LIKE %s LIMIT 1', (f"%{group}%",))
                            group_row = cur.fetchone()

                        if not unit_row:
                            raise ValueError(f'ไม่พบหน่วย "{unit}" ในระบบ')
                        if not group_row:
                            raise ValueError(f'ไม่พบหมวด "{group}" ในระบบ')

                        spec = dict(name=name, unit_id=unit_row['id'], product_type=group_row['id'],
                                    retail_price=float(retail), confirmed=True)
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
                if is_existing:
                    item.pop('new_product', None)
                    item.update(product_id=product['id'], pos_name=product['name'], retail_price=float(product['retailPrice']))
                else:
                    item.update(product_id=None, pos_name=name, new_product=spec, retail_price=float(retail))
                engine.save_invoice_draft(draft_id, draft)
            with pending_lock:
                pending.pop(key, None)
                chat_pending.pop(message.chat.id, None)
            markup = types.InlineKeyboardMarkup()
            markup.row(types.InlineKeyboardButton('อนุมัติสร้างสินค้าและใบรับเข้ารอตรวจรับ', callback_data=f'approve_inv:{draft_id}'))
            add_buttons(markup, types, draft)
            lines = []
            for n, row in enumerate(draft['items'], 1):
                state = 'สินค้าใหม่ (Auto Barcode สุ่มไม่ซ้ำ)' if row.get('new_product') else ('สินค้าเดิม' if row.get('product_id') else 'ยังไม่เลือกสินค้า')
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
        if item.get('skipped'):
            continue
        if not item.get('product_id'):
            name = item.get('name', '')[:20]
            markup.row(types.InlineKeyboardButton(
                f"⚠️ แถว {index+1}: {name} (ตั้งค่าสินค้าใหม่)",
                callback_data=f"invproduct:{draft['draftId']}:{index}"))
