import json
import re
from core.config import GEMINI_API_KEY, logger
from ai_engine.llm_client import call_gemini_api
from ai_engine.conversation import is_follow_up, get_last_active_topic
from ai_engine.privacy import requires_local


def local_report_intent(text, chat_id=None):
    """Recognise explicit read questions without changing dates or entity names."""
    if any(k in text for k in ['จำไว้', 'ช่วยจำ', 'บันทึกว่า', 'สร้าง', 'เปิดบิล', 'เปิด po', 'ปรับราคา', 'เปลี่ยนราคา', 'ใบเสนอราคา', 'เทพื้น', 'ผสมปูน']):
        return None
    groups = [
        ('SUPPLIER', ['เจ้าหนี้', 'ซัพพลายเออร์', 'ค้างจ่าย', 'ใบสั่งซื้อ']),
        ('DEBTOR', ['ลูกหนี้', 'หนี้ลูกค้า', 'ลูกค้าค้าง', 'ยอดหนี้', 'ลูกค้าคนใด', 'ลูกค้าคนไหน']),
        ('SALES', ['ยอดขาย', 'กำไร', 'ขายดี', 'ขายได้']),
        ('INVENTORY', ['สต็อก', 'สต๊อก', 'ราคาสินค้า', 'เช็คราคา', 'ค้นหาสินค้า', 'ต้นทุนสินค้า']),
        ('ATTENDANCE', ['เข้างาน', 'วันลา', 'ใครลา', 'ลาป่วย', 'ลากิจ', 'พนักงาน']),
        ('FLEET', ['รอบวิ่ง', 'งานส่งของ']),
        ('EXPENSE', ['ยอดค่าใช้จ่าย', 'ยอดรายจ่าย']),
        ('CASHFLOW', ['กระแสเงินสด', 'เงินเข้าร้าน']),
    ]
    target = next((name for name, words in groups if any(w in text for w in words)), None)
    if not target and is_follow_up(text):
        topic = get_last_active_topic(chat_id)
        if topic in {name for name, _ in groups}:
            target = topic
    if not target:
        return None
    return {'intent': 'DATABASE_QUERY', 'target': target, 'normalized_query': text,
            'persona': 'ERIC' if any(w in text for w in ['กำไร', 'บัญชี', 'แอริค']) else 'JENNIE'}

