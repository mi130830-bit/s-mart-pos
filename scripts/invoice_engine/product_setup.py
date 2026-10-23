"""Persistent, owner-bound invoice review: one question/product at a time."""
import copy
import html
import logging
import re
import uuid
from decimal import Decimal
from difflib import SequenceMatcher
from .catalog import normalized
from .review_editing import ReviewEditing, header_snapshot, numeric_text
from .receiving import money, number, validate_draft, review_signature, is_reviewed, stock_quantity

LOG = logging.getLogger(__name__)
TEXT_STAGES = ('search', 'newname', 'retail', 'factor', 'quantity', 'header',
               'supplier_query', 'line_number', 'line_amount', 'new_retail')


def search_products(query, products):
    key = normalized(query)
    if not key:
        return []
    words = [normalized(word) for word in query.split() if normalized(word)]
    specs = set(re.findall(r'\d+(?:[./-]\d+)*', query))
    scored = []
    for row in products:
        name = normalized(row['name'])
        exact = key in (name, normalized(row.get('barcode')))
        contains = all(word in name for word in words)
        similarity = SequenceMatcher(None, key, name).ratio()
        target_specs = set(re.findall(r'\d+(?:[./-]\d+)*', row['name']))
        mismatch = bool(specs and not specs.issubset(target_specs))
        if exact or contains or similarity >= .4:
            scored.append(((exact, not mismatch, contains, similarity), dict(row, spec_warning=mismatch)))
    scored.sort(key=lambda pair: pair[0], reverse=True)
    return [row for _, row in scored[:20]]


def converted_item(item, factor, quantity):
    if item.get('requires_price_review'):
        raise ValueError('ยังอ่านยอดเงินของรายการนี้ไม่ได้ กรุณากดแก้ยอดเงินรายการ ไม่ถือว่าเป็นของแถมค่ะ')
    factor = number(factor, 'จำนวนต่อหน่วยในบิล', True)
    quantity = number(quantity, 'จำนวนในบิล', True)
    qty = stock_quantity(quantity * factor)
    amount = number(item['amount'], 'ยอดรายการ')
    cost = (amount / qty).quantize(Decimal('0.0001'))
    if qty != qty.quantize(Decimal('0.0001')) or money(qty * cost) != money(amount):
        raise ValueError(f'จำนวนรับ {qty:g} × ทุนที่เก็บได้ {cost:,.4f} = {money(qty * cost):,.2f} บาท '
                         f'แต่ยอดรายการคือ {money(amount):,.2f} บาท\nกรุณาตรวจยอดเงิน จำนวน และหน่วยจากแถวนี้ในบิลค่ะ')
    return dict(invoice_qty=float(quantity), quantity_factor=float(factor),
                qty=float(qty), cost_price=float(cost))


def add_buttons(markup, types, draft):
    count = sum(not is_reviewed(row) and not row.get('skipped') for row in draft.get('items', []))
    markup.row(types.InlineKeyboardButton(f'ตรวจทีละรายการ / ทำต่อ ({count} รายการ)',
        callback_data=f"jstart:{draft['draftId']}"))


def send_entry(bot, types, draft):
    markup = types.InlineKeyboardMarkup()
    add_buttons(markup, types, draft)
    markup.row(types.InlineKeyboardButton('งานค้างของฉัน', callback_data='jlist:0'))
    text = (
        f"รับบิล {draft.get('invoiceNo', '')} แล้วค่ะ\nผู้ขาย: {draft.get('supplierName', 'ยังไม่ระบุ')}\n"
        f"{len(draft['items'])} รายการ • รวม {draft['grandTotal']:,.2f} บาท\n"
        'เจนนี่จะพาตรวจทีละรายการ สินค้าใหม่เว้นบาร์โค้ดไว้เติมใน PO ได้ค่ะ')
    bot.send_message(draft['ownerChatId'], html.escape(text), reply_markup=markup, parse_mode='HTML')


