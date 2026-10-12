import sys
sys.path.append("/opt/smartpos_ai")
from telegram_ai_bot import generate_sql_for_query, execute_safe_select_query, format_data_with_jennie

q = "เดือนที่แล้วมียอดขายทั้งหมด แล้วยอดที่รับของเข้ามาเท่าไหร่บ้าง"
print(f"Query: {q}")
sql = generate_sql_for_query(q)
print(f"Generated SQL:\n{sql}")
data = execute_safe_select_query(sql)
print(f"Data:\n{data}")
ans = format_data_with_jennie(q, data)
print(f"\nJennie Answer:\n{ans}")

