"""Explicit draft corrections; no SQL writes or inferred transaction values."""
import re
from .receiving import money, number, parse_invoice_date

HEADER_FIELDS = {
    'invoiceNo': 'เลขที่บิล', 'invoiceDate': 'วันที่บิล',
    'dueDate': 'วันครบกำหนด (พิมพ์ - หากไม่มี)', 'creditDays': 'จำนวนวันเครดิต',
    'grandTotal': 'ยอดสุทธิรวม VAT', 'vat': 'VAT ที่บวกเพิ่มจากยอดรายการ',
}


def header_snapshot(draft):
    return {key: draft.get(key) for key in (*HEADER_FIELDS, 'supplierId', 'supplierName')}


def parse_date(text):
    return parse_invoice_date(text)


def numeric_text(text):
    text = text.strip()
    if ',' in text:
        if not re.fullmatch(r'\d{1,3}(?:,\d{3})+(?:\.\d+)?', text):
            raise ValueError('ตัวเลขคั่นหลักพันไม่ถูกต้องค่ะ')
        text = text.replace(',', '')
    return text


class ReviewEditing:
    def render_edit(self, draft):
        state = draft['reviewFlow']
        stage = state['stage']
        if stage == 'editmenu':
            self.send(draft, 'ต้องการแก้ส่วนไหนของบิลคะ?',
                [('เลือกรายการตามลำดับ', 'line_number'), ('ผู้ขาย', 'supplier_query')]
                + [(label, 'field.' + key) for key, label in HEADER_FIELDS.items()]
                + [('กลับไปสรุป / ตรวจต่อ', 'continue')])
        elif stage == 'supplier_choices':
            self.send(draft, 'เลือกผู้ขายที่ตรงกับบิลค่ะ',
                [(row['name'], f'supplier.{i}') for i, row in enumerate(state['suppliers'])]
                + [('ค้นผู้ขายใหม่', 'supplier_query'), ('กลับเมนูแก้ไข', 'editmenu')])
        elif stage in ('header', 'supplier_query', 'line_number', 'line_amount', 'new_retail'):
            prompts = {
                'header': f"พิมพ์{HEADER_FIELDS.get(state.get('field'), '')}ที่ถูกต้องค่ะ",
                'supplier_query': 'พิมพ์ชื่อผู้ขายเพื่อค้นจาก SQL ค่ะ',
                'line_number': f"พิมพ์ลำดับรายการที่ต้องการแก้ (1–{len(draft['items'])}) ค่ะ",
                'line_amount': 'พิมพ์ยอดเงินรวมของรายการนี้ตามบิลค่ะ\nระบบจะคำนวณทุนต่อหน่วยใหม่ ส่วนยอดสุทธิทั้งใบจะยังไม่เปลี่ยน',
                'new_retail': 'พิมพ์ราคาขายต่อหน่วยของสินค้าใหม่ค่ะ',
            }
            self.send(draft, prompts[stage], [('กลับเมนูแก้ไข', 'editmenu')], prompt=True)
        else:
            return False
        return True

    def edit_action(self, draft, action):
        state = draft['reviewFlow']
        if action in ('editmenu', 'line_number', 'supplier_query', 'line_amount', 'new_retail'):
            state['stage'] = action
        elif action == 'continue':
            self.next_item(draft)
        elif action.startswith('field.'):
            key = action.split('.')[1]
            if key not in HEADER_FIELDS:
                raise ValueError('ช่องข้อมูลไม่ถูกต้อง')
            state.update(stage='header', field=key)
        elif action.startswith('supplier.'):
            row = state['suppliers'][int(action.split('.')[1])]
            draft.update(supplierId=row['id'], supplierName=row['name'])
            for item in draft['items']:
                item.pop('review_confirmed', None)
            state['stage'] = 'editmenu'
        else:
            return False
        return True

    def edit_answer(self, draft, text):
        state = draft['reviewFlow']
        stage = state['stage']
        if stage == 'line_number':
            if not text.isdigit() or not 1 <= int(text) <= len(draft['items']):
                raise ValueError('ลำดับรายการไม่ถูกต้องค่ะ')
            if draft['items'][int(text)-1].get('skipped'):
                raise ValueError('รายการนี้เป็นหมายเหตุของแถมเดิม กรุณาตรวจใน POS ค่ะ')
            self.begin_item(draft, int(text)-1)
        elif stage == 'supplier_query':
            if not text or len(text) > 191:
                raise ValueError('กรุณาระบุชื่อผู้ขายค่ะ')
            # Escape LIKE wildcards so a typed name is treated literally.
            term = text.replace('!', '!!').replace('%', '!%').replace('_', '!_')
            rows = self.query("SELECT id,name FROM supplier WHERE name LIKE %s ESCAPE '!' ORDER BY name LIMIT 12", ('%' + term + '%',))
            if not rows:
                raise ValueError('ไม่พบผู้ขาย ลองพิมพ์ชื่อให้สั้นลงค่ะ')
            state.update(stage='supplier_choices', suppliers=rows)
        elif stage == 'header':
            key = state['field']
            if key in ('grandTotal', 'vat'):
                value = float(money(number(numeric_text(text), HEADER_FIELDS[key])))
            elif key in ('invoiceDate', 'dueDate'):
                value = '' if key == 'dueDate' and text.strip() == '-' else parse_date(text)
            elif key == 'creditDays':
                days = number(numeric_text(text), 'วันเครดิต')
                if days != days.to_integral_value() or days > 2147483647:
                    raise ValueError('วันเครดิตต้องเป็นจำนวนเต็มที่ไม่ติดลบค่ะ')
                value = int(days)
            else:
                if not text or len(text) > 100:
                    raise ValueError('เลขที่บิลต้องมี 1–100 ตัวอักษรค่ะ')
                value = text
                draft['generatedReference'] = False
            draft[key] = value
            state['stage'] = 'editmenu'
        elif stage == 'line_amount':
            from .product_setup import converted_item
            item = dict(draft['items'][state['index']])
            item['amount'] = float(money(number(numeric_text(text), 'ยอดรายการ')))
            item['requires_price_review'] = False
            item.update(converted_item(item, state['factor'], state['quantity']))
            item.pop('review_confirmed', None)
            draft['items'][state['index']] = item
            state['stage'] = 'review' if state.get('selected') or state.get('new') else 'search'
        elif stage == 'new_retail':
            retail = float(money(number(numeric_text(text), 'ราคาขาย', True)))
            if retail <= 0:
                raise ValueError('ราคาขายต้องมากกว่า 0 ค่ะ')
            state['new']['retail_price'] = retail
            state['stage'] = 'review'
        else:
            return False
        return True
