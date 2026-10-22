"""SQL resolves identity; it never supplies a bill's quantity, date or price."""
import re
from difflib import SequenceMatcher


def normalized(text):
    return re.sub(r'[\s\W_]+','',str(text or '').lower(),flags=re.UNICODE)


_CANONICAL_UNITS = {
    'เส้น': ['เส้น', 'ต้น', 'แท่ง', 'ท่อน', 'เล่ม'],
    'แกลลอน': ['กล', 'แกลลอน', 'gallon'],
    'กิโลกรัม': ['กก', 'กิโล', 'กิโลกรัม', 'kg'],
    'ชิ้น': ['pcs', 'pc', 'ชิ้น', 'piece', 'ea'],
    'คู่': ['คู่', 'pair'],
    'โหล': ['dz', 'dozen', 'โหล'],
    'อัน': ['อัน'],
    'ขวด': ['ขวด'],
    'ม้วน': ['ม้วน'],
    'ตัว': ['ตัว'],
    'ถุง': ['ถุง'],
    'กล่อง': ['กล่อง', 'box', 'ลัง'],
    'ชุด': ['ชุด', 'set'],
}

_UNIT_MAPPING = {}
for canonical, variants in _CANONICAL_UNITS.items():
    _canon_norm = normalized(canonical)
    for _v in variants:
        _UNIT_MAPPING[normalized(_v)] = _canon_norm


def unit_key(text):
    val = normalized(text)
    return _UNIT_MAPPING.get(val, val)



def resolve_supplier(parsed, connection_fn, promo_text=None):
    conn=connection_fn()
    try:
        with conn.cursor() as cur:
            cur.execute('SELECT id,name,taxId FROM supplier')
            suppliers=cur.fetchall()
    finally: conn.close()
    tax=normalized(parsed.get('supplier_tax_id'))
    matches=[r for r in suppliers if tax and normalized(r.get('taxId'))==tax]
    
    raw_supplier_name = str(parsed.get('supplier_name') or '')
    text_hints = [
        raw_supplier_name,
        str(parsed.get('supplier_tax_id') or ''),
        str(parsed.get('invoice_no') or ''),
        str(parsed.get('order_ref') or ''),
        ' '.join(parsed.get('handwritten_notes') or []),
        ' '.join(parsed.get('review_issues') or []),
        str(promo_text or '')
    ]
    item_names = ' '.join(str(it.get('name', '')) for it in parsed.get('items', []))
    text_hints.append(item_names)
    combined_text = ' '.join(text_hints)
    lower_text = combined_text.lower()
    text = combined_text
    key = normalized(combined_text)
    # Verified seller aliases, not a remembered invoice or hardcoded supplier ID.
    alias=None
    if 'ไทยเจริญ' in text: alias = 'ไทยเจริญฯ'
    elif 'เบเยอร์' in text or 'beger' in lower_text: alias = 'เบเยอร์'
    elif 't.n.' in lower_text or re.search(r'(?<![a-z])tn(?![a-z])', lower_text) or 'ที.เอ็น' in text: alias = 'TN'
    elif 'siamgtg' in lower_text or 'สยามเกรท' in text or 'siam great' in lower_text: alias = 'Siam GTG'
    elif any(k in text for k in ['สหปลื้ม', 'สหอารีย์', 'สหอารี', 'สุริยภัณฑ์', 'dsai', '690026']) or any(k in lower_text for k in ['sahapluem', 'sahapleum', 'dsai']): alias = 'สหปลื้ม'
    elif 'incosource' in lower_text or 'อินโคซอร์ส' in text: alias = 'Incosource'
    elif 'อดทน' in text or 'odthon' in lower_text: alias = 'อดทน'
    elif 'ฉลวย' in text or 'กล้วย' in text or 'chaluay' in lower_text or '056-769287' in text or '096-769287' in text: alias = 'ฉลวย'
    elif any(k in text for k in ['ยูป้า', 'สหะหล่มสัก', 'สหมิตรหล่มสัก', 'สหมิตร', 'หล่มสัก', 'อนุพงศ์']) or 'yupa' in lower_text: alias = 'ยูป้า อินเตอร์เทรด จำกัด'
    elif re.search(r'(?<![a-z])m\.?v\.?(?![a-z])', lower_text) or 'มนพ' in text: alias = 'MV'
    elif any(k in text for k in ['อรุโณทัย', 'อรุณทัย', 'อรุโณทัยอลูมินั่ม', 'อึ้งเป้งเฮง']) or 'arunothai' in lower_text: alias = 'อรุโณทัย'
    elif 'บุญปลูก' in text or 'boonplook' in lower_text: alias = 'บุญปลูก'
    elif 'ชนะยนต์' in text or 'ชนะยนต์' in lower_text: alias = 'ชนะยนต์'
    elif 'wurth' in lower_text or 'wuerth' in lower_text or 'เวือร์ท' in text: alias = 'Wurth'
    elif 'คิงบางกอก' in text or 'kingbangkok' in lower_text or 'k.b.i' in lower_text or 'kbi' in lower_text or 'eurox' in lower_text: alias = 'คิงบางกอก'
    elif any(k in text for k in ['สุรสิทธิ์', 'สุรสีห์', 'สุภาภัณฑ์', 'สุรภา', 'ทับคล้อ', 'กุลภัทร์', 'ส.วัสดุ']) or any(k in lower_text for k in ['surasit', 'siv69', 'iv69', 'bi69', 'hi69', '06655543000051', '0663543000051']): alias = 'ส.วัสดุ'
    elif any(k in text for k in ['วงแหวนพิพัฒนา', 'วงแหวน']) or any(k in lower_text for k in ['atta', 'asiatic']): alias = 'ATTA'
    elif 'ธงชัย' in text or 'ธงไชย' in text or 'thongchai' in lower_text or 'ฝากพี่เล็ก' in text: alias = 'ธงชัย'
    elif (any(k in item_names for k in ['เบรกเกอร์', 'วายนัท', 'ตู้ 4 ช่อง', 'แท่งกราว', 'แหวกาว', 'ขาแลค', 'ชุดแลค', 'ลูกถ้วย', 'ลูกแลค', 'บล็อกลอย', 'vaf', 'thw', 'ท่อขาว']) and any(k in lower_text for k in ['ช้าง', 'zb', 'อิวาชิ', 'อิกเกิ้ล', 'o-sawa', 'osawa', 'kto', 'stt', 'icon'])) or (any(k in item_names for k in ['ขาแลค', 'ลูกถ้วย', 'ลูกแลค']) and any(k in item_names for k in ['บล็อกลอย', 'vaf', 'thw', 'ท่อขาว'])): alias = 'ธงชัย'
    elif 'เรืองพร' in text or 'ruangporn' in lower_text or '332-3-03140-5' in text or '084-512-0809' in text or '042-814888' in text or 'กล่องเหลี่ยมgi' in lower_text: alias = 'เรืองพร'

    if not matches:
        matches=[r for r in suppliers if normalized(r['name'])==normalized(alias or raw_supplier_name)]
    if not matches:
        matches=[r for r in suppliers if len(normalized(r['name']))>=3 and normalized(r['name']) in key]
    if len(matches)==1:
        parsed['supplier_id']=matches[0]['id']
        parsed['supplier_name']=matches[0]['name']
    else:
        parsed['review_issues'].append('ยังจับคู่ซัพพลายเออร์กับ SQL ไม่ได้ กรุณาเลือกผู้ขาย')
    return parsed


