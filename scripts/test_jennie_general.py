import sys
sys.path.insert(0, '/opt/smartpos_ai')
from telegram_ai_bot import ask_jennie

q = "ช่วยแนะนำไอเดียจัดโปรโมชั่นร้านวัสดุก่อสร้างช่วงหน้าฝนให้พี่ติหน่อยสัก 3 ข้อสั้นๆ"
print("Query:", q)
print("-" * 50)
ans = ask_jennie(q)
print(ans)
