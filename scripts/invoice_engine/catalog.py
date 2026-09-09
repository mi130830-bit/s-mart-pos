"""SQL resolves identity; it never supplies a bill's quantity, date or price."""
import re
from difflib import SequenceMatcher


def normalized(text):
    return re.sub(r'[\s\W_]+','',str(text or '').lower(),flags=re.UNICODE)


def unit_key(text):
    value=normalized(text)
    return {'เส้น':'เส้น','อัน':'อัน','ขวด':'ขวด','ม้วน':'ม้วน','กล':'แกลลอน',
            'กก':'กิโลกรัม','กิโล':'กิโลกรัม','pcs':'ชิ้น','pc':'ชิ้น','คู่':'คู่',
            'dz':'โหล','dozen':'โหล'}.get(value,value)


def resolve_supplier(parsed, connection_fn):
    conn=connection_fn()
    try:
        with conn.cursor() as cur:
            cur.execute('SELECT id,name,taxId FROM supplier')
            suppliers=cur.fetchall()
    finally: conn.close()
    tax=normalized(parsed.get('supplier_tax_id'))
    matches=[r for r in suppliers if tax and normalized(r.get('taxId'))==tax]
    text=parsed.get('supplier_name','')
    key=normalized(text)
    # Verified seller aliases, not a remembered invoice or hardcoded supplier ID.
    alias=None
    if 'ไทยเจริญ' in key:alias='ไทยเจริญฯ'
    elif 'เบเยอร์' in key or 'beger' in key:alias='เบเยอร์'
    elif re.search(r'(?<![a-z])tn(?![a-z])',text.lower()):alias='TN'
    if not matches:
        matches=[r for r in suppliers if normalized(r['name'])==normalized(alias or text)]
    if not matches:
        matches=[r for r in suppliers if len(normalized(r['name']))>=3 and normalized(r['name']) in key]
    if len(matches)==1:
        parsed['supplier_id']=matches[0]['id']
        parsed['supplier_name']=matches[0]['name']
    else:
        parsed['review_issues'].append('ยังจับคู่ซัพพลายเออร์กับ SQL ไม่ได้ กรุณาเลือกผู้ขาย')
    return parsed


def rank_candidates(item, products, supplier_id):
    name=normalized(item.get('name'))
    # Preserve size/model numbers; e.g. 50g must not silently become 500g.
    tokens=set(re.findall(r'[a-z]*\d+(?:[.\-/]\d+)*[a-z]*',str(item.get('name','')).lower()))
    ranked=[]
    for row in products:
        target=normalized(row['name'])
        score=SequenceMatcher(None,name,target).ratio()
        product_tokens=set(re.findall(r'[a-z]*\d+(?:[.\-/]\d+)*[a-z]*',row['name'].lower()))
        shared=tokens & product_tokens
        if tokens and product_tokens and not shared: score-=0.2
        if shared:score+=min(.18,len(shared)*.06)
        if row.get('supplierId')==supplier_id:score+=.06
        if name==target:score+=1
        if score>=.3:
            ranked.append((score,row))
    ranked.sort(key=lambda pair:pair[0],reverse=True)
    return [dict(id=row['id'],name=row['name'],unit=row.get('unit_name') or '',
                 barcode=row.get('barcode') or '') for _,row in ranked[:4]]
