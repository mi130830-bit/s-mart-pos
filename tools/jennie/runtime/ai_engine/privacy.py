"""Conservative text routing, not a guarantee of complete PII detection."""
import re


def requires_local(text):
    text = str(text or '')
    if re.search(r'[\w.+-]+@[\w.-]+\.[A-Za-z]{2,}|(?:\d[ -]?){9,}|AIza[\w-]+|sk-[\w-]+', text):
        return True
    terms = ('รหัสผ่าน', 'password', 'api_key', 'api key', 'token=', 'secret=',
             'เลขบัตร', 'บัตรประชาชน', 'เบอร์โทร', 'เบอร์ลูกค้า', 'ที่อยู่ลูกค้า',
             'เลขบัญชี', 'เงินเดือน', 'ค่าจ้าง', 'ลาป่วย', 'ข้อมูลส่วนตัว',
             'ส่วนตัว', 'ห้ามส่ง', 'อย่าส่ง', 'ความลับ')
    if any(term in text.lower() for term in terms):
        return True
    # Named-person questions are kept on-premise even when no numeric identifier exists.
    return bool(re.search(r'(?:นาย|นางสาว|นาง|คุณ|ช่าง|พนักงานชื่อ|ลูกค้าชื่อ)\s*[ก-๙A-Za-z]{2,}', text))
