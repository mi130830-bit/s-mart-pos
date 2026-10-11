"""Fetch schema metadata only, cache briefly, and select relevant examples."""
import threading
import time

_cache = (0, {})
_lock = threading.Lock()


def live_schema():
    global _cache
    from core.config import get_db_connection
    with _lock:
        if time.monotonic() - _cache[0] < 300 and _cache[1]:
            return _cache[1]
        conn = get_db_connection()
        if not conn:
            raise RuntimeError('Schema connection unavailable')
        try:
            with conn.cursor() as cursor:
                cursor.execute('SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA=DATABASE() ORDER BY TABLE_NAME, ORDINAL_POSITION')
                tables = {}
                for row in cursor.fetchall():
                    tables.setdefault(row['TABLE_NAME'], []).append((row['COLUMN_NAME'], row['DATA_TYPE']))
            _cache = (time.monotonic(), tables)
            return tables
        finally:
            conn.close()


def select_relevant_schema_and_examples(question, knowledge):
    tables = live_schema()
    domains = knowledge.get('schema_domains', {})
    known = {name for domain in domains.values() for name in domain.get('tables', {})}
    known |= {'product', 'order', 'orderitem', 'customer', 'purchase_order', 'purchase_order_item', 'supplier', 'expense', 'attendance_log', 'employee_profile', 'leave_request', 'delivery_history', 'fuel_prices'}
    relevant = set()
    routes = [
        (['ยอดขาย', 'จำนวนบิล', 'กำไร', 'ขายดี', 'ขายได้'], {'order', 'orderitem', 'product', 'customer'}),
        (['ลูกหนี้', 'ยอดหนี้', 'ลูกค้า', 'ค้างชำระ'], {'customer', 'order', 'debt_payment'}),
        (['สต็อก', 'สินค้า', 'ราคา', 'ต้นทุน'], {'product', 'supplier', 'purchase_order', 'purchase_order_item'}),
        (['เจ้าหนี้', 'ซัพพลาย', 'ค้างจ่าย', 'ใบสั่งซื้อ'], {'supplier', 'purchase_order', 'purchase_order_item'}),
        (['พนักงาน', 'เข้างาน', 'วันลา', 'เงินเดือน'], {'employee_profile', 'attendance_log', 'leave_request', 'special_holiday'}),
        (['ค่าใช้จ่าย', 'รายจ่าย'], {'expense'}),
        (['รอบวิ่ง', 'ส่งของ', 'คนขับ'], {'delivery_history', 'employee_profile'}),
    ]
    for words, names in routes:
        if any(word in question for word in words):
            relevant.update(names)
    if relevant:
        known = relevant
    if any(w in question for w in ['ยอดขาย', 'จำนวนบิล']) and not any(w in question for w in ['สินค้า', 'ปูน', 'ลูกค้า', 'กำไร', 'ขายดี']):
        known = {'order'}
    elif any(w in question for w in ['ลูกหนี้', 'ยอดหนี้', 'ลูกค้าคนใด', 'ลูกค้าคนไหน']) and not any(w in question for w in ['บิล', 'ชำระ', 'เดือน', 'ปี']):
        known = {'customer'}
    preferred = {
        'order': {'id', 'customerId', 'createdAt', 'grandTotal', 'status', 'paymentMethod', 'paymentStatus', 'paidAmount', 'remainingAmount', 'discount', 'vatAmount'},
        'orderitem': {'id', 'orderId', 'productId', 'productName', 'quantity', 'price', 'unitPrice', 'costPrice', 'total'},
        'customer': {'id', 'firstName', 'lastName', 'phone', 'currentDebt', 'isDeleted', 'totalSpending', 'memberCode'},
        'product': {'id', 'name', 'retailPrice', 'costPrice', 'averageCostPrice', 'stockQuantity', 'reorderPoint', 'supplierId', 'isActive', 'deletedAt', 'unit'},
    }
    lines = ['Actual MySQL schema (use these exact columns; do not invent names):']
    for name in sorted(known):
        if name in tables:
            columns = tables[name]
            if name in preferred and not any(w in question for w in ['ที่อยู่', 'แต้ม', 'วันเกิด', 'ภาษี']):
                columns = [(c, t) for c, t in columns if c in preferred[name]]
            lines.append(f"`{name}`: " + ', '.join(c for c, _ in columns))
    keywords = ['ยอดขาย', 'กำไร', 'ต้นทุน', 'ลูกหนี้', 'เจ้าหนี้', 'ลูกค้า', 'สินค้า', 'สต็อก', 'ราคา', 'พนักงาน', 'ลา', 'ส่งของ', 'รถ', 'ค่าใช้จ่าย', 'เงินสด', 'ใบสั่งซื้อ']
    examples = []
    for example in knowledge.get('golden_sql_examples', []):
        text = str(example.get('example_question', '')) + ' ' + str(example.get('intent', ''))
        score = sum(k in question and k in text for k in keywords)
        if score and example.get('sql'):
            examples.append((score, example))
    examples.sort(key=lambda pair: pair[0], reverse=True)
    selected = '\n'.join(f"Q: {e.get('example_question', '')}\nSQL: {e['sql']}" for _, e in examples[:1] if len(e['sql']) < 600)
    return '\n'.join(lines), selected
