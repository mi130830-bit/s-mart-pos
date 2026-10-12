import json
import os
import re

# 1. Update shop_knowledge.json
KNOWLEDGE_PATH = '/opt/smartpos_ai/shop_knowledge.json'
with open(KNOWLEDGE_PATH, 'r', encoding='utf-8') as f:
    knowledge = json.load(f)

# Update customer table description
cust_desc = "à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¸¹à¸à¸„à¹‰à¸²à¹à¸¥à¸°à¸ªà¸¡à¸²à¸Šà¸´à¸ (id, memberCode, firstName, lastName, phone, address, notes, currentDebt[à¸¢à¸­à¸”à¸«à¸™à¸µà¹‰à¸„à¸‡à¸„à¹‰à¸²à¸‡], totalSpending, currentPoints, creditLimit, isDeleted[0=à¹ƒà¸Šà¹‰à¸‡à¸²à¸™]). *à¸„à¸³à¹€à¸•à¸·à¸­à¸™à¸ªà¸³à¸„à¸±à¸: à¸•à¸²à¸£à¸²à¸‡à¸™à¸µà¹‰à¹„à¸¡à¹ˆà¸¡à¸µà¸„à¸­à¸¥à¸±à¸¡à¸™à¹Œà¸Šà¸·à¹ˆà¸­ name! à¸«à¹‰à¸²à¸¡à¹ƒà¸Šà¹‰ name à¹€à¸”à¹‡à¸”à¸‚à¸²à¸”! à¸à¸²à¸£à¸„à¹‰à¸™à¸«à¸²à¸Šà¸·à¹ˆà¸­à¸¥à¸¹à¸à¸„à¹‰à¸²à¸«à¸£à¸·à¸­à¸‰à¸²à¸¢à¸² à¸•à¹‰à¸­à¸‡à¹ƒà¸Šà¹‰ (firstName LIKE '%...%' OR lastName LIKE '%...%' OR CONCAT(firstName, ' ', COALESCE(lastName, '')) LIKE '%...%') à¸«à¸£à¸·à¸­à¸„à¹‰à¸™à¸«à¸²à¸”à¹‰à¸§à¸¢ phone à¹€à¸ªà¸¡à¸­"
if 'schema_domains' in knowledge and 'CUSTOMERS' in knowledge['schema_domains']:
    knowledge['schema_domains']['CUSTOMERS']['tables']['customer'] = cust_desc