class InvoiceReview(ReviewEditing):
    def __init__(self, bot, types, engine):
        self.bot, self.types, self.engine = bot, types, engine
        self.on_open = None

    def message(self, chat, text, **kwargs):
        # TeleBot defaults None to the bot-wide HTML mode: escape supplier/OCR text.
        kwargs['parse_mode'] = 'HTML'
        return self.bot.send_message(chat, html.escape(str(text)), **kwargs)

    def query(self, sql, args=()):
        conn = self.engine.get_db_connection()
        try:
            with conn.cursor() as cur:
                cur.execute(sql, args)
                return cur.fetchall()
        finally:
            conn.close()

    def draft(self, draft_id, chat, user):
        draft = self.engine.get_invoice_drafts().get(draft_id)
        if not draft or draft.get('ownerChatId') != chat:
            raise ValueError('ไม่พบบิลในห้องนี้ค่ะ')
        if draft.get('ownerUserId') not in (None, user):
            raise ValueError('ให้ผู้เปิดตรวจบิลเป็นผู้ทำรายการต่อค่ะ')
        if draft.get('status') != 'PENDING' or draft.get('poId'):
            raise ValueError('บิลนี้ปิดหรือสร้าง PO ไปแล้วค่ะ')
        return draft

    def save(self, draft):
        self.engine.save_invoice_draft(draft['draftId'], draft)

    def product(self, pid):
        rows = self.query('''SELECT p.id,p.name,p.barcode,p.retailPrice,p.unitId,
            u.name AS unit_name FROM product p LEFT JOIN unit u ON u.id=p.unitId
            WHERE p.id=%s AND p.isActive=1''', (pid,))
        if not rows:
            raise ValueError('สินค้านี้ถูกปิดใช้งานแล้ว กรุณาค้นใหม่ค่ะ')
        return dict(rows[0], retailPrice=float(rows[0]['retailPrice'] or 0))

    def find(self, draft, text):
        if not text.strip() or len(text) > 191:
            raise ValueError('พิมพ์ชื่อสินค้าหรือบาร์โค้ด ไม่เกิน 191 ตัวอักษรค่ะ')
        rows = self.query('''SELECT p.id,p.name,p.barcode,u.name AS unit_name
            FROM product p LEFT JOIN unit u ON u.id=p.unitId WHERE p.isActive=1''')
        draft['reviewFlow'].update(query=text.strip(), candidates=search_products(text, rows),
                                   candidate=0, stage='candidate')

    def begin_item(self, draft, index):
        if not 0 <= index < len(draft['items']):
            raise ValueError('ไม่มีรายการนี้ค่ะ')
        item = draft['items'][index]
        if item.get('skipped'):
            self.next_item(draft)
            return
        state = dict(index=index, stage='search', quantity=item.get('invoice_qty', item['qty']),
                     factor=item.get('quantity_factor', 1))
        draft['reviewFlow'] = state
        if item.get('product_id'):
            state.update(selected=self.product(item['product_id']), stage='review')
        elif item.get('new_product'):
            spec = copy.deepcopy(item['new_product'])
            if not spec.get('unit_name'):
                units = self.query('SELECT id,name FROM unit WHERE id=%s', (spec['unit_id'],))
                spec['unit_name'] = units[0]['name'] if units else ''
            state.update(new=spec, stage='review')
        else:
            self.find(draft, item.get('name') or 'สินค้า')

    def next_item(self, draft):
        for index, item in enumerate(draft['items']):
            if not item.get('skipped') and not is_reviewed(item):
                self.begin_item(draft, index)
                return
        draft['reviewFlow'] = dict(stage='summary', index=0)

    def send(self, draft, text, buttons=(), prompt=False):
        state = draft['reviewFlow']
        state['token'] = uuid.uuid4().hex[:8]
        state.pop('prompt', None)
        markup = self.types.InlineKeyboardMarkup()
        actions = list(buttons)
        if state['stage'] not in ('paused', 'cancel', 'summary'):
            actions.append(('พักไว้ก่อน', 'pause'))
        if state['stage'] not in ('paused', 'cancel', 'editmenu') and not any(action == 'editmenu' for _, action in actions):
            actions.append(('แก้ข้อมูลบิล / เลือกรายการ', 'editmenu'))
        for label, action in actions:
            markup.row(self.types.InlineKeyboardButton(label,
                callback_data=f"jpo:{draft['draftId']}:{state['token']}:{action}"))
        state['actions'] = [action for _, action in actions]
        state['item_signature'] = review_signature(draft['items'][state.get('index', 0)])
        state['header_snapshot'] = header_snapshot(draft)
        self.save(draft)
        self.message(draft['ownerChatId'], text, reply_markup=markup, parse_mode=None)
        if prompt:
            msg = self.message(draft['ownerChatId'], text + '\n\nตอบกลับข้อความนี้ได้เลยค่ะ',
                reply_markup=self.types.ForceReply(selective=False), parse_mode=None)
            state['prompt'] = msg.message_id
            self.save(draft)

    def render(self, draft):
        if self.render_edit(draft):
            return
        state = draft['reviewFlow']
        stage = state['stage']
        index = state.get('index', 0)
        item = draft['items'][index]
        chosen = state.get('selected') or state.get('new') or {}
        display_name = chosen.get('name') or item.get('name', '')
        head = (f"บิล {draft.get('invoiceNo', '')} • รายการที่ {index+1}/{len(draft['items'])}\n"
                f"สินค้า: {display_name}\n"
                f"จำนวนเดิม {item.get('invoice_qty', item.get('qty'))} {item.get('invoice_unit') or item.get('unit') or ''}"
                f" • ยอดรายการ {item.get('amount', 0):,.2f} บาท\n")
        invoice_unit = item.get('invoice_unit') or item.get('unit') or 'หน่วยในบิล'
        stock_unit = (state.get('selected') or state.get('new') or {}).get('unit_name') or 'หน่วยรับเข้า'
        factor_label = f'แก้จำนวน{stock_unit}ต่อ{invoice_unit}'
        if stage == 'candidate':
            rows = state['candidates']
            buttons = [('พิมพ์ค้นใหม่', 'search'), ('ไม่มีในรายการ / สร้างใหม่', 'newname')]
            if rows:
                row = rows[state['candidate']]
                self.send(draft, head + f"ตัวเลือก {state['candidate']+1}/{len(rows)}\n{row['name']}\n"
                    f"รหัส {row['id']} • บาร์โค้ด {row.get('barcode') or 'ยังไม่มี'}\n"
                    f"หน่วย: {row.get('unit_name') or 'ไม่ระบุ'}\n"
                    + ('⚠️ ตัวเลขขนาด/รุ่นไม่ตรงหรือไม่ครบ กรุณาตรวจให้แน่ใจ\n' if row.get('spec_warning') else '')
                    + 'ใช่สินค้าตัวนี้ไหมคะ?',
                    [('ใช่ตัวนี้', 'choose'), ('ดูตัวถัดไป', 'next')] + buttons)
            else:
                self.send(draft, head + f"ยังไม่พบสินค้าที่ใกล้เคียงกับ “{state['query']}” ค่ะ", buttons)
        elif stage in ('search', 'newname', 'retail', 'factor', 'quantity'):
            prompts = {
                'search': 'พิมพ์ชื่อ รุ่น ขนาด หรือบาร์โค้ดเพื่อค้นสินค้าค่ะ',
                'newname': 'พิมพ์ชื่อสินค้าใหม่ให้ครบรุ่นและขนาดค่ะ (ยังไม่ต้องใส่บาร์โค้ด)',
                'retail': 'ราคาขายต่อหน่วยกี่บาทคะ? พิมพ์ตัวเลขค่ะ',
                'factor': f"1 {invoice_unit} มีกี่ {stock_unit} คะ?\n"
                          f'เช่น 1 {invoice_unit} มี 50 {stock_unit} ให้พิมพ์ 50\n'
                          'แก้เฉพาะจำนวนต่อหน่วย จำนวนที่ซื้อและยอดเงินรายการยังเท่าเดิมค่ะ (หน่วยเดียวกันพิมพ์ 1)',
                'quantity': 'จำนวนตามบิลเท่าไรคะ? พิมพ์ตัวเลข (ยอดเงินรายการยังคงเดิม)',
            }
            self.send(draft, head + prompts[stage], [('กลับไปเลือกรายการ', 'restart')], prompt=True)
        elif stage in ('unit', 'group'):
            rows, page = state['options'], state.get('page', 0)
            buttons = [(row['name'], f'option.{page+i}') for i, row in enumerate(rows[page:page+8])]
            if page:
                buttons.append(('หน้าก่อน', 'prevpage'))
            if page + 8 < len(rows):
                buttons.append(('หน้าถัดไป', 'nextpage'))
            self.send(draft, head + ('เลือกหน่วยขายค่ะ' if stage == 'unit' else 'เลือกหมวดสินค้าค่ะ'),
                      buttons + [('กลับไปแก้ชื่อ', 'newname')])
        elif stage == 'review':
            try:
                values = converted_item(item, state['factor'], state['quantity'])
            except ValueError as exc:
                self.send(draft, head + str(exc), [('แก้จำนวนในบิล', 'quantity'),
                    ('แก้ยอดเงินรายการ', 'line_amount'), (factor_label, 'factor'),
                    ('แก้ข้อมูลบิล', 'editmenu')])
                return
            selected = state.get('selected')
            row = selected or state['new']
            retail = row.get('retailPrice', row.get('retail_price', 0))
            self.send(draft, head
                + (f"รหัส {selected['id']}\n" if selected else 'สินค้าใหม่ • รอใส่บาร์โค้ดใน PO\n')
                + f"จำนวนที่ซื้อ {state['quantity']:g} {invoice_unit} • 1 {invoice_unit} = {state['factor']:g} {stock_unit}\n"
                f"รับ {values['qty']:g} {row.get('unit_name') or ''} × ทุน {values['cost_price']:,.4f}\n"
                f"ยอดรายการ {item['amount']:,.2f} บาท • ราคาขาย {retail:,.2f} บาท\nตรวจตรงกับบิลแล้วหรือยังคะ?",
                [('ถูกต้อง / รายการถัดไป', 'confirm'), ('เลือกสินค้าใหม่', 'search'),
                 ('แก้จำนวนในบิล', 'quantity'), ('แก้ยอดเงินรายการ', 'line_amount'),
                 (factor_label, 'factor'), ('แก้ข้อมูลบิล / เลือกแถว', 'editmenu'),
                 ('ย้อนรายการก่อน', 'previous')]
                + ([('แก้ราคาขายสินค้าใหม่', 'new_retail')] if not selected else []))
        elif stage == 'summary':
            summary = '\n'.join(
                f"{i+1}. {r.get('pos_name') or r.get('name')} • {r['qty']:g} × {r['cost_price']:,.4f} = {r['amount']:,.2f}"
                + (' [สินค้าใหม่ รอใส่บาร์โค้ด]' if r.get('new_product') else '')
                + (' [ของแถมตามหมายเหตุเดิม ไม่รับสต็อก]' if r.get('skipped') else '')
                for i, r in enumerate(draft['items']))
            for start in range(0, len(summary), 3500):
                self.message(draft['ownerChatId'], summary[start:start+3500], parse_mode=None)
            issues = '\n'.join(str(v) for v in draft.get('reviewIssues', []))[:1000]
            notes = str(draft.get('userNotes') or '')[:800]
            try:
                validate_draft(draft)
                buttons, error = [('ยืนยันสร้าง PO รอตรวจรับ', 'approve')], ''
            except ValueError as exc:
                buttons, error = [], f'\nยังสร้าง PO ไม่ได้: {exc}'
            self.send(draft, f"บิล {draft.get('invoiceNo', '')} • {draft.get('supplierName', '')}\n"
                f"วันที่บิล: {draft.get('invoiceDate') or 'ยังไม่ระบุ'}\n"
                f"เครดิต: {draft.get('creditDays', 0)} วัน • ครบกำหนด: {draft.get('dueDate') or 'ไม่ระบุ'}\n"
                f"VAT บวกเพิ่ม: {draft.get('vat', 0):,.2f} บาท\n"
                f"รวม {draft['grandTotal']:,.2f} บาท\nสินค้าใหม่เริ่มสต็อก 0 และเว้นบาร์โค้ดไว้เติมใน PO"
                + (f'\nคำอธิบายจากผู้ส่ง: {notes}' if notes else '')
                + (f'\nข้อสังเกตจากบิล: {issues}' if issues else '') + error,
                buttons + [('แก้ข้อมูลบิล / เลือกรายการ', 'editmenu'),
                           ('ตรวจ / แก้ตั้งแต่รายการแรก', 'first'), ('พักไว้ก่อน', 'pause'), ('ยกเลิกบิล', 'cancel')])
        elif stage == 'paused':
            self.send(draft, 'พักบิลไว้แล้วค่ะ กดทำต่อเมื่อพร้อมได้เลย', [('ทำต่อ', 'resume'), ('ยกเลิกบิล', 'cancel')])
        elif stage == 'cancel':
            self.send(draft, 'ต้องการยกเลิกฉบับร่างนี้หรือไม่คะ?', [('ยืนยันยกเลิก', 'discard'), ('กลับไปทำต่อ', 'resume')])

    def options(self, draft, stage):
        table = 'unit' if stage == 'unit' else 'product_type'
        rows = self.query(f'SELECT id,name FROM {table} ORDER BY name')
        if not rows:
            raise ValueError('ยังไม่มีหน่วยหรือหมวดในระบบ กรุณาตั้งค่าใน POS ก่อนค่ะ')
        draft['reviewFlow'].update(stage=stage, options=rows, page=0)

    def confirm(self, draft):
        state = draft['reviewFlow']
        item = copy.deepcopy(draft['items'][state['index']])
        item.update(converted_item(item, state['factor'], state['quantity']))
        item.setdefault('invoice_unit', item.get('unit', ''))
        if state.get('selected'):
            product = self.product(state['selected']['id'])
            item.pop('new_product', None)
            item.update(product_id=product['id'], pos_name=product['name'], barcode=product.get('barcode'),
                        retail_price=product['retailPrice'], unit=product.get('unit_name'))
        else:
            spec = dict(state['new'], confirmed=True)
            item.update(product_id=None, pos_name=spec['name'], barcode=None,
                        new_product=spec, retail_price=spec['retail_price'], unit=spec['unit_name'])
        item['review_confirmed'] = True
        item['review_signature'] = review_signature(item)
        draft['items'][state['index']] = item
        self.save(draft)
        self.next_item(draft)

    def action(self, draft, action):
        if self.edit_action(draft, action):
            return True
        state = draft['reviewFlow']
        stage = state['stage']
        if action == 'pause':
            state.update(resume_stage=stage, stage='paused')
        elif action == 'resume':
            if stage == 'paused':
                state['stage'] = state.pop('resume_stage', 'search')
            elif stage == 'cancel' and state.get('cancel_stage'):
                state['stage'] = state.pop('cancel_stage')
            else:
                self.next_item(draft)
        elif action == 'cancel':
            state['cancel_stage'] = stage
            state['stage'] = 'cancel'
        elif action == 'discard':
            draft['status'] = 'REJECTED'
            self.save(draft)
            self.message(draft['ownerChatId'], 'ยกเลิกฉบับร่างแล้วค่ะ', parse_mode=None)
            return False
        elif action in ('first', 'previous', 'restart'):
            self.begin_item(draft, 0 if action == 'first' else max(0, state['index'] - (action == 'previous')))
        elif action == 'search':
            state['stage'] = 'search'
        elif action == 'newname':
            state.pop('selected', None)
            state.update(new={}, stage='newname')
        elif action == 'next':
            state['candidate'] = (state['candidate'] + 1) % len(state['candidates'])
        elif action == 'choose':
            row = self.product(state['candidates'][state['candidate']]['id'])
            state.pop('new', None)
            state.update(selected=row, stage='factor')
        elif action.startswith('option.'):
            row = state['options'][int(action.split('.')[1])]
            if stage == 'unit':
                state['new'].update(unit_id=row['id'], unit_name=row['name'])
                self.options(draft, 'group')
            else:
                state['new'].update(product_type=row['id'], group_name=row['name'])
                state['stage'] = 'retail'
        elif action in ('nextpage', 'prevpage'):
            state['page'] += 8 if action == 'nextpage' else -8
        elif action in ('factor', 'quantity'):
            state['stage'] = action
        elif action == 'confirm':
            self.confirm(draft)
        elif action == 'approve':
            validate_draft(draft)
            result = self.engine.create_purchase_order_from_invoice(draft['draftId'])
            if not result.get('success'):
                raise ValueError(result.get('error', 'สร้าง PO ไม่สำเร็จ'))
            self.message(draft['ownerChatId'], f"สร้าง PO #{result['po_id']} รอตรวจรับแล้วค่ะ\n"
                'เปิดใบ PO ใน POS แล้วกดแก้ไขข้างชื่อสินค้าเพื่อเติมบาร์โค้ดจริงได้ทีละรายการ\n'
                'สต็อกจะเพิ่มเมื่อยืนยันตรวจรับค่ะ', parse_mode=None)
            if result.get('warning'):
                self.message(draft['ownerChatId'], result['warning'], parse_mode=None)
            return False
        else:
            raise ValueError('กรุณาใช้ปุ่มจากข้อความล่าสุดค่ะ')
        return True

    def pause_others(self, draft, chat, user):
        for other in self.engine.get_invoice_drafts().values():
            if other.get('draftId') != draft['draftId'] and other.get('ownerChatId') == chat and other.get('ownerUserId') == user:
                flow = other.get('reviewFlow', {})
                if flow and flow.get('stage') not in ('paused', 'cancel'):
                    flow.update(resume_stage=flow['stage'], stage='paused', token=uuid.uuid4().hex[:8])
                    flow.pop('prompt', None)
                    self.save(other)

    def list_jobs(self, chat, user, page=0):
        with self.engine.DRAFT_LOCK:
            drafts = [d for d in self.engine.get_invoice_drafts().values()
                      if d.get('status') == 'PENDING' and not d.get('poId')
                      and d.get('ownerChatId') == chat and d.get('ownerUserId') in (None, user)]
        drafts.sort(key=lambda d: d.get('created_at', ''), reverse=True)
        page = max(0, min(page, max(0, (len(drafts)-1)//8)))
        markup = self.types.InlineKeyboardMarkup()
        for draft in drafts[page*8:page*8+8]:
            left = sum(not is_reviewed(row) and not row.get('skipped') for row in draft.get('items', []))
            markup.row(self.types.InlineKeyboardButton(
                f"{str(draft.get('invoiceNo', ''))[:24]} • {str(draft.get('supplierName', ''))[:22]} • เหลือ {left}",
                callback_data=f"jstart:{draft['draftId']}"))
        if page:
            markup.row(self.types.InlineKeyboardButton('หน้าก่อน', callback_data=f'jlist:{page-1}'))
        if (page+1)*8 < len(drafts):
            markup.row(self.types.InlineKeyboardButton('หน้าถัดไป', callback_data=f'jlist:{page+1}'))
        self.message(chat, f'งานค้าง {len(drafts)} ใบค่ะ เลือกใบที่ต้องการทำต่อ'
                     if drafts else 'ไม่มีบิลรอตรวจค่ะ เริ่มใบใหม่ได้ด้วย /po', reply_markup=markup)

    def job_command(self, message):
        chat, user = message.chat.id, message.from_user.id
        text = message.text.strip()
        match = re.fullmatch(r'แก้(?:ไข)?รายการ\s*(\d+)', text)
        if not match:
            self.list_jobs(chat, user)
            return
        if self.on_open:
            self.on_open(chat, user)
        try:
            with self.engine.DRAFT_LOCK:
                drafts = [d for d in self.engine.get_invoice_drafts().values()
                          if d.get('status') == 'PENDING' and not d.get('poId')
                          and d.get('ownerChatId') == chat and d.get('ownerUserId') == user
                          and d.get('reviewFlow', {}).get('stage') not in (None, 'paused')]
                if len(drafts) != 1:
                    self.list_jobs(chat, user)
                    return
                draft = drafts[0]
                self.begin_item(draft, int(match[1])-1)
                self.render(draft)
        except (ValueError, IndexError) as exc:
            self.message(chat, str(exc))

    def callback(self, call):
        chat, user = call.message.chat.id, call.from_user.id
        try:
            # Acknowledge immediately; SQL or rendering must not expire the callback.
            try:
                self.bot.answer_callback_query(call.id)
            except Exception:
                pass
            if call.data.startswith('jlist:'):
                self.list_jobs(chat, user, int(call.data.split(':')[1]))
                return
            if self.on_open and call.data.startswith(('jstart:', 'invproduct:', 'invpick:', 'approve_inv:', 'cancel_inv:')):
                self.on_open(chat, user)
            with self.engine.DRAFT_LOCK:
                parts = call.data.split(':')
                draft = self.draft(parts[1], chat, user)
                if parts[0] in ('jstart', 'invproduct', 'invpick', 'approve_inv', 'cancel_inv'):
                    draft.update(ownerUserId=user, guidedReview=True)
                    self.pause_others(draft, chat, user)
                    if parts[0] == 'cancel_inv':
                        draft['reviewFlow'] = dict(stage='cancel', index=0)
                    elif parts[0] in ('invproduct', 'invpick'):
                        self.begin_item(draft, int(parts[2]))
                    elif draft.get('reviewFlow') and draft['reviewFlow']['stage'] == 'paused':
                        state = draft['reviewFlow']
                        state['stage'] = state.pop('resume_stage', 'search')
                    elif not draft.get('reviewFlow'):
                        self.next_item(draft)
                else:
                    state = draft.get('reviewFlow', {})
                    if len(parts) != 4 or parts[2] != state.get('token') or parts[3] not in state.get('actions', []):
                        raise ValueError('ปุ่มเก่าแล้วค่ะ กรุณาใช้ข้อความล่าสุด หรือกดทำต่อจากบิล')
                    if state.get('header_snapshot') != header_snapshot(draft):
                        self.render(draft)
                        raise ValueError('ข้อมูลหัวบิลเปลี่ยนแล้วค่ะ กรุณาตรวจข้อความล่าสุดก่อนยืนยัน')
                    if state.get('item_signature') != review_signature(draft['items'][state.get('index', 0)]):
                        self.begin_item(draft, state.get('index', 0))
                        self.render(draft)
                        raise ValueError('รายการมีการเปลี่ยนแปลง กรุณาตรวจข้อมูลล่าสุดอีกครั้งค่ะ')
                    self.pause_others(draft, chat, user)
                    if not self.action(draft, parts[3]):
                        return
                self.render(draft)
        except (ValueError, IndexError, KeyError) as exc:
            self.message(chat, str(exc), parse_mode=None)
        except Exception:
            LOG.exception('Invoice review callback failed')
            self.message(chat, 'ทำรายการไม่สำเร็จค่ะ กดทำต่อจากบิลเพื่อลองอีกครั้ง', parse_mode=None)

    def active_reply(self, message):
        if not message.text or message.text.startswith('/'):
            return None
        replied = getattr(message.reply_to_message, 'message_id', None)
        matches = []
        for draft in self.engine.get_invoice_drafts().values():
            flow = draft.get('reviewFlow', {})
            if (draft.get('status') == 'PENDING' and not draft.get('poId') and
                draft.get('ownerChatId') == message.chat.id and draft.get('ownerUserId') == message.from_user.id and
                flow.get('stage') in TEXT_STAGES and flow.get('prompt')):
                if replied == flow['prompt'] or (not replied and message.chat.type == 'private'):
                    matches.append(draft)
        return matches[0] if len(matches) == 1 else None

    def is_reply(self, message):
        with self.engine.DRAFT_LOCK:
            return self.active_reply(message) is not None

    def answer(self, message):
        try:
            with self.engine.DRAFT_LOCK:
                draft = self.active_reply(message)
                if not draft:
                    return
                state, text = draft['reviewFlow'], message.text.strip()
                if state.get('header_snapshot') != header_snapshot(draft):
                    self.render(draft)
                    return
                if state.get('item_signature') != review_signature(draft['items'][state['index']]):
                    self.begin_item(draft, state['index'])
                    self.render(draft)
                    return
                stage = state['stage']
                if self.edit_answer(draft, text):
                    pass
                elif stage == 'search':
                    self.find(draft, text)
                elif stage == 'newname':
                    if not text or len(text) > 191:
                        raise ValueError('กรุณาระบุชื่อสินค้าไม่เกิน 191 ตัวอักษรค่ะ')
                    if self.query('SELECT id FROM product WHERE name=%s LIMIT 1', (text,)):
                        raise ValueError('มีชื่อสินค้านี้แล้วค่ะ กดกลับไปค้นสินค้าเดิม หรือตรวจสินค้าปิดใช้งานใน POS')
                    state['new'] = dict(name=text)
                    self.options(draft, 'unit')
                elif stage == 'retail':
                    retail = float(money(number(numeric_text(text), 'ราคาขาย', True)))
                    if retail <= 0:
                        raise ValueError('ราคาขายต้องมากกว่า 0 บาทค่ะ')
                    state['new']['retail_price'] = retail
                    state['stage'] = 'factor'
                elif stage in ('factor', 'quantity'):
                    value = float(number(numeric_text(text), 'จำนวน', True))
                    factor = value if stage == 'factor' else state['factor']
                    quantity = value if stage == 'quantity' else state['quantity']
                    # Keep the explicit answer in review state even if arithmetic needs correction.
                    state.update(factor=factor, quantity=quantity, stage='review')
                self.render(draft)
        except ValueError as exc:
            self.message(message.chat.id, str(exc), parse_mode=None)
            with self.engine.DRAFT_LOCK:
                current = self.active_reply(message)
                if current:
                    self.render(current)
        except Exception:
            LOG.exception('Invoice review answer failed')
            self.message(message.chat.id, 'ยังบันทึกคำตอบไม่ได้ค่ะ กรุณาตอบคำถามเดิมอีกครั้ง', parse_mode=None)


def install(bot, types):
    from . import engine
    review = InvoiceReview(bot, types, engine)
    bot.register_callback_query_handler(review.callback,
        func=lambda call: call.data.startswith(('jstart:', 'jpo:', 'jlist:', 'invproduct:', 'invpick:', 'approve_inv:', 'cancel_inv:')))
    bot.register_message_handler(review.job_command,
        func=lambda message: bool(message.text and (
            message.text.strip().split('@')[0] in ('/po_pending', 'งานค้าง', 'งานค้างของฉัน') or
            re.fullmatch(r'แก้(?:ไข)?รายการ\s*\d+', message.text.strip()))), content_types=['text'])
    bot.register_message_handler(review.answer, func=review.is_reply, content_types=['text'])
    return review
