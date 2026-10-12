import sys
sys.path.append("/opt/smartpos_ai")
from telegram_ai_bot import generate_sql_for_query, execute_safe_select_query, format_data_with_jennie

q = "สีเบอร์ 068-5 2.5 กล. เหลือเท่าไหร่"
print(f"Query: {q}")
sql = generate_sql_for_query(q)
print(f"Generated SQL: {sql}")
data = execute_safe_select_query(sql)
print(f"Data rows: {len(data) if data else 0}")
ans = format_data_with_jennie(q, data)
print(f"Jennie Answer:\n{ans}")

