import sys
sys.path.insert(0, '/opt/smartpos_ai')
from telegram_ai_bot import get_live_server_infrastructure_report

q = "เครื่อง server พื้นที่ว่างที่ยังไม่ได้ใช้งานเหลือเท่าไหร่"
print("Query:", q)
print("-" * 50)
report = get_live_server_infrastructure_report(q)
print(report)
