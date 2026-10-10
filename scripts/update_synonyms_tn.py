import json

path = '/opt/smartpos_ai/supplier_synonyms.json'
with open(path, 'r', encoding='utf-8') as f:
    data = json.load(f)

seller = data.setdefault('14', {})

# 1. Product 5052: ลวดขาวเส้นใหญ่ กก. (ลวดสังกะสี # 12)
mapping_5052 = {
    'product_id': 5052,
    'quantity_factor': 1,
    'source_name': 'ลวดสังกะสี # 12 จีน (เคลือบเขียว, ขดละ 50กก)',
    'source_unit': 'กก.',
    'source_code': '',
    'verified': True
}

keys_5052 = [
    'name:ลวดสงกะส12จนเคลอบเขยวขดละ50กก',
    'name:ลวดสงกะส12จนเคลอบเขยวขดละ50กก|unit:กโลกรม',
    'name:ลวดสงกะส12จนเคลอบเขยวขดละ50กกขด',
    'name:ลวดสงกะส12จนเคลอบเขยวขดละ50กกขด|unit:กโลกรม',
    'name:ลวดสงกะส12จนขดละ50กก',
    'name:ลวดสงกะส12จนขดละ50กก|unit:กโลกรม',
    'name:ลวดสงกะส12จน',
    'name:ลวดสงกะส12จน|unit:กโลกรม',
    'name:ลวดสงกะส12',
    'name:ลวดสงกะส12|unit:กโลกรม',
    'name:ลวด12',
    'name:ลวด12|unit:กโลกรม',
    'name:ลวดเบอร12',
    'name:ลวดขาวใหญ',
    'name:ลวดขาวใหญ|unit:กโลกรม',
    'name:ลวดขาวเสนใหญกก',
    'name:ลวดขาวเสนใหญกก|unit:กโลกรม',
    # OCR variants (จีน -> ชิ้น, ขดสีเขียว)
    'name:ลวดสงกะส12ชนขดสเขยวขดละ50กก',
    'name:ลวดสงกะส12ชนขดสเขยวขดละ50กก|unit:กโลกรม',
    'name:ลวดสงกะส12ชนขดละ50กก',
    'name:ลวดสงกะส12ชน',
    'ลวดสังกะสี # 12 จีน (เคลือบเขียว, ขดละ 50กก)',
    'ลวดสังกะสี # 12 จีน (เคลือบเขียว, ขดละ 50กก) ( ขด )',
    'ลวดสังกะสี# 12 ชิ้น (ขดสีเขียว, ขดละ 50กก)',
    'ลวดสังกะสี # 12',
    'ลวด #12',
    'ลวดขาวใหญ่'
]

for k in keys_5052:
    if k.startswith('name:'):
        seller[k] = mapping_5052
    else:
        seller[k] = 5052

# 2. Product 4733: ลวดขาวเล็ก (กก.) (ลวดสังกะสี # 18)
mapping_4733 = {
    'product_id': 4733,
    'quantity_factor': 1,
    'source_name': 'ลวดสังกะสี # 18 จีน (ขดละ 25กก)',
    'source_unit': 'กก.',
    'source_code': '',
    'verified': True
}

keys_4733 = [
    'name:ลวดสงกะส18จนขดละ25กก',
    'name:ลวดสงกะส18จนขดละ25กก|unit:กโลกรม',
    'name:ลวดสงกะส18จน',
    'name:ลวดสงกะส18จน|unit:กโลกรม',
    'name:ลวดสงกะส18',
    'name:ลวดสงกะส18|unit:กโลกรม',
    'name:ลวด18',
    'name:ลวด18|unit:กโลกรม',
    'name:ลวดเบอร18',
    'name:ลวดขาวเลก',
    'name:ลวดขาวเลกกก',
    # OCR variants
    'name:ลวดสงกะส18ชนขดละ25กก',
    'name:ลวดสงกะส18ชนขดละ25กก|unit:กโลกรม',
    'name:ลวดสงกะส18ชน',
    'ลวดสังกะสี # 18 จีน (ขดละ 25กก)',
    'ลวดสังกะสี# 18 ชิ้น (ขดละ 25กก)',
    'ลวดสังกะสี # 18',
    'ลวด #18',
    'ลวดขาวเล็ก'
]

for k in keys_4733:
    if k.startswith('name:'):
        seller[k] = mapping_4733
    else:
        seller[k] = 4733

# 3. Product 6144: ตะปู3*10 18กก. 1ลัง
mapping_6144 = {
    'product_id': 6144,
    'quantity_factor': 1,
    'source_name': 'ตะปูตอกไม้ 3 x 10 ตราหมี',
    'source_unit': 'ลัง',
    'source_code': '',
    'verified': True
}

keys_6144 = [
    'name:ตะปตอกไม3x10ตราหม',
    'name:ตะปตอกไม3x10ตราหม|unit:ลง',
    'name:ตะปตอกไม310ตราหม',
    'name:ตะปตอกไม310ตราหม|unit:ลง',
    'name:ตะปตอกไม3x10',
    'name:ตะปตอกไม3x10|unit:ลง',
    'name:ตะปตอกไม310',
    'name:ตะปตอกไม310|unit:ลง',
    'name:ตะป3x10ตราหม',
    'name:ตะป3x10ตราหม|unit:ลง',
    'name:ตะป310ตราหม',
    'name:ตะป310ตราหม|unit:ลง',
    'name:ตะป3x10',
    'name:ตะป3x10|unit:ลง',
    'name:ตะป310',
    'name:ตะป310|unit:ลง',
    'ตะปูตอกไม้ 3 x 10 ตราหมี',
    'ตะปูตอกไม้ 3x10 ตราหมี',
    'ตะปู 3x10 ตราหมี',
    'ตะปู3*10 ตราหมี',
    'ตะปู3*10'
]

for k in keys_6144:
    if k.startswith('name:'):
        seller[k] = mapping_6144
    else:
        seller[k] = 6144

with open(path, 'w', encoding='utf-8') as f:
    json.dump(data, f, ensure_ascii=False, indent=2)

print('Updated synonyms for TN (14) successfully! Keys count in 14:', len(seller))
