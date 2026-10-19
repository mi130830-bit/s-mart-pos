import re
import hashlib
import json
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP
from datetime import date


def number(value, label, positive=False):
    try:
        result = Decimal(str(value))
    except (InvalidOperation, ValueError):
        raise ValueError(f'{label}: ตัวเลขไม่ถูกต้อง')
    if not result.is_finite() or result < 0 or (positive and result == 0):
        raise ValueError(f'{label}: ตัวเลขไม่ถูกต้อง')
    return result


def money(value):
    return value.quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)


def parse_invoice_date(value):
    parts = re.split(r'[-/]', str(value).strip())
    if len(parts) != 3 or not all(p.isdigit() for p in parts):
        raise ValueError('ระบุวันที่ เช่น 17/10/2569 หรือ 2026-10-17 ค่ะ')
    if len(parts[0]) == 4:
        year, month, day = map(int, parts)
    elif len(parts[2]) == 4:
        day, month, year = map(int, parts)
    else:
        raise ValueError('กรุณาระบุปี 4 หลักค่ะ')
    if year >= 2400:
        year -= 543
    try:
        result = date(year, month, day)
        if year < 1000:
            raise ValueError()
        return result.isoformat()
    except ValueError as exc:
        raise ValueError('วันที่ไม่มีอยู่จริง กรุณาตรวจวัน เดือน และปีค่ะ') from exc


def payment_terms(draft):
    days = number(draft.get('creditDays', draft.get('credit_days')) or 0, 'วันเครดิต')
    if days != days.to_integral_value() or days > 2147483647:
        raise ValueError('วันเครดิตต้องเป็นจำนวนเต็มที่ไม่ติดลบค่ะ')
    raw = draft.get('dueDate', draft.get('due_date'))
    due = parse_invoice_date(raw) if raw is not None and str(raw).strip() else None
    return int(days), due


def stock_quantity(value):
    qty = number(value, 'จำนวนสินค้า', True)
    if qty != qty.quantize(Decimal('0.01')):
        raise ValueError('จำนวนหน่วยรับเข้าเกิน 2 ตำแหน่ง กรุณาตรวจจำนวนและตัวคูณหน่วย เจนนี่จะไม่ปัดเองค่ะ')
    return qty


def review_signature(item):
    """Invalidate confirmation if another handler changes a reviewed line."""
    fields = ('name', 'product_id', 'pos_name', 'new_product', 'qty', 'cost_price',
              'requires_price_review', 'amount', 'invoice_qty', 'quantity_factor', 'unit', 'retail_price')
    payload = {key: item.get(key) for key in fields}
    return hashlib.sha256(json.dumps(payload, sort_keys=True, ensure_ascii=False).encode()).hexdigest()


def is_reviewed(item):
    return item.get('review_confirmed') and item.get('review_signature') == review_signature(item)


