import sys
import time
sys.path.insert(0, '/opt/smartpos_ai')
import telegram_ai_bot

q = "เดือนที่แล้วมีรอบวิ่งส่งของกี่รอบ"
t0 = time.time()
print(f"Testing Query: {q}")
sql = telegram_ai_bot.generate_sql_for_query(q)
print("Generated SQL:", sql)
data = telegram_ai_bot.execute_safe_select_query(sql)
print("Data rows:", data)
ans = telegram_ai_bot.format_data_with_jennie(q, data)
print(f"\nJennie Answer in {time.time()-t0:.2f}s:\n{ans}")
