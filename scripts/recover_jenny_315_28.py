"""Reviewed draft-only correction from the supplied 315/28 image; no SQL writes."""
import copy


def recover(draft):
    if draft.get('invoiceNo') != '315/28' or draft.get('status') != 'PENDING' or draft.get('poId'):
        raise ValueError('The affected draft is no longer pending')
    old = draft['items']
    expected = ['สังกะสีเรียบ 3 x 8 # 33', 'สังกะสีเรียบ 3 x 6 # 35', 'หลบสำเร็จ',
                'สังกะสีลอน 5 ฟุต', 'สังกะสีลอน 9 ฟุต', 'สังกะสีลอน 12 ฟุต',
                'รวมจำนวนฟุต', "รางน้ำกลาง 6' # 30"]
    if [item.get('name') for item in old] != expected:
        raise ValueError('Draft lines changed; inspect before correcting')
    if draft.get('grandTotal') != 3975 or [i.get('amount') for i in old] != [3100, 1150, 925, 0, 0, 0, 3200, 2800]:
        raise ValueError('Draft amounts changed; inspect before correcting')
    result = copy.deepcopy(draft)
    rows = result['items']
    facts = [(20, 155), (10, 115), (25, 37), (100, 60), (100, 108), (100, 144)]
    for item, (qty, cost) in zip(rows[:6], facts):
        item.update(qty=qty, invoice_qty=qty, quantity_factor=1, cost_price=cost,
                    amount=qty * cost, unit='แผ่น', invoice_unit='แผ่น', is_free=False)
    rows[7].update(qty=20, invoice_qty=20, quantity_factor=1, cost_price=140, amount=2800)
    result['items'] = rows[:6] + rows[7:]
    for item in result['items']:
        for key in ('skipped', 'promo_note', 'review_confirmed', 'review_signature', 'requires_price_review'):
            item.pop(key, None)
        item['match_reason'] = 'image_corrected_requires_confirmation'
    result.update(supplierId=63, supplierName='ปรีชาบัดกรี', subtotal=39175, grandTotal=39175,
                  vat=0, guidedReview=True, reviewFlow=None, totalCount=7,
                  foundCount=sum(bool(i.get('product_id')) for i in result['items']))
    result['reviewIssues'] = ['แก้จากภาพบิลต้นฉบับ: สังกะสีลอนรวม 2,600 ฟุต × 12 = 31,200 บาท; '
                              'แยก 5/9/12 ฟุต อย่างละ 100 แผ่น ยอด 6,000/10,800/14,400 บาท; '
                              'ผู้ใช้ระบุผู้ขายปรีชาบัดกรี กรุณาตรวจยืนยันทั้ง 7 รายการก่อนสร้าง PO']
    result['recoveryNote'] = 'Corrected from user image on 2026-10-19; original source_line retained for audit.'
    # Old generated PDF contains the incorrect OCR, not this corrected draft.
    result['previousPdfUrl'] = result.get('pdfUrl', '')
    result['pdfUrl'] = ''
    assert sum(i['amount'] for i in result['items']) == result['grandTotal']
    return result
