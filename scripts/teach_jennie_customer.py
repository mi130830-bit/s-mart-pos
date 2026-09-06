import json
import os
import re

# 1. Update shop_knowledge.json
KNOWLEDGE_PATH = '/opt/smartpos_ai/shop_knowledge.json'
with open(KNOWLEDGE_PATH, 'r', encoding='utf-8') as f:
    knowledge = json.load(f)

# Update customer table description
cust_desc = "ข้อมูลลูกค้าและสมาชิก (id, memberCode, firstName, lastName, phone, address, notes, currentDebt[ยอดหนี้คงค้าง], totalSpending, currentPoints, creditLimit, isDeleted[0=ใช้งาน]). *คำเตือนสำคัญ: ตารางนี้ไม่มีคอลัมน์ชื่อ name! ห้ามใช้ name เด็ดขาด! การค้นหาชื่อลูกค้าหรือฉายา ต้องใช้ (firstName LIKE '%...%' OR lastName LIKE '%...%' OR CONCAT(firstName, ' ', COALESCE(lastName, '')) LIKE '%...%') หรือค้นหาด้วย phone เสมอ"
if 'schema_domains' in knowledge and 'CUSTOMERS' in knowledge['schema_domains']:
    knowledge['schema_domains']['CUSTOMERS']['tables']['customer'] = cust_desc

# Add golden examples
golden_examples = knowledge.get('golden_sql_examples', [])
has_single_cust = any('เจ๊สี่' in g.get('example_question', '') for g in golden_examples)
if not has_single_cust:
    golden_examples.insert(0, {
        "domain": "CUSTOMERS",
        "intent": "ค้นหาข้อมูลลูกค้าและประวัติสมาชิกตามชื่อหรือฉายา",
        "example_question": "ขอรายละเอียดลูกค้าชื่อเจ๊สี่หน่อย",
        "sql": "SELECT id, memberCode, firstName, lastName, phone, address, currentDebt, totalSpending, currentPoints, creditLimit FROM customer WHERE (firstName LIKE '%เจ๊สี่%' OR lastName LIKE '%เจ๊สี่%' OR CONCAT(firstName, ' ', COALESCE(lastName, '')) LIKE '%เจ๊สี่%') AND (isDeleted = 0 OR isDeleted IS NULL) LIMIT 10;"
    })
    golden_examples.insert(1, {
        "domain": "CUSTOMERS",
        "intent": "ค้นหาข้อมูลลูกค้าด้วยเบอร์โทรศัพท์",
        "example_question": "ขอข้อมูลลูกค้าเบอร์ 0815960822",
        "sql": "SELECT id, memberCode, firstName, lastName, phone, address, currentDebt, totalSpending, currentPoints, creditLimit FROM customer WHERE phone LIKE '%0815960822%' AND (isDeleted = 0 OR isDeleted IS NULL) LIMIT 10;"
    })
    golden_examples.insert(2, {
        "domain": "CUSTOMERS",
        "intent": "ค้นหาประวัติการซื้อสินค้าล่าสุดของลูกค้าตามชื่อ",
        "example_question": "เจ๊สี่เคยมาซื้ออะไรบ้าง ขอดูบิลล่าสุดหน่อย",
        "sql": "SELECT o.orderNumber, o.createdAt, o.grandTotal, o.paymentMethod, oi.productName, oi.quantity, oi.price, oi.total FROM `order` o JOIN customer c ON o.customerId = c.id JOIN orderitem oi ON o.id = oi.orderId WHERE (c.firstName LIKE '%เจ๊สี่%' OR c.lastName LIKE '%เจ๊สี่%') AND o.status != 'CANCELLED' ORDER BY o.createdAt DESC LIMIT 15;"
    })
    knowledge['golden_sql_examples'] = golden_examples

with open(KNOWLEDGE_PATH, 'w', encoding='utf-8') as f:
    json.dump(knowledge, f, ensure_ascii=False, indent=2)
print("Updated shop_knowledge.json successfully!")

# 2. Update telegram_ai_bot.py
BOT_PATH = '/opt/smartpos_ai/telegram_ai_bot.py'
with open(BOT_PATH, 'r', encoding='utf-8') as f:
    bot_code = f.read()