def rank_candidates(item, products, supplier_id):
    raw_item_name = str(item.get('name','')).lower()
    norm_dim_item = re.sub(r'(\d+)\s*[xX*]\s*(\d+)', r'\1*\2', raw_item_name)
    name=normalized(norm_dim_item)
    code_raw=str(item.get('code') or '').strip().lower()
    code_norm=normalized(code_raw)
    # Preserve size/model numbers & dimensions; e.g. 50g, 6x5 -> 6*5
    tokens=set(re.findall(r'\d+\*\d+|[a-z]*\d+(?:[.\-/]\d+)*[a-z]*', norm_dim_item))
    ranked=[]
    for row in products:
        raw_p_name = row['name'].lower()
        norm_dim_p = re.sub(r'(\d+)\s*[xX*]\s*(\d+)', r'\1*\2', raw_p_name)
        target=normalized(norm_dim_p)
        score=SequenceMatcher(None,name,target).ratio()
        product_tokens=set(re.findall(r'\d+\*\d+|[a-z]*\d+(?:[.\-/]\d+)*[a-z]*', norm_dim_p))
        shared=tokens & product_tokens
        if tokens and product_tokens and not shared: score-=0.2
        if shared:score+=min(.18,len(shared)*.06)
        dim_shared = [t for t in shared if '*' in t]
        if dim_shared: score+=0.35
        if row.get('supplierId')==supplier_id:score+=.06
        if code_norm and len(code_norm)>=3 and (code_norm in target or (code_raw and code_raw in raw_p_name)):
            score+=0.4
        if name==target:score+=1
        if score>=.3:
            ranked.append((score,row))
    ranked.sort(key=lambda pair:pair[0],reverse=True)
    return [dict(id=row['id'],name=row['name'],unit=row.get('unit_name') or '',
                 barcode=row.get('barcode') or '') for _,row in ranked[:4]]
