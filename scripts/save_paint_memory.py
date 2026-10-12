import sys
sys.path.append("/opt/smartpos_ai")
from telegram_ai_bot import add_mem0_fact

fact = "กฎเหล็กสินค้าสีผสมคอมพิวเตอร์ (Beger Cool / กริปเทค / TOA): สีผสมทุกรหัสเบอร์สีจะใช้ถังเบสหลัก (เบส A, B, C, D) ตามขนาด 1 กล. หรือ 2.5 กล. ในการผสม ดังนั้นปริมาณที่ร้านสามารถผสมขายได้จริงจะถูกจำกัดด้วยสต็อกของ 'ถังเบสหลัก' ตัวนั้นๆ เสมอ (ถังเบสหลักเหลือเท่าไหร่ เราก็ผสมขายได้เท่านั้น)"
success = add_mem0_fact(fact, "admin_miti")
print(f"Added to Mem0: {success}")