# 2.1 Add rule 7 to generate_sql_for_query prompt
if "7. CUSTOMER QUERIES: Table `customer` has NO column named 'name'!" not in bot_code:
    old_rule6 = "6. BRAND SYNONYMS: When user provides alternate spellings (e.g. 'beger berger', 'toa ทีโอเอ', '2in1 2 in 1'), ALWAYS use OR clauses like `(name LIKE '%beger%' OR name LIKE '%เบเยอร์%') AND (name LIKE '%2in1%' OR name LIKE '%2 in 1%')`. NEVER combine synonyms with AND or exact match."
    new_rule = old_rule6 + "\n7. CUSTOMER QUERIES: Table `customer` has NO column named 'name'! ALWAYS search using `(firstName LIKE '%...%' OR lastName LIKE '%...%' OR CONCAT(firstName, ' ', COALESCE(lastName, '')) LIKE '%...%')` or `phone LIKE '%...%'`. NEVER write `WHERE name LIKE ...` or `customer.name` because the column does NOT exist!"
    if old_rule6 in bot_code:
        bot_code = bot_code.replace(old_rule6, new_rule, 1)
        print("Added Rule 7 to SQL prompt successfully!")
    else:
        print("WARNING: old_rule6 not found in bot_code")

# 2.2 Add Customer Profile Heuristic to try_fast_heuristic_sql
cust_heuristic = '''    # 0.0008 Single Customer Profile / Search Intent (ขอรายละเอียดลูกค้าชื่อ..., ข้อมูลลูกค้า..., ลูกค้าชื่อ..., เช็คข้อมูลลูกค้า...)
    clean_cust = re.sub(r'(?:ครับ|ค่ะ|คะ|จ้า|นะ|น้า|หน่อย|ที|ให้หน่อย|ดูหน่อย)$', '', text).strip()
    cust_m = re.search(r'(?:ขอ)?(?:เช็ค)?(?:ดู)?(?:รายละเอียด|ข้อมูล|ประวัติ|เบอร์)?(?:ของ)?ลูกค้า(?:ชื่อ|เบอร์|รหัส)?\s*[:\s]?\s*(.+)', clean_cust, re.IGNORECASE)
    if not cust_m and any(k in clean_cust.lower() for k in ["ลูกค้าชื่อ", "ข้อมูลลูกค้า", "รายละเอียดลูกค้า"]):
        cust_m = re.search(r'(?:ลูกค้าชื่อ|ข้อมูลลูกค้า|รายละเอียดลูกค้า)\s*[:\s]?\s*(.+)', clean_cust, re.IGNORECASE)
    
    if cust_m:
        cand_name = cust_m.group(1).strip()
        cand_name = re.sub(r'[?\.!]+$', '', cand_name).strip()
        ignore_words = ["ทั้งหมด", "ทุกคน", "ที่ติดหนี้", "ติดหนี้เยอะ", "ซื้อเยอะ", "กี่คน", "เท่าไหร่", "ผิดนัด", "เกินกำหนด", "ดอกเบี้ย"]
        if cand_name and len(cand_name) >= 2 and not any(w in cand_name for w in ignore_words):
            safe_q = cand_name.replace("'", "''")
            return f"""
            SELECT 
                id, memberCode, firstName, lastName, phone, address, 
                COALESCE(currentDebt, 0) as currentDebt, 
                COALESCE(totalSpending, 0) as totalSpending, 
                COALESCE(currentPoints, 0) as currentPoints, 
                COALESCE(creditLimit, 0) as creditLimit,
                notes,
                'CUSTOMER_PROFILE' as query_type
            FROM customer
            WHERE (
                firstName LIKE '%{safe_q}%' 
                OR lastName LIKE '%{safe_q}%' 
                OR CONCAT(firstName, ' ', COALESCE(lastName, '')) LIKE '%{safe_q}%' 
                OR phone LIKE '%{safe_q}%'
                OR memberCode LIKE '%{safe_q}%'
            )
            AND (isDeleted = 0 OR isDeleted IS NULL)
            ORDER BY 
                CASE 
                    WHEN firstName = '{safe_q}' THEN 0
                    WHEN CONCAT(firstName, ' ', COALESCE(lastName, '')) = '{safe_q}' THEN 1
                    WHEN firstName LIKE '{safe_q}%' THEN 2
                    WHEN phone = '{safe_q}' THEN 3
                    ELSE 4
                END
            LIMIT 5;
            """.strip()
'''

