import re
import random
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP


def generate_unique_barcode(cur):
    """Auto-generate unique random 8-digit barcode, checking both product and product_barcode."""
    while True:
        code = str(random.randint(10000000, 99999999))
        cur.execute('''SELECT id FROM product WHERE barcode = %s
                       UNION ALL
                       SELECT productId FROM product_barcode WHERE barcode = %s
                       LIMIT 1''', (code, code))
        if not cur.fetchone():
            return code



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


def validate_draft(draft):
    if draft.get('status') != 'PENDING' or draft.get('poId'):
        raise ValueError('บิลนี้ไม่อยู่ในสถานะรออนุมัติ')
    if not str(draft.get('invoiceNo', '')).strip() or not draft.get('supplierId'):
        raise ValueError('ต้องมีเลขที่บิลและซัพพลายเออร์')
    if not draft.get('items'):
        raise ValueError('บิลไม่มีสินค้า')
    total = Decimal(0)
    for index, item in enumerate(draft['items'], 1):
        if item.get('skipped'):
            continue
        qty = number(item.get('qty'), f'จำนวนรายการ {index}', True)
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
            cur.execute('SELECT id FROM purchase_order WHERE supplierId=%s AND documentNo=%s LIMIT 1',
                        (draft['supplierId'], draft['invoiceNo']))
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
                    # Auto-generate unique 8-digit barcode for new product
                    barcode = generate_unique_barcode(cur)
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
                rows.append(dict(id=pid, name=product['name'], barcode=product.get('barcode') or barcode,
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
            credit_days = int(draft.get('creditDays') or draft.get('credit_days') or 0)
            due_date_str = draft.get('dueDate') or draft.get('due_date') or None
            due_date = None
            if due_date_str:
                m = re.search(r'(\d{4})[-/](\d{1,2})[-/](\d{1,2})', str(due_date_str))
                if m:
                    due_date = f"{int(m.group(1)):04d}-{int(m.group(2)):02d}-{int(m.group(3)):02d}"
                else:
                    m2 = re.search(r'(\d{1,2})[-/](\d{1,2})[-/](\d{4})', str(due_date_str))
                    if m2:
                        y = int(m2.group(3))
                        if y > 2400: y -= 543
                        due_date = f"{y:04d}-{int(m2.group(2)):02d}-{int(m2.group(1)):02d}"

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
                (draft['invoiceNo'], draft['supplierId'], draft['grandTotal'], note,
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
    except Exception:
        conn.rollback()
        raise
    finally:
        if locked:
            try:
                with conn.cursor() as cur:
                    cur.execute("SELECT RELEASE_LOCK('jenny_invoice_receiving')")
            except Exception:
                pass
        conn.close()
