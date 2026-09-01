import os
import sys

try:
    from mem0 import Memory
except ImportError:
    print("❌ ไม่พบไลบรารี mem0ai")
    print("👉 กรุณาติดตั้งโดยรันคำสั่ง: pip install mem0ai qdrant-client")
    sys.exit(1)

# การตั้งค่าเชื่อมต่อไปยัง Ollama บนเซิร์ฟเวอร์ LXC 104
# หมายเหตุ: ต้องมั่นใจว่าเซิร์ฟเวอร์โหลดโมเดล qwen2.5:7b และ nomic-embed-text ไว้แล้ว
config = {
    "llm": {
        "provider": "ollama",
        "config": {
            "model": "qwen2.5:7b",
            "temperature": 0.1,
            "max_tokens": 1500
        }
    },
    "embedder": {
        "provider": "ollama",
        "config": {
            "model": "nomic-embed-text",
            "embedding_dims": 768
        }
    },
    # ใช้ Qdrant (Local) เพื่อเก็บความจำลงดิสก์
    "vector_store": {
        "provider": "qdrant",
        "config": {
            "path": "./memory_db",
            "embedding_model_dims": 768
        }
    }
}

print("🧠 เริ่มต้นระบบความจำ (Mem0) สำหรับน้องเจนนี่...")
try:
    # สร้าง instance ของ Memory
    m = Memory.from_config(config)
    print("✅ เชื่อมต่อสำเร็จ!")
except Exception as e:
    print(f"❌ เกิดข้อผิดพลาดในการเชื่อมต่อ: {e}")
    sys.exit(1)

def run_demo():
    user_id = "admin_miti"
    
    print("\n--- 📝 1. โหลดข้อมูลเดิมจากฐานข้อมูลความจำ ---")
    # ไม่ต้อง add ซ้ำ เพราะบันทึกไว้ใน Qdrant แล้ว
    print("✅ มีข้อมูลบันทึกไว้เรียบร้อยแล้ว")
        
    print("\n--- 🔍 2. เจนนี่ค้นหาความจำที่เกี่ยวข้อง ---")
    query1 = "ฉันควรรายงานยอดขายให้พี่ติยังไงดี?"
    print(f"คำถาม: {query1}")
    related_memories = m.search(query=query1, filters={"user_id": user_id})
    
    print("✨ ความจำที่ผุดขึ้นมาในหัวเจนนี่:")
    mem_list = related_memories.get('results', []) if isinstance(related_memories, dict) else related_memories
    for mem in mem_list:
        if isinstance(mem, dict):
            print(f" - {mem.get('memory', mem)}")
        else:
            print(f" - {mem}")
        
    print("\n--- 🗑️ 3. ดูความจำทั้งหมดของพี่ติ ---")
    all_memories = m.get_all(filters={"user_id": user_id})
    all_mem_list = all_memories.get('results', []) if isinstance(all_memories, dict) else all_memories
    for mem in all_mem_list:
        if isinstance(mem, dict):
            print(f" - [ID: {mem.get('id', 'N/A')}] {mem.get('memory', mem)}")
        else:
            print(f" - {mem}")

if __name__ == "__main__":
    run_demo()
