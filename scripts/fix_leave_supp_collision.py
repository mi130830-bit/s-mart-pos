import re

bot_path = '/opt/smartpos_ai/telegram_ai_bot.py'
with open(bot_path, 'r', encoding='utf-8') as f:
    code = f.read()

# Replace fragile "ลา" substring condition
old_leave_condition = """# 0.1 Leave Statistics (ใครลาบ่อย / วันลา / ประวัติการลา / สถิติการลา)
    if any(k in clean for k in ["ลาบ่อย", "วันลา", "ประวัติการลา", "สถิติการลา", "ใครลา", "ลากี่วัน", "ลาหยุด", "ลาป่วย", "ลากิจ"]) or ("ลา" in clean and any(k in clean for k in ["ใคร", "บ่อย", "เยอะ", "มากสุด", "สุด"])):"""

new_leave_condition = """# 0.1 Leave Statistics (ใครลาบ่อย / วันลา / ประวัติการลา / สถิติการลา)
    # Ensure "ลา" does NOT match inside "ซัพพลายเออร์", "เวลา", "ศาลา", "พลาสติก"
    is_supplier_keyword = any(k in clean for k in ["ซัพพลาย", "ซับพลาย", "พลาย", "คู่ค้า"])
    is_leave_keyword = any(k in clean for k in ["ลาบ่อย", "วันลา", "ประวัติการลา", "สถิติการลา", "ใครลา", "ลากี่วัน", "ลาหยุด", "ลาป่วย", "ลากิจ", "ลางาน", "ขอลา", "การลา"])
    if not is_supplier_keyword and (is_leave_keyword or (re.search(r'\\bลา\\b|\\sลา|ลา\\s', clean) and any(k in clean for k in ["ใคร", "บ่อย", "เยอะ", "มากสุด", "สุด"]))):"""

code = code.replace(old_leave_condition, new_leave_condition)

# Also enhance Supplier Fast Heuristic to match "ซัพพลายเออ", "รายไหน", "บ่อยสุด", "สั่งของ"
old_supp_condition = """# 0.4 Active / Top Suppliers by Purchase Volume (ซัพพลายเออร์ที่สั่งบ่อย / สั่งเยอะสุด / ยอดซื้อสูงสุด)
    if any(k in clean for k in ["ซัพพลาย", "คู่ค้า"]) and any(k in clean for k in ["สั่งบ่อย", "สั่งเยอะ", "ยอดเยอะ", "มากสุด", "สูงสุด", "บ่อยสุด"]):"""

new_supp_condition = """# 0.4 Active / Top Suppliers by Purchase Volume (ซัพพลายเออร์ที่สั่งบ่อย / สั่งเยอะสุด / ยอดซื้อสูงสุด)
    if any(k in clean for k in ["ซัพพลาย", "ซับพลาย", "พลาย", "คู่ค้า", "โรงงาน"]) and any(k in clean for k in ["สั่งบ่อย", "สั่งเยอะ", "ยอดเยอะ", "มากสุด", "สูงสุด", "บ่อยสุด", "บ่อย", "รายไหน", "เจ้าไหน", "ใคร"]):"""

if old_supp_condition in code:
    code = code.replace(old_supp_condition, new_supp_condition)

with open(bot_path, 'w', encoding='utf-8') as f:
    f.write(code)

print("Fixed substring bug for 'ลา' and enhanced 'ซัพพลายเออร์' heuristic!")