def parse_intent_with_gemini_reader(user_text, chat_id=None, forced_mode=None):
    """
    Route explicit reports locally; classify other screened questions via cloud.
    Text screening is conservative, not a complete personal-data classifier.
    Returns structured JSON:
    {
        "thought": "brief reason",
        "intent": "TEACH_MEMORY" | "DATABASE_QUERY" | "CONCAL" | "SMART_ORDER" | "PO_DRAFT" | "SERVER_STATUS" | "NEWS_WEATHER" | "GENERAL_CHAT",
        "target": "e.g. SALES, DEBTOR, STOCK, PO_HISTORY, PAINT_PRICE, TINTING",
        "normalized_query": "clean unambiguous Thai prompt for local Qwen 14B",
        "fact_content": "fact to remember if TEACH_MEMORY",
        "persona": "JENNIE" | "ERIC"
    }
    """
    if not user_text:
        return None
    local = local_report_intent(user_text, chat_id)
    if local:
        return local
    if forced_mode == 'LOCAL' or requires_local(user_text) or not GEMINI_API_KEY:
        return None
    
    clean_text = user_text.strip()
    # Fast bypass if very short trivial word
    if len(clean_text) <= 2:
        return None
        
    system_prompt = """คุณคือ Semantic Intent Parser ผู้เชี่ยวชาญภาษาไทย ประจำระบบ AI "น้องเจนนี่" และ "คุณแอริค" ร้านวัสดุก่อสร้าง ส.บริการ ท่าข้าม
หน้าที่ของคุณมีเพียงอย่างเดียว: "อ่านข้อความที่ผู้บริหาร (พี่ติ) พิมพ์เข้ามา และจำแนกเจตนาที่แท้จริง (Intent) ให้ชัดเจนที่สุด"
ห้ามตอบคำถามเองเด็ดขาด จงวิเคราะห์และตอบกลับเป็น JSON format เท่านั้น โดยมีโครงสร้างดังนี้:
{
  "thought": "เหตุผลสั้นๆ ว่าพี่ติต้องการอะไร",
  "intent": "TEACH_MEMORY" | "DATABASE_QUERY" | "CONCAL" | "SMART_ORDER" | "PO_DRAFT" | "SERVER_STATUS" | "NEWS_WEATHER" | "GENERAL_CHAT",
  "target": "SALES | DEBTOR | STOCK | SUPPLIER | PO_HISTORY | CASHFLOW | EXPENSE | FLEET | ATTENDANCE | OTHER",
  "normalized_query": "คำถามภาษาไทยที่กระชับ ชัดเจน ตัดคำสับสนออก เพื่อให้ AI ภายในร้านประมวลผลต่อได้ง่ายที่สุด",
  "fact_content": "ข้อความหรือกฎที่ต้องจดจำ (เฉพาะเมื่อ intent เป็น TEACH_MEMORY)",
  "persona": "JENNIE" | "ERIC"
}

เกณฑ์การตัดสินใจ:
1. "TEACH_MEMORY": พี่ติกำลังสั่งสอนความจำ หรือบอกให้จำกฎ/ข้อมูลใหม่ เช่น "จำไว้ว่า...", "บันทึกว่า...", "เจนนี่จำเรื่องนี้ไว้หน่อย...", "ช่วยจำว่า...", "ต่อไปนี้ถ้า..." -> ให้จัดเป็น TEACH_MEMORY เสมอ ห้ามไปจัดเป็น DATABASE_QUERY แม้จะมีคำว่าราคา ทุน หรือสีก็ตาม! สกัด fact_content ออกมาให้สะอาด
2. "DATABASE_QUERY": พี่ติต้องการดูข้อมูล/ตัวเลขจริงของร้าน เช่น ยอดขาย, หนี้, ลูกหนี้, สต็อก, สินค้าขายดี, ต้นทุน, กำไร, ค่าใช้จ่าย, ประวัติบิล, ประวัติการปรับราคา, คนเข้างาน, รอบวิ่งรถ
3. "CONCAL": พี่ติถามสูตรคำนวณช่างวัสดุก่อสร้าง ConCal V19 เช่น เทพื้นกี่คิว, ปูนกี่ถุง, ก่ออิฐ, ฝ้าเพดาน, หลังคา, ทาสี
4. "SMART_ORDER": ลูกค้าสั่งของ หรือพี่ติต้องการเปิดบิล/ทำใบเสนอราคา POS เช่น "ปูน 10 ถุง ส่งช่างศักดิ์", "เปิดออเดอร์..."
5. "PO_DRAFT": พี่ติสั่งให้ระบบเปิดใบสั่งซื้อสินค้าขาดสต็อกเข้า POS เช่น "สร้างใบสั่งซื้อสินค้าขาดสต็อก", "เปิด PO ให้หน่อย"
6. "SERVER_STATUS": พี่ติถามสถานะฮาร์ดแวร์ พื้นที่ดิสก์ แรม โหลด หรือสถานะ Proxmox
7. "NEWS_WEATHER": พี่ติถามข่าวสารรอบโลก สงคราม เศรษฐกิจ ราคาน้ำมัน หรือสภาพอากาศ
8. "GENERAL_CHAT": คำทักทาย ถามไถ่ หรือขอคำปรึกษาเชิงกลยุทธ์ทั่วไป

สำหรับ persona: ถ้าถามเรื่องบัญชี การเงิน กำไรลึกๆ ภาษี หรือมีคำว่าแอริค ให้เลือก "ERIC" นอกนั้นเลือก "JENNIE"
ตอบเฉพาะ JSON เท่านั้น ห้ามใส่ markdown block หรือข้อความอื่นนอกเหนือจาก JSON"""

    try:
        raw_res = call_gemini_api(clean_text, system_instruction=system_prompt, max_output_tokens=1024, is_json=True)
        if raw_res:
            m = re.search(r'\{.*\}', raw_res, re.DOTALL)
            clean_json = m.group(0) if m else raw_res.strip()
            parsed = json.loads(clean_json)
            if isinstance(parsed, dict) and parsed.get('intent') in {'TEACH_MEMORY', 'DATABASE_QUERY', 'CONCAL', 'SMART_ORDER', 'PO_DRAFT', 'SERVER_STATUS', 'NEWS_WEATHER', 'GENERAL_CHAT'}:
                parsed['normalized_query'] = user_text
                if parsed.get('persona') not in {'JENNIE', 'ERIC'}:
                    parsed['persona'] = 'JENNIE'
                logger.info('Gemini Intent Reader success: %s', parsed.get('intent'))
                return parsed
    except Exception as e:
        logger.warning(f"Gemini Intent Reader parse error: {e}")
    return None

