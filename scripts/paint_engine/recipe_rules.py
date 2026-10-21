"""Paint facts and comparison rules. Unknown image fields never become defaults."""
import re
from decimal import Decimal, InvalidOperation, ROUND_DOWN, ROUND_HALF_UP

BASE_IDS = {'1/4 GL': dict(A=1767, B=1766, C=1765, D=1764),
            '1 GL': dict(A=344, B=343, C=342, D=341),
            '2.5 GL': dict(A=340, B=339, C=338, D=337)}


def amount(value, label, zero=False):
    try:
        n = Decimal(str(value))
    except InvalidOperation as exc:
        raise ValueError(label + ' ต้องเป็นตัวเลข') from exc
    if not n.is_finite() or n < 0 or (not zero and n == 0):
        raise ValueError(label + ' ไม่ถูกต้อง')
    return n


def size(value):
    key = re.sub(r'\s+', '', str(value).lower()).replace('กล.', 'gl').replace('ลิตร', 'l')
    return {'1/4gl': '1/4 GL', '0.25gl': '1/4 GL', '0.9l': '1/4 GL',
            '1gl': '1 GL', '3.5l': '1 GL', '2.5gl': '2.5 GL', '9l': '2.5 GL'}.get(key)


def normalize(raw):
    raw = raw if isinstance(raw, dict) else {}
    value = dict(raw)
    raw_size, std_size = size(raw.get('can_size_raw')), size(raw.get('can_size_standard'))
    # Unsupported explicit sizes (18 L, etc.) cannot be overridden by an AI guess.
    value['can_size'] = (raw_size if raw.get('can_size_raw') else std_size)
    if raw_size and std_size and raw_size != std_size:
        value['can_size'] = None
    base = str(raw.get('base_letter') or '').strip().upper()
    value['base_letter'] = base if base in 'ABCD' and len(base) == 1 else None
    value['color_code'] = str(raw.get('color_code') or '').strip() or None
    return value


def recipe(raw):
    code = str(raw.get('color_code') or '').strip()
    if not code or len(code) > 60 or not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9 ._/-]*', code):
        raise ValueError('รหัสเฉดสีรอยืนยัน')
    can, base = raw.get('can_size'), raw.get('base_letter')
    if can not in BASE_IDS:
        raise ValueError('เลือกขนาดเบส 1/4 กล., 1 กล. หรือ 2.5 กล.')
    if base not in BASE_IDS[can]:
        raise ValueError('เลือกเบส A, B, C หรือ D')
    # Product family must be explicit: these mappings are only Beger Cool.
    series = str(raw.get('product_series') or '').lower().replace(' ', '')
    if not any(k in series for k in ('cool', 'เบเยอร์คูล', 'bc2in1')):
        raise ValueError('ยืนยันรุ่นเบสก่อน: รองรับเบเยอร์คูลตามรายการ SQL ที่กำหนด')
    base_price = amount(raw.get('price_base'), 'ราคาเบส')
    tint_price = amount(raw.get('price_colorant'), 'ราคาแม่สี', zero=True)
    total = amount(raw.get('price_total'), 'ราคาสุทธิ')
    computed = (base_price + tint_price) * Decimal('1.07')
    # Beger displays whole-baht totals (e.g. 662.9613 -> 663.00).
    rounded_baht = computed.quantize(Decimal('1'), rounding=ROUND_HALF_UP)
    if total != rounded_baht and abs(total - computed.quantize(Decimal('.01'))) > Decimal('.01'):
        raise ValueError('ราคาเบส + แม่สี + VAT 7% ไม่ตรงราคาสุทธิ กรุณาตรวจภาพ')
    entries = raw.get('colorants')
    if not isinstance(entries, list) or not entries:
        raise ValueError('สูตรแม่สีรอยืนยัน กรุณากรอกหมายเลขและ ml จากภาพ')
    result = []
    seen = set()
    for entry in entries:
        num = entry.get('number')
        # Extract an explicit numeric prefix, never invent a missing colorant code.
        if num is None:
            code_match = re.fullmatch(r'(\d{1,2})[A-Za-z]{1,3}', str(entry.get('code') or '').strip())
            if code_match:
                num = int(code_match[1])
        if isinstance(num, bool) or str(num) not in {str(i) for i in range(1, 13)}:
            raise ValueError('หมายเลขแม่สีต้องอยู่ระหว่าง 1–12 ห้ามข้ามแม่สีที่อ่านไม่ออก')
        num = int(num)
        match = re.match(r'^(\d+)', str(entry.get('code') or ''))
        if match and int(match.group(1)) != num:
            raise ValueError('รหัสแม่สีกับหมายเลขไม่ตรงกัน')
        if num in seen:
            raise ValueError('แม่สีซ้ำในสูตร กรุณารวมปริมาณและตรวจจากภาพ')
        seen.add(num)
        ml = amount(entry.get('ml'), 'ปริมาณแม่สี')
        if ml > 10000 or ml != ml.quantize(Decimal('.001')):
            raise ValueError('ปริมาณแม่สีผิดช่วงหรือเกินทศนิยม 3 ตำแหน่ง')
        result.append(dict(id=4775+num, name=f'แม่สี{num}', code=str(entry.get('code') or num),
                           ml=float(ml), qty=float(ml/1000)))
    name = (f'สีผสม Beger Cool {code} 1/4 กล.' if can == '1/4 GL' else
            f'สีผสม Beger Cool 2in1 (กึ่งเงา) {code} {can.replace("GL", "กล.")}')
    return dict(color_code=code, can_size=can, prod_name=name, base_id=BASE_IDS[can][base],
                base_letter=base, total_price=float(total.to_integral_value(rounding=ROUND_DOWN)),
                cost_price=float((base_price*Decimal('.7')+tint_price).quantize(Decimal('.01'))),
                recipe_items=sorted(result, key=lambda r:r['id']))


def components(parsed):
    return {parsed['base_id']: Decimal(1), **{r['id']: Decimal(str(r['qty'])) for r in parsed['recipe_items']}}


def compare(parsed, existing, rows):
    old = {}
    for r in rows:
        pid = int(r['child_product_id'])
        old[pid] = old.get(pid, Decimal(0)) + Decimal(str(r['quantity']))
    current = components(parsed)
    price_changed = existing is None or Decimal(str(existing['retailPrice'])) != Decimal(str(parsed['total_price']))
    recipe_changed = existing is None or set(old) != set(current) or any(abs(old[k]-current[k]) > Decimal('.000000001') for k in current if k in old)
    return price_changed, recipe_changed
