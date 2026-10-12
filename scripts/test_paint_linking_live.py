import sys
sys.path.append("/opt/smartpos_ai")
from telegram_ai_bot import generate_sql_for_query, execute_safe_select_query, format_data_with_jennie

queries = [
    "สีเบอร์ 068-5 2.5 กล. เหลือเท่าไหร่",
    "เช็คสต็อกสีผสม beger 139-4",
    "ตรวจสอบรายการสีให้หน่อย ส่วนที่เป้น beger 2in1 มีทั้งหมดกี่รายการ"
]

for q in queries:
    print(f"\n==========================================")
    print(f"User Query: {q}")
    sql = generate_sql_for_query(q)
    print(f"Generated SQL:\n{sql}")
    if sql:
        data = execute_safe_select_query(sql)
        print(f"Data rows: {len(data) if data else 0}")
        ans = format_data_with_jennie(q, data)
        print(f"\nJennie Answer:\n{ans}")

