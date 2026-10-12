import sys
sys.path.append("/opt/smartpos_ai")
from telegram_ai_bot import generate_sql_for_query, execute_safe_select_query, format_data_with_jennie

queries = [
    "เดือนที่แล้วมียอดขายทั้งหมด แล้วยอดที่รับของเข้ามาเท่าไหร่บ้าง",
    "ยอดรับของเข้าเดือนที่แล้วเท่าไหร่",
    "ยอดขายเดือนที่แล้วเท่าไหร่"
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