# Add golden examples
golden_examples = knowledge.get('golden_sql_examples', [])
has_single_cust = any('à¹€à¸ˆà¹Šà¸ªà¸µà¹ˆ' in g.get('example_question', '') for g in golden_examples)
if not has_single_cust:
    golden_examples.insert(0, {
        "domain": "CUSTOMERS",
        "intent": "à¸„à¹‰à¸™à¸«à¸²à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¸¹à¸à¸„à¹‰à¸²à¹à¸¥à¸°à¸›à¸£à¸°à¸§à¸±à¸•à¸´à¸ªà¸¡à¸²à¸Šà¸´à¸à¸•à¸²à¸¡à¸Šà¸·à¹ˆà¸­à¸«à¸£à¸·à¸­à¸‰à¸²à¸¢à¸²",
        "example_question": "à¸‚à¸­à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”à¸¥à¸¹à¸à¸„à¹‰à¸²à¸Šà¸·à¹ˆà¸­à¹€à¸ˆà¹Šà¸ªà¸µà¹ˆà¸«à¸™à¹ˆà¸­à¸¢",
        "sql": "SELECT id, memberCode, firstName, lastName, phone, address, currentDebt, totalSpending, currentPoints, creditLimit FROM customer WHERE (firstName LIKE '%à¹€à¸ˆà¹Šà¸ªà¸µà¹ˆ%' OR lastName LIKE '%à¹€à¸ˆà¹Šà¸ªà¸µà¹ˆ%' OR CONCAT(firstName, ' ', COALESCE(lastName, '')) LIKE '%à¹€à¸ˆà¹Šà¸ªà¸µà¹ˆ%') AND (isDeleted = 0 OR isDeleted IS NULL) LIMIT 10;"
    })
    golden_examples.insert(1, {
        "domain": "CUSTOMERS",
        "intent": "à¸„à¹‰à¸™à¸«à¸²à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¸¹à¸à¸„à¹‰à¸²à¸”à¹‰à¸§à¸¢à¹€à¸šà¸­à¸£à¹Œà¹‚à¸—à¸£à¸¨à¸±à¸žà¸—à¹Œ",
        "example_question": "à¸‚à¸­à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¸¹à¸à¸„à¹‰à¸²à¹€à¸šà¸­à¸£à¹Œ 0815960822",
        "sql": "SELECT id, memberCode, firstName, lastName, phone, address, currentDebt, totalSpending, currentPoints, creditLimit FROM customer WHERE phone LIKE '%0815960822%' AND (isDeleted = 0 OR isDeleted IS NULL) LIMIT 10;"
    })
    golden_examples.insert(2, {
        "domain": "CUSTOMERS",
        "intent": "à¸„à¹‰à¸™à¸«à¸²à¸›à¸£à¸°à¸§à¸±à¸•à¸´à¸à¸²à¸£à¸‹à¸·à¹‰à¸­à¸ªà¸´à¸™à¸„à¹‰à¸²à¸¥à¹ˆà¸²à¸ªà¸¸à¸”à¸‚à¸­à¸‡à¸¥à¸¹à¸à¸„à¹‰à¸²à¸•à¸²à¸¡à¸Šà¸·à¹ˆà¸­",
        "example_question": "à¹€à¸ˆà¹Šà¸ªà¸µà¹ˆà¹€à¸„à¸¢à¸¡à¸²à¸‹à¸·à¹‰à¸­à¸­à¸°à¹„à¸£à¸šà¹‰à¸²à¸‡ à¸‚à¸­à¸”à¸¹à¸šà¸´à¸¥à¸¥à¹ˆà¸²à¸ªà¸¸à¸”à¸«à¸™à¹ˆà¸­à¸¢",
        "sql": "SELECT o.orderNumber, o.createdAt, o.grandTotal, o.paymentMethod, oi.productName, oi.quantity, oi.price, oi.total FROM `order` o JOIN customer c ON o.customerId = c.id JOIN orderitem oi ON o.id = oi.orderId WHERE (c.firstName LIKE '%à¹€à¸ˆà¹Šà¸ªà¸µà¹ˆ%' OR c.lastName LIKE '%à¹€à¸ˆà¹Šà¸ªà¸µà¹ˆ%') AND o.status != 'CANCELLED' ORDER BY o.createdAt DESC LIMIT 15;"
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
    old_rule6 = "6. BRAND SYNONYMS: When user provides alternate spellings (e.g. 'beger berger', 'toa à¸—à¸µà¹‚à¸­à¹€à¸­', '2in1 2 in 1'), ALWAYS use OR clauses like `(name LIKE '%beger%' OR name LIKE '%à¹€à¸šà¹€à¸¢à¸­à¸£à¹Œ%') AND (name LIKE '%2in1%' OR name LIKE '%2 in 1%')`. NEVER combine synonyms with AND or exact match."
    new_rule = old_rule6 + "\n7. CUSTOMER QUERIES: Table `customer` has NO column named 'name'! ALWAYS search using `(firstName LIKE '%...%' OR lastName LIKE '%...%' OR CONCAT(firstName, ' ', COALESCE(lastName, '')) LIKE '%...%')` or `phone LIKE '%...%'`. NEVER write `WHERE name LIKE ...` or `customer.name` because the column does NOT exist!"
    if old_rule6 in bot_code:
        bot_code = bot_code.replace(old_rule6, new_rule, 1)
        print("Added Rule 7 to SQL prompt successfully!")
    else:
        print("WARNING: old_rule6 not found in bot_code")

# 2.2 Add Customer Profile Heuristic to try_fast_heuristic_sql
cust_heuristic = '''    # 0.0008 Single Customer Profile / Search Intent (à¸‚à¸­à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”à¸¥à¸¹à¸à¸„à¹‰à¸²à¸Šà¸·à¹ˆà¸­..., à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¸¹à¸à¸„à¹‰à¸²..., à¸¥à¸¹à¸à¸„à¹‰à¸²à¸Šà¸·à¹ˆà¸­..., à¹€à¸Šà¹‡à¸„à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¸¹à¸à¸„à¹‰à¸²...)
    clean_cust = re.sub(r'(?:à¸„à¸£à¸±à¸š|à¸„à¹ˆà¸°|à¸„à¸°|à¸ˆà¹‰à¸²|à¸™à¸°|à¸™à¹‰à¸²|à¸«à¸™à¹ˆà¸­à¸¢|à¸—à¸µ|à¹ƒà¸«à¹‰à¸«à¸™à¹ˆà¸­à¸¢|à¸”à¸¹à¸«à¸™à¹ˆà¸­à¸¢)$', '', text).strip()
    cust_m = re.search(r'(?:à¸‚à¸­)?(?:à¹€à¸Šà¹‡à¸„)?(?:à¸”à¸¹)?(?:à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”|à¸‚à¹‰à¸­à¸¡à¸¹à¸¥|à¸›à¸£à¸°à¸§à¸±à¸•à¸´|à¹€à¸šà¸­à¸£à¹Œ)?(?:à¸‚à¸­à¸‡)?à¸¥à¸¹à¸à¸„à¹‰à¸²(?:à¸Šà¸·à¹ˆà¸­|à¹€à¸šà¸­à¸£à¹Œ|à¸£à¸«à¸±à¸ª)?\s*[:\s]?\s*(.+)', clean_cust, re.IGNORECASE)
    if not cust_m and any(k in clean_cust.lower() for k in ["à¸¥à¸¹à¸à¸„à¹‰à¸²à¸Šà¸·à¹ˆà¸­", "à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¸¹à¸à¸„à¹‰à¸²", "à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”à¸¥à¸¹à¸à¸„à¹‰à¸²"]):
        cust_m = re.search(r'(?:à¸¥à¸¹à¸à¸„à¹‰à¸²à¸Šà¸·à¹ˆà¸­|à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¸¹à¸à¸„à¹‰à¸²|à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”à¸¥à¸¹à¸à¸„à¹‰à¸²)\s*[:\s]?\s*(.+)', clean_cust, re.IGNORECASE)
    
    if cust_m:
        cand_name = cust_m.group(1).strip()
        cand_name = re.sub(r'[?\.!]+$', '', cand_name).strip()
        ignore_words = ["à¸—à¸±à¹‰à¸‡à¸«à¸¡à¸”", "à¸—à¸¸à¸à¸„à¸™", "à¸—à¸µà¹ˆà¸•à¸´à¸”à¸«à¸™à¸µà¹‰", "à¸•à¸´à¸”à¸«à¸™à¸µà¹‰à¹€à¸¢à¸­à¸°", "à¸‹à¸·à¹‰à¸­à¹€à¸¢à¸­à¸°", "à¸à¸µà¹ˆà¸„à¸™", "à¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ", "à¸œà¸´à¸”à¸™à¸±à¸”", "à¹€à¸à¸´à¸™à¸à¸³à¸«à¸™à¸”", "à¸”à¸­à¸à¹€à¸šà¸µà¹‰à¸¢"]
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
cust_formatter = '''    # 0.00005 Customer Profile Formatter (à¸ªà¸£à¸¸à¸›à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¸¹à¸à¸„à¹‰à¸²/à¸ªà¸¡à¸²à¸Šà¸´à¸ à¸£à¸²à¸¢à¸šà¸¸à¸„à¸„à¸¥)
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

            debt_str = f"<b>à¸¿{debt:,.2f}</b> âš ï¸" if debt > 0 else "à¸¿0.00 (à¹„à¸¡à¹ˆà¸¡à¸µà¸«à¸™à¸µà¹‰à¸„à¹‰à¸²à¸‡à¸Šà¸³à¸£à¸° âœ…)"

            card = (
                f"<b>{idx}. ðŸ‘¤ à¸„à¸¸à¸“ {full_name}</b>\\n"
                f"   â”œ ðŸ’³ <b>à¸£à¸«à¸±à¸ªà¸ªà¸¡à¸²à¸Šà¸´à¸:</b> <code>{member_code}</code>\\n"
                f"   â”œ ðŸ“± <b>à¹€à¸šà¸­à¸£à¹Œà¹‚à¸—à¸£:</b> <code>{phone}</code>\\n"
                f"   â”œ ðŸ  <b>à¸—à¸µà¹ˆà¸­à¸¢à¸¹à¹ˆ/à¸ªà¸–à¸²à¸™à¸—à¸µà¹ˆ:</b> {addr}\\n"
                f"   â”œ ðŸ’° <b>à¸¢à¸­à¸”à¸‹à¸·à¹‰à¸­à¸ªà¸°à¸ªà¸¡:</b> à¸¿{spend:,.2f}\\n"
                f"   â”œ ðŸŽ <b>à¹à¸•à¹‰à¸¡à¸ªà¸°à¸ªà¸¡:</b> <b>{points:,}</b> à¹à¸•à¹‰à¸¡\\n"
                f"   â”œ ðŸ“‘ <b>à¸¢à¸­à¸”à¸«à¸™à¸µà¹‰à¸„à¸‡à¸„à¹‰à¸²à¸‡:</b> {debt_str}\\n"
                f"   â”” ðŸ’³ <b>à¸§à¸‡à¹€à¸‡à¸´à¸™à¹€à¸„à¸£à¸”à¸´à¸•:</b> à¸¿{credit:,.2f}"
            )
            if notes:
                card += f"\\n   â”” ðŸ“ <i>à¸«à¸¡à¸²à¸¢à¹€à¸«à¸•à¸¸: {notes}</i>"
            cards.append(card)

        count_text = f"à¸žà¸šà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¸¹à¸à¸„à¹‰à¸²à¸—à¸±à¹‰à¸‡à¸«à¸¡à¸” <b>{len(sql_data)} à¸£à¸²à¸¢à¸à¸²à¸£</b>" if len(sql_data) > 1 else "à¸žà¸šà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¸¹à¸à¸„à¹‰à¸²à¸•à¸£à¸‡ 1 à¸£à¸²à¸¢à¸à¸²à¸£"
        return (
            f"ðŸ‘©â€ðŸ’¼ <b>à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸„à¹‰à¸™à¸«à¸²à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¸¹à¸à¸„à¹‰à¸²à¹ƒà¸™à¸£à¸°à¸šà¸šà¹ƒà¸«à¹‰à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> ðŸ‘¤ðŸ“‹âœ¨\\n\\n"
            f"â€¢ ðŸ” {count_text}:\\n\\n"
            + "\\n\\n".join(cards) +
            f"\\n\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\n"
            f"ðŸ’¡ <i>à¸žà¸µà¹ˆà¸•à¸´à¸•à¹‰à¸­à¸‡à¸à¸²à¸£à¸”à¸¹à¸›à¸£à¸°à¸§à¸±à¸•à¸´à¸à¸²à¸£à¸‹à¸·à¹‰à¸­à¸¢à¹‰à¸­à¸™à¸«à¸¥à¸±à¸‡ à¸«à¸£à¸·à¸­à¸”à¸¹à¸£à¸²à¸¢à¸à¸²à¸£à¸šà¸´à¸¥à¸„à¹‰à¸²à¸‡à¸Šà¸³à¸£à¸°à¸‚à¸­à¸‡à¸¥à¸¹à¸à¸„à¹‰à¸²à¸£à¸²à¸¢à¸™à¸µà¹‰ à¸šà¸­à¸à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸° ðŸ˜ŠðŸ’–</i>"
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

