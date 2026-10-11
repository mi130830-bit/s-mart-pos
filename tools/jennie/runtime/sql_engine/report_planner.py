"""Explicit, deterministic plans for common financial questions and dates."""
from datetime import date, timedelta
import re

MONTHS = ['มกราคม', 'กุมภาพันธ์', 'มีนาคม', 'เมษายน', 'พฤษภาคม', 'มิถุนายน',
          'กรกฎาคม', 'สิงหาคม', 'กันยายน', 'ตุลาคม', 'พฤศจิกายน', 'ธันวาคม']


def resolve_period_follow_up(text, previous):
    periods = ['เดือนที่แล้ว', 'เดือนก่อน', 'เดือนนี้', 'ปีที่แล้ว', 'ปีก่อน', 'ปีนี้', 'เมื่อวาน', 'วันนี้']
    match = re.fullmatch(r'(?:แล้ว|และ|ส่วน)\s*(' + '|'.join(periods) + r')\s*(?:ล่ะ|ละ|ครับ|ค่ะ|呢|\?)?', text.strip())
    if not match or not previous:
        return None
    clean = previous
    for period in periods:
        clean = clean.replace(period, '')
    if clean.strip() not in ['ยอดขาย', 'ยอดรายจ่าย', 'ยอดค่าใช้จ่าย']:
        return None
    return clean.strip() + match.group(1)


def period_bounds(text, today=None):
    today = today or date.today()
    years = re.findall(r'(?<!\d)(20\d{2}|25\d{2}|26\d{2})(?!\d)', text)
    year = int(years[-1]) if years else today.year
    if year >= 2400:
        year -= 543
    if not 2000 <= year <= 2199:
        return None
    month = next((i + 1 for i, name in enumerate(MONTHS) if name in text), None)
    if month:
        start = date(year, month, 1)
        return start, date(year + (month == 12), month % 12 + 1, 1)
    if 'เมื่อวาน' in text:
        return today - timedelta(days=1), today
    if 'วันนี้' in text:
        return today, today + timedelta(days=1)
    if 'เดือนก่อน' in text or 'เดือนที่แล้ว' in text:
        end = today.replace(day=1)
        return (end - timedelta(days=1)).replace(day=1), end
    if 'เดือนนี้' in text:
        return today.replace(day=1), date(today.year + (today.month == 12), today.month % 12 + 1, 1)
    if 'ปีที่แล้ว' in text or 'ปีก่อน' in text:
        return date(today.year-1, 1, 1), date(today.year, 1, 1)
    if 'ปีนี้' in text or (years and ('ปี' in text or 'ทั้งปี' in text)):
        return date(year, 1, 1), date(year+1, 1, 1)
    return None


def needs_precise_planning(text):
    return any(m in text for m in MONTHS) or bool(re.search(r'\d{4}|\d{1,2}/\d{1,2}|\d{4}-\d{2}-\d{2}', text)) or any(k in text for k in ['สูงสุด', 'ต่ำสุด', 'อันดับ', 'เทียบ', 'เปรียบ', 'แยกตาม', 'รายวัน', 'รายเดือน', 'ระหว่าง', 'ถึงวันที่'])


def plan_report(text, today=None):
    # Comparisons, per-entity breakdowns and explicit day ranges need the richer planner.
    if any(k in text for k in ['เทียบ', 'เปรียบ', 'แยก', 'รายวัน', 'รายเดือน', 'ระหว่าง', 'ถึงวันที่']):
        return None
    if re.search(r'\d{1,2}/\d{1,2}|\d{4}-\d{2}-\d{2}|วันที่\s*\d', text):
        return None
    bounds = period_bounds(text, today)
    if bounds and ('ยอดขาย' in text or 'ยอดรายจ่าย' in text or 'ยอดค่าใช้จ่าย' in text):
        # Narrow to unqualified totals. Named products/customers must keep their filters.
        compact = text
        for token in MONTHS + ['ยอดขาย', 'ยอดรายจ่าย', 'ยอดค่าใช้จ่าย', 'ขอจำนวนบิลและ', 'จำนวนบิล', 'รวม', 'เฉพาะ', 'เดือน', 'ปี', 'วันนี้', 'เมื่อวาน', 'เดือนนี้', 'ปีนี้', 'เดือนก่อน', 'เดือนที่แล้ว', 'ปีที่แล้ว', 'ปีก่อน', 'ทั้งหมด', 'เท่าไหร่', 'เท่าไร', 'กี่บาท', 'ของร้าน', 'ครับ', 'ค่ะ', 'พ.ศ.', 'ค.ศ.', 'ขอ', 'ดู', 'หน่อย', 'ทั้ง', 'นี้', 'ก่อน', 'ที่แล้ว']:
            compact = compact.replace(token, '')
        if re.sub(r'[\d\s.,?]', '', compact):
            return None
        start, end = bounds
        label = f'{start.isoformat()} ถึง {(end-timedelta(days=1)).isoformat()}'
        if 'ยอดขาย' in text:
            return f"SELECT COUNT(id) AS total_bills, COALESCE(SUM(grandTotal),0) AS total_sales, '{label}' AS period_label FROM `order` WHERE createdAt >= '{start}' AND createdAt < '{end}' AND status != 'CANCELLED'"
        return f"SELECT COUNT(*) AS expense_count, COALESCE(SUM(amount),0) AS total_expense, '{label}' AS period_label FROM expense WHERE expenseDate >= '{start}' AND expenseDate < '{end}' AND type='EXPENSE'"
    if any(w in text for w in ['ลูกหนี้', 'ลูกค้าคนใด', 'ลูกค้าคนไหน']) and any(w in text for w in ['สูงสุด', 'มากที่สุด']):
        match = re.search(r'(\d+)\s*(?:คน|ราย|อันดับ)', text)
        count = min(max(int(match.group(1)), 1), 30) if match else 10
        if any(w in text for w in ['เดือน', 'ปี', 'วัน', 'ชำระ', 'จ่าย']):
            return None
        return f"SELECT id, firstName, lastName, currentDebt FROM customer WHERE currentDebt > 0 AND (isDeleted = 0 OR isDeleted IS NULL) ORDER BY currentDebt DESC, id ASC LIMIT {count}"
    return None
