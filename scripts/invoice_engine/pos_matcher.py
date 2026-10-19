import json
import os
import tempfile
import threading
from decimal import Decimal
from .catalog import normalized, unit_key, rank_candidates

SYNONYMS_FILE = '/opt/smartpos_ai/supplier_synonyms.json' if os.path.exists('/opt/smartpos_ai') else 'c:/pos_desktop/scripts/supplier_synonyms.json'
MEMORY_LOCK=threading.RLock()

def get_supplier_synonyms():
    if not os.path.exists(SYNONYMS_FILE):return {}
    with open(SYNONYMS_FILE,encoding='utf-8') as handle:return json.load(handle)

def memory_keys(name, code, unit):
    u = unit_key(unit) if unit else ''
    keys = []
    if code:
        c = normalized(code)
        if u: keys.append(f'code:{c}|unit:{u}')
        keys.append(f'code:{c}')
    if name:
        n = normalized(name)
        if u: keys.append(f'name:{n}|unit:{u}')
        keys.append(f'name:{n}')
    return keys

def save_supplier_learned_mapping(supplier_id,invoice_item_name,pos_product_id,quantity_factor=1,
                                  invoice_unit='',invoice_code=''):
    with MEMORY_LOCK:
        data=get_supplier_synonyms()
        seller=data.setdefault(str(supplier_id),{})
        mapping=dict(product_id=int(pos_product_id),quantity_factor=quantity_factor,
                     source_name=invoice_item_name,source_unit=invoice_unit,
                     source_code=invoice_code,verified=True)
        for key in memory_keys(invoice_item_name,invoice_code,invoice_unit):
            seller[key]=mapping
        fd,path=tempfile.mkstemp(dir=os.path.dirname(SYNONYMS_FILE),suffix='.tmp')
        try:
            with os.fdopen(fd,'w',encoding='utf-8') as handle:json.dump(data,handle,ensure_ascii=False,indent=2)
            os.replace(path,SYNONYMS_FILE)
        finally:
            if os.path.exists(path):os.remove(path)

def match_items_against_pos(items_raw,supplier_profile,db_connection_fn):
    supplier_id=supplier_profile.get('id')
    conn=db_connection_fn()
    try:
        with conn.cursor() as cur:
            cur.execute('''SELECT p.id,p.barcode,p.name,p.costPrice,p.retailPrice,p.stockQuantity,
                p.supplierId,p.unitId,u.name AS unit_name FROM product p
                LEFT JOIN unit u ON u.id=p.unitId WHERE p.isActive=1''')
            products=cur.fetchall()
    finally:conn.close()
    by_id={r['id']:r for r in products}
    learned=get_supplier_synonyms().get(str(supplier_id),{})
    results=[];changes=[];found=0
    for raw in items_raw:
        item=dict(raw);row=None;factor=1;reason='unresolved'
        source = item.get('source_line') or {}
        if not item.get('is_free') and (source.get('amount') is None and not item.get('amount')):
            item['requires_price_review'] = True
        for key in memory_keys(item.get('name',''),item.get('code',''),item.get('unit','')):
            record=learned.get(key)
            if isinstance(record,dict) and record.get('verified'):
                row=by_id.get(record.get('product_id'))
                if row:
                    factor=record.get('quantity_factor',1);reason='confirmed_supplier_mapping';break
        if row is None and item.get('code'):
            code_clean = str(item['code']).strip()
            if len(code_clean) >= 4:
                by_barcode = [r for r in products if r.get('barcode') and str(r['barcode']).strip() == code_clean]
                if len(by_barcode) == 1:
                    row = by_barcode[0]
                    reason = 'exact_barcode'
        if row is None and item.get('code'):
            code_clean = str(item['code']).strip()
            if len(code_clean) >= 3 and not code_clean.isdigit():
                by_code_in_name = [r for r in products if code_clean.lower() in r['name'].lower()
                                   and (r.get('supplierId') == supplier_id or not r.get('supplierId'))]
                if len(by_code_in_name) == 1:
                    row = by_code_in_name[0]
                    reason = 'code_in_name'
        if row is None:
            exact=[r for r in products if normalized(r['name'])==normalized(item.get('name'))
                   and unit_key(r.get('unit_name'))==unit_key(item.get('unit')) and item.get('unit')]
            if len(exact)==1:row=exact[0];reason='exact_name_and_unit'
        candidates=rank_candidates(item,products,supplier_id) if row is None else []
        if row:
            qty=Decimal(str(item['qty']))*Decimal(str(factor))
            if qty<=0:raise ValueError('ตัวคูณหน่วยในความจำไม่ถูกต้อง')
            item.update(invoice_qty=item['qty'],quantity_factor=factor,qty=float(qty),
                        cost_price=float((Decimal(str(item['amount']))/qty).quantize(Decimal('0.0001'))),
                        invoice_unit=item.get('unit',''),unit=row.get('unit_name') or item.get('unit',''))
            found+=1
        elif item.get('is_free') is True:
            item.update(invoice_qty=item.get('qty', 1), quantity_factor=1, qty=float(item.get('qty', 1)),
                        cost_price=0.0, amount=0.0, skipped=True, promo_note='(🎁 ของแถม ไม่ลงสต็อก)')
            reason='free_promo_gift'
            found+=1
        old=float(row['costPrice'] or 0) if row else float(item['cost_price'])
        diff=round(float(item['cost_price'])-old,4)
        if row and abs(diff)>.0001:
            changes.append(dict(name=row['name'],old_cost=old,new_cost=item['cost_price'],diff=diff))
        item.update(product_id=row['id'] if row else None,pos_name=row['name'] if row else item['name'],
                    barcode=row['barcode'] if row else '',old_cost=old,cost_diff=diff,
                    retail_price=float(row['retailPrice'] or 0) if row else 0,
                    current_stock=float(row['stockQuantity'] or 0) if row else 0,
                    match_reason=reason,candidates=candidates)
        results.append(item)
    return results,changes,len(changes),found
