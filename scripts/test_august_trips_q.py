import sys
import time
sys.path.insert(0, '/opt/smartpos_ai')
import telegram_ai_bot

q = "à¹€à¸”à¸·à¸­à¸™à¸—à¸µà¹ˆà¹à¸¥à¹‰à¸§à¸¡à¸µà¸£à¸­à¸šà¸§à¸´à¹ˆà¸‡à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡à¸à¸µà¹ˆà¸£à¸­à¸š"
t0 = time.time()
print(f"Testing Query: {q}")
sql = telegram_ai_bot.generate_sql_for_query(q)
print("Generated SQL:", sql)
data = telegram_ai_bot.execute_safe_select_query(sql)
print("Data rows:", data)
ans = telegram_ai_bot.format_data_with_jennie(q, data)
print(f"\nJennie Answer in {time.time()-t0:.2f}s:\n{ans}")