def validate_draft(draft):
    if draft.get('status') != 'PENDING' or draft.get('poId'):
        raise ValueError('บิลนี้ไม่อยู่ในสถานะรออนุมัติ')
    if not str(draft.get('invoiceNo', '')).strip() or not draft.get('supplierId'):
        raise ValueError('ต้องมีเลขที่บิลและซัพพลายเออร์')
    if not any(not item.get('skipped') for item in draft.get('items', [])):
        raise ValueError('บิลไม่มีสินค้า')
    payment_terms(draft)
    if len(str(draft['invoiceNo']).strip()) > 100:
        raise ValueError('เลขที่บิลต้องไม่เกิน 100 ตัวอักษรค่ะ')
    total = Decimal(0)
    for index, item in enumerate(draft['items'], 1):
        if item.get('skipped'):
            continue
        if draft.get('guidedReview') and not is_reviewed(item):
            raise ValueError(f'รายการ {index}: กรุณาตรวจและยืนยันรายการก่อน')
        if item.get('requires_price_review'):
            raise ValueError(f'รายการ {index}: ยังไม่มียอดเงินที่ยืนยัน กรุณาแก้ยอดรายการจากบิล')
        qty = stock_quantity(item.get('qty'))
        cost = number(item.get('cost_price'), f'ทุนรายการ {index}')
        amount = number(item.get('amount'), f'ยอดรายการ {index}')
        if money(qty * cost) != money(amount):
            raise ValueError(f'รายการ {index}: จำนวน × ทุนไม่ตรงยอดบิล')
        if qty != qty.quantize(Decimal('0.0001')) or cost != cost.quantize(Decimal('0.0001')):
            raise ValueError(f'รายการ {index}: จำนวน/ทุนเกินทศนิยม 4 ตำแหน่ง')
        if not item.get('product_id') and not item.get('new_product'):
            raise ValueError(f'รายการ {index}: เลือกสินค้าเดิมหรือเตรียมสินค้าใหม่ก่อน')
        total += money(amount)
    if money(total + number(draft.get('vat', 0), 'VAT')) != money(number(draft.get('grandTotal'), 'ยอดรวม')):
        raise ValueError('ยอดรายการรวม VAT ไม่ตรงยอดสุทธิ กรุณาตรวจบิล')
    if number(draft.get('vat', 0), 'VAT') > 0 and money(total * Decimal('0.07')) != money(number(draft['vat'], 'VAT')):
        raise ValueError('VAT ไม่ตรงการคำนวณ 7% ของ POS กรุณาตรวจบิล')