if "'CUSTOMER_PROFILE' as query_type" not in bot_code:
    target_anchor = "def try_fast_heuristic_sql(text, chat_id=None):\n    clean = text.lower()\n    last_topic = get_last_active_topic(chat_id) if chat_id else None"
    if target_anchor in bot_code:
        bot_code = bot_code.replace(target_anchor, target_anchor + "\n" + cust_heuristic, 1)
        print("Added customer profile heuristic to try_fast_heuristic_sql successfully!")
    else:
        print("WARNING: target_anchor not found in try_fast_heuristic_sql")

# 2.3 Add Customer Profile Formatter to try_fast_format_answer
cust_formatter = '''    # 0.00005 Customer Profile Formatter (สรุปข้อมูลลูกค้า/สมาชิก รายบุคคล)
    if first.get('query_type') == 'CUSTOMER_PROFILE':
        cards = []
        for idx, c in enumerate(sql_data, 1):
            f_name = c.get('firstName') or ''
            l_name = c.get('lastName') or ''
            full_name = f"{f_name} {l_name}".strip()
            phone = c.get('phone') or '-'
            member_code = c.get('memberCode') or '-'
            addr = c.get('address') or '-'
            debt = float(c.get('currentDebt') or 0)
            spend = float(c.get('totalSpending') or 0)
            points = int(float(c.get('currentPoints') or 0))
            credit = float(c.get('creditLimit') or 0)
            notes = c.get('notes') or ''

            debt_str = f"<b>฿{debt:,.2f}</b> ⚠️" if debt > 0 else "฿0.00 (ไม่มีหนี้ค้างชำระ ✅)"

            card = (
                f"<b>{idx}. 👤 คุณ {full_name}</b>\\n"
                f"   ├ 💳 <b>รหัสสมาชิก:</b> <code>{member_code}</code>\\n"
                f"   ├ 📱 <b>เบอร์โทร:</b> <code>{phone}</code>\\n"
                f"   ├ 🏠 <b>ที่อยู่/สถานที่:</b> {addr}\\n"
                f"   ├ 💰 <b>ยอดซื้อสะสม:</b> ฿{spend:,.2f}\\n"
                f"   ├ 🎁 <b>แต้มสะสม:</b> <b>{points:,}</b> แต้ม\\n"
                f"   ├ 📑 <b>ยอดหนี้คงค้าง:</b> {debt_str}\\n"
                f"   └ 💳 <b>วงเงินเครดิต:</b> ฿{credit:,.2f}"
            )
            if notes:
                card += f"\\n   └ 📝 <i>หมายเหตุ: {notes}</i>"
            cards.append(card)

        count_text = f"พบข้อมูลลูกค้าทั้งหมด <b>{len(sql_data)} รายการ</b>" if len(sql_data) > 1 else "พบข้อมูลลูกค้าตรง 1 รายการ"
        return (
            f"👩‍💼 <b>เจนนี่ค้นหาข้อมูลลูกค้าในระบบให้แล้วค่ะพี่ติ!</b> 👤📋✨\\n\\n"
            f"• 🔍 {count_text}:\\n\\n"
            + "\\n\\n".join(cards) +
            f"\\n\\n━━━━━━━━━━━━━━━━━━━━\\n"
            f"💡 <i>พี่ติต้องการดูประวัติการซื้อย้อนหลัง หรือดูรายการบิลค้างชำระของลูกค้ารายนี้ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )
'''

if "Customer Profile Formatter" not in bot_code:
    target_fmt_anchor = "def try_fast_format_answer(user_question, sql_data):\n    if not sql_data or len(sql_data) == 0:\n        return None\n    \n    first = sql_data[0]"
    if target_fmt_anchor in bot_code:
        bot_code = bot_code.replace(target_fmt_anchor, target_fmt_anchor + "\n\n" + cust_formatter, 1)
        print("Added customer profile formatter to try_fast_format_answer successfully!")
    else:
        print("WARNING: target_fmt_anchor not found in try_fast_format_answer")

with open(BOT_PATH, 'w', encoding='utf-8') as f:
    bot_code_cleaned = bot_code.replace('\r\n', '\n')
    f.write(bot_code_cleaned)
print("Updated telegram_ai_bot.py successfully!")
