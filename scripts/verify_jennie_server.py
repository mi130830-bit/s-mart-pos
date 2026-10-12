import sys
sys.path.insert(0, '/opt/smartpos_ai')
from telegram_ai_bot import get_live_server_infrastructure_report

q = "à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡ server à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸§à¹ˆà¸²à¸‡à¸—à¸µà¹ˆà¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¹„à¸”à¹‰à¹ƒà¸Šà¹‰à¸‡à¸²à¸™à¹€à¸«à¸¥à¸·à¸­à¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ"
print("Query:", q)
print("-" * 50)
report = get_live_server_infrastructure_report(q)
print(report)