def create_receiving(draft, connection_fn):
    """Create zero-stock products and ORDERED PO atomically; never receive stock."""
    validate_draft(draft)
    conn = connection_fn()
    if conn is None:
        raise ValueError('เชื่อมฐานข้อมูลไม่ได้')
    locked = False
    try:
        with conn.cursor() as cur:
            # Serialize this service's duplicate checks across processes.
            cur.execute("SELECT GET_LOCK('jenny_invoice_receiving', 10) AS acquired")
            locked = cur.fetchone()['acquired'] == 1
            if not locked:
                raise ValueError('มีบิลกำลังบันทึก กรุณาลองอีกครั้ง')
            conn.begin()
            cur.execute('SELECT id FROM supplier WHERE id=%s', (draft['supplierId'],))
            if not cur.fetchone():
                raise ValueError('ไม่พบซัพพลายเออร์')
            cur.execute('SELECT id FROM purchase_order WHERE supplierId=%s AND TRIM(documentNo)=%s LIMIT 1',
                        (draft['supplierId'], draft['invoiceNo'].strip()))
            if cur.fetchone():
                raise ValueError('เลขที่บิลนี้มีใน POS แล้ว กรุณาตรวจใบเดิม')
            rows = []
            skipped_notes = []
            for item in draft['items']:
                if item.get('skipped'):
                    skipped_notes.append(f"{item.get('name')} {item.get('qty', 0):g} {item.get('unit', '')}".strip())
                    continue
                pid = item.get('product_id')
                spec = item.get('new_product')
                if not pid:
                    if not spec or not spec.get('confirmed'):
                        raise ValueError('สินค้าใหม่ยังไม่ได้ยืนยันรายละเอียด')
                    name = str(spec.get('name', '')).strip()
                    if not name or len(name) > 191:
                        raise ValueError('ชื่อสินค้าใหม่ไม่ถูกต้อง')
                    retail = number(spec.get('retail_price'), 'ราคาขาย', True)
                    cur.execute('SELECT id FROM product WHERE name=%s LIMIT 1', (name,))
                    if cur.fetchone():
                        raise ValueError(f'มีชื่อสินค้า {name} อยู่แล้ว ให้เลือกสินค้าเดิม')
                    for table, key in [('unit', 'unit_id'), ('product_type', 'product_type')]:
                        cur.execute(f'SELECT id FROM {table} WHERE id=%s', (spec.get(key),))
                        if not cur.fetchone():
                            raise ValueError('ไม่พบหน่วยหรือหมวดสินค้า')
                    # The physical manufacturer's barcode is entered later in POS.
                    barcode = None
                    cur.execute('''INSERT INTO product
                        (barcode,name,productType,unitId,supplierId,costPrice,averageCostPrice,
                         retailPrice,stockQuantity,trackStock,isActive,notes)
                        VALUES (%s,%s,%s,%s,%s,0,0,%s,0,1,1,%s)''',
                        (barcode, name, spec['product_type'], spec['unit_id'], draft['supplierId'],
                         money(retail), 'สร้างโดยเจนนี่จากบิล ' + draft['invoiceNo']))
                    pid = cur.lastrowid
                cur.execute('SELECT id,name,barcode,retailPrice FROM product WHERE id=%s AND isActive=1 FOR UPDATE', (pid,))
                product = cur.fetchone()
                if not product:
                    raise ValueError('สินค้าที่เลือกถูกลบหรือปิดใช้งาน')
                rows.append(dict(id=pid, name=product['name'], barcode=product.get('barcode'),
                                 qty=item['qty'], cost=item['cost_price'], total=item['amount'],
                                 retail=float(product['retailPrice']), new=bool(spec and not item.get('product_id'))))
            item_product_ids = [row['id'] for row in rows]
            grouped = {}
            for row in rows:
                if row['id'] not in grouped:
                    grouped[row['id']] = dict(row)
                else:
                    combined = grouped[row['id']]
                    qty = number(combined['qty'], 'จำนวน') + number(row['qty'], 'จำนวน')
                    total = number(combined['total'], 'ยอด') + number(row['total'], 'ยอด')
                    cost = (total / qty).quantize(Decimal('0.0001'))
                    if money(qty * cost) != money(total):
                        raise ValueError('รวมสินค้าเดิมหลายบรรทัดแล้วทุนไม่ตรงยอด กรุณาตรวจบิล')
                    combined.update(qty=float(qty), total=float(total), cost=float(cost))
            rows = list(grouped.values())
            credit_days, due_date = payment_terms(draft)

            review_note = (' | ข้อสังเกต AI: ' + '; '.join(draft['reviewIssues'])) if draft.get('reviewIssues') else ''
            gift_note = (' | ของแถม: ' + '; '.join(skipped_notes)) if skipped_notes else ''
            note = ('สร้างจากรูปถ่ายบิลโดย AI Assistant | รอตรวจรับ | Ref: ' + str(draft.get('orderRef', ''))
                    + ' | วันที่บิล: ' + str(draft.get('invoiceDate', ''))
                    + ' | เครดิต: ' + str(credit_days) + ' วัน'
                    + ' | ครบกำหนด: ' + str(due_date or '-')
                    + review_note
                    + gift_note
                    + ' | PDF: ' + str(draft.get('pdfUrl', '')))
            cur.execute('''INSERT INTO purchase_order
                (documentNo,supplierId,branchId,totalAmount,status,userId,note,vatType,creditDays,dueDate,isPaid,createdAt)
                VALUES (%s,%s,1,%s,'ORDERED',1,%s,%s,%s,%s,0,NOW())''',
                (draft['invoiceNo'].strip(), draft['supplierId'], draft['grandTotal'], note,
                 1 if number(draft.get('vat', 0), 'VAT') > 0 else 2,
                 credit_days, due_date))
            po_id = cur.lastrowid
            for row in rows:
                cur.execute('''INSERT INTO purchase_order_item
                    (poId,productId,productName,quantity,costPrice,total,receivedQuantity,retailPrice)
                    VALUES (%s,%s,%s,%s,%s,%s,0,%s)''',
                    (po_id,row['id'],row['name'],row['qty'],row['cost'],row['total'],row['retail']))
            conn.commit()
            return {'success': True, 'po_id': po_id, 'created_items': rows, 'item_product_ids': item_product_ids, 'draft': draft}
    except Exception as exc:
        conn.rollback()
        if getattr(exc, 'args', ()) and exc.args[0] == 1062 and 'po_document_guard' in str(exc):
            raise ValueError('เลขที่บิลนี้มีใน POS แล้ว กรุณาตรวจใบเดิม') from exc
        raise
    finally:
        if locked:
            try:
                with conn.cursor() as cur:
                    cur.execute("SELECT RELEASE_LOCK('jenny_invoice_receiving')")
            except Exception:
                pass
        conn.close()
