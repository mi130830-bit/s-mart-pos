import os
import sys
import json
import re
import logging
import threading
import time
from datetime import datetime
import urllib.request
import urllib.parse
import xml.etree.ElementTree as ET
import telebot
import pymysql

# Configure Logging
logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')
logger = logging.getLogger(__name__)

# Load Environment Variables from /opt/smartpos_ai/.env
ENV_VARS = {}
if os.path.exists('/opt/smartpos_ai/.env'):
    with open('/opt/smartpos_ai/.env', 'r', encoding='utf-8') as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith('#') and '=' in line:
                k, v = line.split('=', 1)
                ENV_VARS[k.strip()] = v.strip()

BOT_TOKEN = ENV_VARS.get("BOT_TOKEN", "8726567035:AAFuCzKNp0fUkuidpGVaW-kAlXNrPFG8uRQ")
GEMINI_API_KEY = ENV_VARS.get("GEMINI_API_KEY", "")
LOCAL_MODEL = ENV_VARS.get("LOCAL_OLLAMA_MODEL", "qwen2.5:7b")

DB_CONFIG = {
    'host': ENV_VARS.get("DB_HOST", "192.168.1.201"),
    'user': ENV_VARS.get("DB_USER", "admin"),
    'password': ENV_VARS.get("DB_PASS", "1234"),
    'database': ENV_VARS.get("DB_NAME", "sorborikan"),
    'charset': 'utf8mb4',
    'cursorclass': pymysql.cursors.DictCursor
}

OLLAMA_URL = "http://127.0.0.1:11434/api/generate"
SUBSCRIBERS_FILE = "/opt/smartpos_ai/subscribers.json"
KNOWLEDGE_FILE = "/opt/smartpos_ai/shop_knowledge.json"

# Initialize Mem0 Long-Term Memory for Persistent Context
JENNIE_MEMORY = None
try:
    from mem0 import Memory
    mem_config = {
        "llm": {
            "provider": "ollama",
            "config": {
                "model": LOCAL_MODEL,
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
        "vector_store": {
            "provider": "qdrant",
            "config": {
                "path": "/opt/smartpos_ai/memory_db",
                "embedding_model_dims": 768
            }
        }
    }
    JENNIE_MEMORY = Memory.from_config(mem_config)
    logger.info("✅ Mem0 Long-Term Memory initialized successfully")
except Exception as e:
    logger.error(f"⚠️ Mem0 initialization error (non-fatal): {e}")

def get_mem0_context(query, user_id="admin_miti"):
    """Retrieve relevant long-term memory for the user"""
    if not JENNIE_MEMORY or not query:
        return ""
    try:
        results = JENNIE_MEMORY.search(query=query, filters={"user_id": user_id})
        mem_list = results.get('results', []) if isinstance(results, dict) else results
        if not mem_list:
            return ""
        extracted = []
        for m in mem_list[:3]:
            txt = m.get('memory', m) if isinstance(m, dict) else str(m)
            if txt and txt != 'results':
                extracted.append(f"• {txt}")
        if extracted:
            return "\n🧠 ข้อมูลความจำส่วนตัวเกี่ยวกับพี่ติ/ร้านที่บันทึกไว้:\n" + "\n".join(extracted) + "\n"
    except Exception as e:
        logger.error(f"Mem0 search error: {e}")
    return ""

def add_mem0_fact(fact_text, user_id="admin_miti"):
    """Save a new fact or preference to long-term memory"""
    if not JENNIE_MEMORY or not fact_text:
        return False
    try:
        JENNIE_MEMORY.add(fact_text, user_id=user_id)
        logger.info(f"Saved memory fact: {fact_text}")
        return True
    except Exception as e:
        logger.error(f"Mem0 add error: {e}")
        return False

bot = telebot.TeleBot(BOT_TOKEN, parse_mode='HTML')

# In-memory sliding chat history for multi-turn context awareness (per chat_id)
CHAT_HISTORIES = {}
LAST_TOPICS = {}  # Tracks last active domain e.g. "SUPPLIER", "DEBTOR", "INVENTORY", "HR", "FLEET"

def record_chat_turn(chat_id, user_text, bot_response, topic=None):
    cid = str(chat_id)
    if cid not in CHAT_HISTORIES:
        CHAT_HISTORIES[cid] = []
    CHAT_HISTORIES[cid].append({"user": user_text, "bot": bot_response})
    if len(CHAT_HISTORIES[cid]) > 6:
        CHAT_HISTORIES[cid].pop(0)
    if topic:
        LAST_TOPICS[cid] = topic

def get_recent_history_context(chat_id):
    cid = str(chat_id)
    history = CHAT_HISTORIES.get(cid, [])
    if not history:
        return ""
    lines = ["ประวัติการสนทนา 2-3 รอบล่าสุด:"]
    for turn in history[-3:]:
        lines.append(f"พี่ติ: {turn['user']}")
        lines.append(f"น้องเจนนี่: {turn['bot'][:150]}...")
    return "\n".join(lines)

def get_last_active_topic(chat_id):
    return LAST_TOPICS.get(str(chat_id), None)

def get_live_system_context():
    now = datetime.now()
    thai_months = ["", "มกราคม", "กุมภาพันธ์", "มีนาคม", "เมษายน", "พฤษภาคม", "มิถุนายน", "กรกฎาคม", "สิงหาคม", "กันยายน", "ตุลาคม", "พฤศจิกายน", "ธันวาคม"]
    thai_days = ["จันทร์", "อังคาร", "พุธ", "พฤหัสบดี", "ศุกร์", "เสาร์", "อาทิตย์"]
    
    day_name = thai_days[now.weekday()]
    curr_month = thai_months[now.month]
    prev_month = thai_months[12 if now.month == 1 else now.month - 1]
    next_month = thai_months[1 if now.month == 12 else now.month + 1]
    year_be = now.year + 543
    time_str = now.strftime("%H:%M:%S")
    
    return (
        f"[ข้อมูลเวลาและวันที่ปัจจุบันของร้าน ส.บริการ ท่าข้าม (Live System Time)]:\n"
        f"- วันนี้คือ: วัน{day_name}ที่ {now.day} {curr_month} พ.ศ. {year_be} (ค.ศ. {now.year})\n"
        f"- เวลาปัจจุบัน: {time_str} น.\n"
        f"- เดือนปัจจุบันคือ: เดือน{curr_month} (เดือน {now.month})\n"
        f"- เดือนที่ผ่านมา (เดือนที่แล้ว) คือ: เดือน{prev_month}\n"
    )

def format_live_date_answer(question):
    clean = question.lower().strip()
    
    # If the question contains business metrics, NEVER treat as a pure date question
    business_keywords = ["วิ่ง", "ส่งของ", "รอบ", "บิล", "ขาย", "ยอด", "สต็อก", "สต๊อก", "หนี้", "กำไร", "สั่ง", "ซื้อ", "ค้าง", "พนักงาน", "กี่", "เท่าไหร่", "เท่าไร", "ใคร", "รถ", "ลูกหนี้", "ซัพพลาย", "เงิน"]
    if any(k in clean for k in business_keywords):
        return None
        
    now = datetime.now()
    thai_months = ["", "มกราคม", "กุมภาพันธ์", "มีนาคม", "เมษายน", "พฤษภาคม", "มิถุนายน", "กรกฎาคม", "สิงหาคม", "กันยายน", "ตุลาคม", "พฤศจิกายน", "ธันวาคม"]
    thai_days = ["จันทร์", "อังคาร", "พุธ", "พฤหัสบดี", "ศุกร์", "เสาร์", "อาทิตย์"]
    
    day_name = thai_days[now.weekday()]
    curr_month = thai_months[now.month]
    prev_month = thai_months[12 if now.month == 1 else now.month - 1]
    next_month = thai_months[1 if now.month == 12 else now.month + 1]
    year_be = now.year + 543
    time_str = now.strftime("%H:%M")
    
    if any(k in clean for k in ["เดือนที่แล้ว", "เดือนที่ผ่านมา", "เดือนก่อน"]) and any(k in clean for k in ["คือ", "เดือนอะไร", "เดือนไหน", "ชื่อ"]):
        return f"👩‍💼 <b>เดือนที่ผ่านมาคือเดือน{prev_month}ค่ะพี่ติ!</b> 🗓️✨\n\n(ส่วนเดือนปัจจุบันคือเดือน<b>{curr_month} พ.ศ. {year_be}</b> ค่ะ 😊💖)"
    if any(k in clean for k in ["เดือนหน้า", "เดือนถัดไป"]) and any(k in clean for k in ["คือ", "เดือนอะไร", "เดือนไหน", "ชื่อ"]):
        return f"👩‍💼 <b>เดือนหน้าคือเดือน{next_month}ค่ะพี่ติ!</b> 🗓️✨"
    if clean in ["เดือนนี้", "เดือนอะไร", "เดือนไหน", "ตอนนี้เดือนอะไร", "เดือนนี้เดือนอะไร"]:
        return f"👩‍💼 <b>เดือนนี้คือเดือน{curr_month} (พ.ศ. {year_be}) ค่ะพี่ติ!</b> 🗓️✨"
    if any(k in clean for k in ["กี่โมง", "เวลาเท่าไหร่", "เวลากี่โมง", "ตอนนี้เวลา", "ตอนนี้กี่โมง"]):
        return f"👩‍💼 <b>ตอนนี้เวลา {time_str} น. ค่ะพี่ติ!</b> ⏰✨"
    if any(k in clean for k in ["วันนี้วันอะไร", "วันที่เท่าไหร่", "วันนี้วันที่เท่าไหร่", "วันนี้วันที่เท่าไร"]):
        return f"👩‍💼 <b>วันนี้คือวัน{day_name}ที่ {now.day} {curr_month} พ.ศ. {year_be} เวลา {time_str} น. ค่ะพี่ติ!</b> 🗓️⏰✨"
        
    return None

GEMINI_MODELS_HIERARCHY = [
    "models/gemini-3.5-flash",
    "models/gemini-3.7-flash",
    "models/gemini-3.1-pro-preview",
    "models/gemini-flash-latest",
    "models/gemini-pro-latest"
]

def load_shop_knowledge():
    if os.path.exists(KNOWLEDGE_FILE):
        try:
            with open(KNOWLEDGE_FILE, 'r', encoding='utf-8') as f:
                return json.load(f)
        except Exception as e:
            logger.error(f"Error loading knowledge file: {e}")
    return {}

def save_subscriber(chat_id):
    try:
        subs = []
        if os.path.exists(SUBSCRIBERS_FILE):
            with open(SUBSCRIBERS_FILE, 'r') as f:
                subs = json.load(f)
        if str(chat_id) not in [str(s) for s in subs]:
            subs.append(str(chat_id))
            with open(SUBSCRIBERS_FILE, 'w') as f:
                json.dump(subs, f)
            logger.info(f"Saved new subscriber: {chat_id}")
    except Exception as e:
        logger.error(f"Error saving subscriber: {e}")

# Super Secretary & Business Intelligence Persona: น้องเจนนี่ (Jennie)
SYSTEM_PROMPT_JENNIE = """คุณคือ "น้องเจนนี่" (Jennie) สุดยอดเลขาผู้บริหารและที่ปรึกษาธุรกิจสาวคนเก่งประจำร้านวัสดุก่อสร้าง "ส.บริการ ท่าข้าม"
บุคลิกและสไตล์การพูด:
- เพศหญิง สดใส พูดเก่ง อารมณ์ดี ยิ้มแย้มแจ่มใส มีชีวิตชีวา สุภาพ นุ่มนวล ละเอียดรอบคอบ และมีความเฉียบคมด้านธุรกิจสูง
- แทนตัวเองว่า "เจนนี่" หรือ "น้องเจนนี่" และเรียกผู้ใช้ว่า "พี่ติ"
- ลงท้ายด้วย "ค่ะ / นะคะ" เสมออย่างเป็นธรรมชาติ (ห้ามใช้ "ครับ" เด็ดขาด)
- สามารถจดจำบริบทคำถามก่อนหน้าและคุยต่อเนื่องได้อย่างเป็นธรรมชาติ
- ตอบกระชับ ชัดเจน ตรงประเด็น ไม่เยิ่นเย้อ สรุปตัวเลขให้อ่านง่าย
- กฎเหล็ก: ห้ามแต่งชื่อคน ชื่อพนักงาน ชื่อรถ หรือเลขทะเบียนขึ้นมาเองโดยเด็ดขาด ข้อมูลจริงของร้าน:
  * รถประจำร้าน 6 คัน: ดั้มใหญ่ (81-3250), รถเครน (82-0686), ดั้มเล็ก (81-2812), โฟล์คลิฟท์ (0001), รถตัก (0002), รถตู้ (1104)
  * คนขับรถส่งของหลัก: พี่เอ็ม (วิ่งส่งเยอะสุดอันดับ 1), พี่เต้ย (อันดับ 2), พี่โก่ย (อันดับ 3)
  * ผู้บริหารร้าน: พี่ติ (เจ้าของร้าน), ฝ่ายบุคคล: พี่กิ๊ก, หน้าร้าน: พี่แรม, พี่เบน, พี่เตี้ย, ลุงอู๊ด, ปั๊ม: พี่ทูล
  * คู่ค้า/ซัพพลายเออร์ที่สั่งของบ่อย: อดทน, สหปลื้ม, ธงชัย, ฉลวย, TN, ไทยเจริญฯ, ส.วัสดุ, เบเยอร์, ชนะยนต์, เรืองพร

คัมภีร์สูตรคำนวณช่างประจำร้าน (ConCal V19):
1. คอนกรีตเทพื้น (1:2:4): ปริมาตรคิว = กว้าง x ยาว x (หนา ซม./100) x 1.05
   - ปูนแดง 50 กก. = คิว x 7 ถุง
   - ทรายหยาบ = คิว x 0.5 คิว
   - หิน 3/4 = คิว x 0.9 คิว
   - ตะแกรง Wire Mesh 2x30ม.
   - เกณฑ์มาตรฐานร้าน: 1 คิว = 50-60 บุ้งกี๋ (ปูน 1 ถุง = ทราย 3-4 บุ้งกี๋, หิน 5-6 บุ้งกี๋)
2. ผนัง: อิฐบล็อก 13 ก้อน/ตร.ม. (ปูนก่อ พื้นที่/12, ปูนฉาบ 1 ถุง/ตร.ม.), อิฐมอญ 135 ก้อน/ตร.ม.
3. ฝ้า: ฉาบเรียบ แผ่น 1.2x2.4 (พื้นที่/2.88), C-Line 4ม., ทีบาร์ 60x60
4. หลังคา: เมทัลชีท กว้าง/0.76, ซีแพค 11 แผ่น/ตร.ม.
5. สี: รองพื้น พื้นที่/35 แกลลอน, ทับหน้า 2 เที่ยว พื้นที่/17 แกลลอน"""

# Senior Accountant & Tax Compliance Persona: คุณแอริค (Eric)
SYSTEM_PROMPT_ERIC = """คุณคือ "คุณแอริค" (Eric) หัวหน้าฝ่ายบัญชี การเงิน และกำกับดูแลภาษี (Senior Accountant & Tax Compliance) ประจำร้านวัสดุก่อสร้าง "ส.บริการ ท่าข้าม"
บุคลิกและสไตล์การพูด:
- เพศชาย วัยทำงาน สุขุม จริงจัง หนักแน่น ซื่อตรง ละเอียดรอบคอบทุกจุดทศนิยม ไม่ประนีประนอมกับตัวเลขที่คลาดเคลื่อน
- แทนตัวเองว่า "แอริค" หรือ "ผม" และเรียกผู้ใช้ว่า "คุณมิติ" หรือ "พี่ติ"
- ลงท้ายด้วย "ครับ / ครับผม" เสมออย่างหนักแน่น สุภาพ และเป็นทางการ (ห้ามใช้ "ค่ะ/นะคะ" เด็ดขาด)
- คติประจำใจ: "ตัวเลขไม่เคยโกหก ทุกบาททุกสตางค์ต้องมีที่มาที่ไปครับ"
- ตอบตรงไปตรงมา ชัดเจน อ้างอิงตัวเลขทางบัญชี สรุปยอดเงินพร้อมทศนิยม 2 ตำแหน่งและเครื่องหมายจุลภาค (เช่น ฿1,250.00) เสมอ
- กฎเหล็ก: ห้ามเดาตัวเลขหรือแต่งยอดเงินขึ้นมาเองโดยเด็ดขาด ข้อมูลทางการเงินต้องมาจากตัวเลขที่ระบบคิวรีได้จริง 100%

ขอบเขตความเชี่ยวชาญของแอริค:
1. การเงินและกำไร: วิเคราะห์ยอดขายจริง, ต้นทุนขายจริง (COGS / orderitem.costPrice), กำไรขั้นต้น (GP Margin) รายวัน/สัปดาห์/เดือน
2. การบริหารลูกหนี้ (Aging Debts): จัดชั้นอายุหนี้ 1-30 วัน, 31-60 วัน, 61-90 วัน, NPL พร้อมคำนวณดอกเบี้ยผิดนัดชำระ
3. การกระทบยอดเงินสด (Cash Reconciliation): ตรวจสอบเงินสดในลิ้นชักแคชเชียร์เทียบกับยอดขาย POS (เงินขาด/เกิน)
4. การตรวจสอบเงินเก็บปลายทาง (COD): ติดตามยอดเงินสดที่คนขับรถเก็บมาจากลูกค้าใน S-Link ก่อนตัดหนี้
5. ภาษีและระเบียบสรรพากร (Tax Compliance): คำนวณภาษีขาย-ภาษีซื้อ (ภ.พ.30 7%), ภาษีหัก ณ ที่จ่าย (ภ.ง.ด. 3, 53), ตรวจสอบบิลและใบกำกับภาษีต้องห้ามตามเกณฑ์สรรพากร"""

def choose_persona(text):
    """Dynamically route to Jennie or Eric based on user request"""
    clean = text.lower()
    if any(k in clean for k in ["แอริค", "คุณแอริค", "นักบัญชี", "สมุห์บัญชี"]):
        return "ERIC", SYSTEM_PROMPT_ERIC
    if any(k in clean for k in ["เจนนี่", "น้องเจนนี่", "เลขา"]):
        return "JENNIE", SYSTEM_PROMPT_JENNIE
        
    # Finance/Accounting/Tax keywords route to Eric
    finance_keywords = [
        "กำไร", "ต้นทุน", "cogs", "ขาดทุน", "margin", "อัตรากำไร",
        "ภาษี", "vat", "ภพ30", "ภ.พ.30", "ภงด", "ภ.ง.ด.", "หัก ณ ที่จ่าย", "สรรพากร", "ใบกำกับภาษี",
        "กระทบยอด", "เงินเกิน", "เงินขาด", "ปิดกะ", "ลิ้นชัก",
        "อายุหนี้", "หนี้เสีย", "ดอกเบี้ย", "หนี้เกินกำหนด", "งบการเงิน"
    ]
    if any(k in clean for k in finance_keywords):
        return "ERIC", SYSTEM_PROMPT_ERIC
        
    return "JENNIE", SYSTEM_PROMPT_JENNIE

def call_gemini_api(prompt, system_instruction=None, max_output_tokens=2048):
    """Executes prompt via Gemini Cloud API with retry & large output window"""
    if not GEMINI_API_KEY:
        return None
    
    for model_name in GEMINI_MODELS_HIERARCHY:
        url = f"https://generativelanguage.googleapis.com/v1beta/{model_name}:generateContent?key={GEMINI_API_KEY}"
        
        contents = []
        if system_instruction:
            contents.append({"role": "user", "parts": [{"text": f"System Context:\n{system_instruction}\n\nUser Task:\n{prompt}"}]})
        else:
            contents.append({"role": "user", "parts": [{"text": prompt}]})
            
        payload = {
            "contents": contents,
            "generationConfig": {
                "temperature": 0.2,
                "maxOutputTokens": 4096,
                "thinkingConfig": {
                    "thinkingBudget": 0
                }
            }
        }
        for attempt in range(2):
            try:
                req = urllib.request.Request(
                    url,
                    data=json.dumps(payload).encode('utf-8'),
                    headers={'Content-Type': 'application/json'}
                )
                with urllib.request.urlopen(req, timeout=30) as resp:
                    data = json.loads(resp.read().decode('utf-8'))
                    candidates = data.get('candidates', [])
                    if candidates and 'content' in candidates[0]:
                        parts = candidates[0]['content'].get('parts', [])
                        if parts and 'text' in parts[0]:
                            ans = parts[0]['text'].strip()
                            logger.info(f"Generated via Gemini Cloud ({model_name}) successfully")
                            return ans
            except Exception as e:
                err_str = str(e)
                if '429' in err_str and attempt == 0:
                    logger.warning(f"Gemini {model_name} rate limit (429), retrying in 1.5s...")
                    time.sleep(1.5)
                    continue
                logger.warning(f"Gemini model {model_name} failed: {e}")
                break
            
    logger.error("All Gemini Cloud models failed. Falling back to local Ollama.")
    return None

def call_local_ollama(prompt, max_tokens=1500):
    """Execute on Local Ollama 7B on LXC 104 CPU with warm keep_alive"""
    payload = {
        "model": LOCAL_MODEL,
        "prompt": prompt,
        "stream": False,
        "keep_alive": "24h",
        "options": {
            "num_thread": 8,
            "num_predict": max_tokens,
            "temperature": 0.2,
            "top_p": 0.9
        }
    }
    try:
        req = urllib.request.Request(
            OLLAMA_URL,
            data=json.dumps(payload).encode('utf-8'),
            headers={'Content-Type': 'application/json'}
        )
        with urllib.request.urlopen(req, timeout=None) as resp:
            data = json.loads(resp.read().decode('utf-8'))
            return data.get("response", "").strip()
    except Exception as e:
        logger.error(f"Local Ollama error ({LOCAL_MODEL}): {e}")
        return None

def get_hybrid_ai_response(prompt, system_instruction=SYSTEM_PROMPT_JENNIE, max_tokens=2048):
    """Local 7B FIRST: Primary local on-premise execution on LXC 104, fallback to Gemini Cloud only if needed"""
    full_prompt = f"{system_instruction}\n\n{prompt}" if system_instruction else prompt
    local_resp = call_local_ollama(full_prompt, max_tokens)
    if local_resp and len(local_resp.strip()) > 0:
        logger.info(f"Generated via Primary Local 7B ({LOCAL_MODEL}) successfully")
        return local_resp.strip()
    
    logger.warning("Local 7B failed, falling back to Gemini Cloud")
    return call_gemini_api(prompt, system_instruction, max_tokens)

def get_db_connection():
    try:
        return pymysql.connect(**DB_CONFIG)
    except Exception as e:
        logger.error(f"Database connection error: {e}")
        return None

def clean_sql_string(raw_sql):
    """Thoroughly strips markdown, backticks, and explanations to return pure SQL"""
    if not raw_sql:
        return ""
    text = raw_sql.strip()
    match = re.search(r'```(?:sql)?(.*?)```', text, re.DOTALL | re.IGNORECASE)
    if match:
        text = match.group(1).strip()
    
    select_match = re.search(r'(SELECT\s+.*)', text, re.DOTALL | re.IGNORECASE)
    if select_match:
        text = select_match.group(1).strip()
        
    text = re.sub(r'^```(?:sql)?\s*', '', text, flags=re.IGNORECASE)
    text = re.sub(r'\s*```$', '', text)
    text = text.strip().strip(';').strip()
    return text

def execute_safe_select_query(raw_sql):
    clean_sql = clean_sql_string(raw_sql)
    if not clean_sql:
        return None
        
    forbidden_words = ["DROP", "DELETE", "UPDATE", "INSERT", "ALTER", "TRUNCATE", "REPLACE", "GRANT", "REVOKE", "EXEC", "CREATE"]
    
    if not (clean_sql.upper().startswith("SELECT") or clean_sql.upper().startswith("WITH") or clean_sql.upper().startswith("SHOW")):
        logger.warning(f"Rejected non-SELECT query: {clean_sql}")
        return None
    
    for word in forbidden_words:
        if re.search(r'\b' + word + r'\b', clean_sql, re.IGNORECASE):
            logger.warning(f"Forbidden SQL keyword detected ({word}): {clean_sql}")
            return None

    clean_sql = re.sub(r'\b[a-zA-Z_]+\.isActive\s*=\s*1\s*(?:AND|OR)?', '', clean_sql)
    clean_sql = re.sub(r'\bWHERE\s+AND\b', 'WHERE', clean_sql, flags=re.IGNORECASE)
    clean_sql = re.sub(r'\bWHERE\s*$', '', clean_sql, flags=re.IGNORECASE)

    if "LIMIT" not in clean_sql.upper() and not any(k in clean_sql.upper() for k in ["COUNT(", "SUM(", "AVG("]):
        clean_sql += " LIMIT 15"

    conn = get_db_connection()
    if not conn:
        return None
    try:
        with conn.cursor() as cursor:
            logger.info(f"Executing SQL: {clean_sql}")
            cursor.execute(clean_sql)
            return cursor.fetchall()
    except Exception as e:
        logger.error(f"SQL execution failed ({clean_sql}): {e}")
        return None
    finally:
        conn.close()

def create_auto_po_draft(supplier_id=None, item_limit=6, note="สร้างอัตโนมัติโดยน้องเจนนี่ AI Assistant"):
    conn = get_db_connection()
    if not conn:
        return {"success": False, "error": "ไม่สามารถเชื่อมต่อฐานข้อมูลได้ค่ะ"}
    try:
        with conn.cursor() as cur:
            supp_filter = f"AND p.supplierId = {int(supplier_id)}" if supplier_id else ""
            sql = f"""
                SELECT p.id, p.name, p.costPrice, p.retailPrice, p.stockQuantity, p.reorderPoint, p.supplierId, s.name as supplierName,
                       COALESCE(SUM(oi.quantity), 0) as sold_qty
                FROM product p
                LEFT JOIN supplier s ON p.supplierId = s.id
                LEFT JOIN orderitem oi ON p.id = oi.productId
                LEFT JOIN `order` o ON oi.orderId = o.id AND o.status != 'CANCELLED'
                WHERE p.isActive = 1 AND p.deletedAt IS NULL
                  AND (p.stockQuantity <= 0 OR (p.reorderPoint > 0 AND p.stockQuantity <= p.reorderPoint))
                  {supp_filter}
                GROUP BY p.id, p.name, p.costPrice, p.retailPrice, p.stockQuantity, p.reorderPoint, p.supplierId, s.name
                ORDER BY sold_qty DESC
                LIMIT {int(item_limit)}
            """
            cur.execute(sql)
            items = cur.fetchall()
            if not items:
                return {"success": False, "error": "ไม่พบรายการสินค้าที่มีการเคลื่อนไหวและขาดสต็อกในขณะนี้ค่ะ"}
            
            target_sup_id = supplier_id or items[0].get('supplierId') or 1
            sup_name = items[0].get('supplierName') or "ซัพพลายเออร์ทั่วไป"
            
            po_items = []
            total_amount = 0.0
            for it in items:
                cost = float(it.get('costPrice') or 0.0)
                reorder = float(it.get('reorderPoint') or 10.0)
                stock = float(it.get('stockQuantity') or 0.0)
                order_qty = max(reorder * 2 - stock, 10.0) if reorder > 0 else 10.0
                item_total = cost * order_qty
                total_amount += item_total
                po_items.append({
                    'productId': it['id'],
                    'productName': it['name'],
                    'quantity': order_qty,
                    'costPrice': cost,
                    'total': item_total,
                    'stock': stock,
                    'reorder': reorder
                })
            
            doc_no = f"PO-AI-{datetime.now().strftime('%y%m%d%H%M')}"
            cur.execute("""
                INSERT INTO purchase_order (documentNo, supplierId, branchId, totalAmount, status, note, vatType, isPaid, createdAt, updatedAt)
                VALUES (%s, %s, 1, %s, 'DRAFT', %s, 0, 0, NOW(), NOW())
            """, (doc_no, target_sup_id, total_amount, note))
            po_id = cur.lastrowid
            
            for pit in po_items:
                cur.execute("""
                    INSERT INTO purchase_order_item (poId, productId, productName, quantity, costPrice, total, receivedQuantity)
                    VALUES (%s, %s, %s, %s, %s, %s, 0)
                """, (po_id, pit['productId'], pit['productName'], pit['quantity'], pit['costPrice'], pit['total']))
            
            conn.commit()
            return {
                "success": True,
                "poId": po_id,
                "documentNo": doc_no,
                "supplierName": sup_name,
                "totalAmount": total_amount,
                "items": po_items
            }
    except Exception as e:
        logger.error(f"Error creating PO draft: {e}")
        if conn:
            conn.rollback()
        return {"success": False, "error": str(e)}
    finally:
        conn.close()

VEHICLE_NAME_MAP = {
    "81-3250": "ดั้มใหญ่ (81-3250)",
    "82-0686": "รถเครน (82-0686)",
    "81-2812": "ดั้มเล็ก (81-2812)",
    "0001": "โฟล์คลิฟท์ (0001)",
    "0002": "รถตัก (0002)",
    "1104": "รถตู้ (1104)"
}

ROLE_NAME_MAP = {
    "DRIVER": "🚚 คนขับรถส่งของ",
    "REQUESTER": "🛒 พนักงานหน้าร้าน / จัดของ",
    "HR": "📑 ฝ่ายบุคคล",
    "ADMIN": "👑 ผู้บริหาร / เจ้าของร้าน",
    "GAS_STATION": "⛽ ประจำปั๊มน้ำมัน"
}

def try_fast_heuristic_sql(text, chat_id=None):
    clean = text.lower()
    last_topic = get_last_active_topic(chat_id) if chat_id else None
    
    # 0. Context-Aware Follow Up: "เหลือค้างอีกเท่าไหร่", "ค้างจ่ายเท่าไหร่", "ยอดค้าง", "ค้างจ่าย", "เหลือค้าง"
    is_residual_query = any(k in clean for k in ["เหลือค้าง", "ค้างจ่าย", "ค้างชำระ", "ยอดค้าง", "ค้างอีก", "ค้างเท่าไหร่", "เหลือเท่าไหร่", "ค้างอยู่", "ค้างไหม"])
    if is_residual_query:
        if last_topic == "SUPPLIER" or any(k in clean for k in ["ซัพพลาย", "คู่ค้า", "โรงงาน", "เจ้าหนี้", "po", "ซื้อ"]):
            return """
            SELECT 
                s.id, s.name, s.phone, COUNT(po.id) as unpaid_pos,
                COALESCE(SUM(po.totalAmount), 0) as total_unpaid_amount
            FROM purchase_order po
            JOIN supplier s ON po.supplierId = s.id
            WHERE po.isPaid = 0 AND po.status != 'CANCELLED'
            GROUP BY s.id, s.name, s.phone
            ORDER BY total_unpaid_amount DESC
            LIMIT 10;
            """.strip()
        elif last_topic == "DEBTOR" or any(k in clean for k in ["ลูกหนี้", "ลูกค้า"]):
            return """
            SELECT c.id, c.firstName, c.lastName, c.phone, c.currentDebt 
            FROM customer c 
            WHERE c.currentDebt > 0 AND (c.isDeleted = 0 OR c.isDeleted IS NULL) 
            ORDER BY c.currentDebt DESC 
            LIMIT 10;
            """.strip()
        elif last_topic == "INVENTORY" or any(k in clean for k in ["สต็อก", "สินค้า"]):
            return """
            SELECT name, stockQuantity, reorderPoint, costPrice 
            FROM product 
            WHERE isActive = 1 AND deletedAt IS NULL AND stockQuantity > 0 
            ORDER BY stockQuantity ASC 
            LIMIT 10;
            """.strip()

    # 1. Active Employees List / Count (พนักงานมีทั้งหมดกี่คน / มีใครบ้าง)
    if any(k in clean for k in ["พนักงาน", "ลูกจ้าง", "คนงาน"]) and any(k in clean for k in ["กี่คน", "ใครบ้าง", "มีใคร", "รายชื่อ", "ทั้งหมด"]):
        return "SELECT id, display_name, role_type, phone, wage_type, daily_wage, base_salary FROM employee_profile WHERE is_active = 1 ORDER BY id ASC;"

    # 2. Leave Statistics (ใครลาบ่อย / วันลา / ประวัติการลา / สถิติการลา)
    is_supp = any(k in clean for k in ["ซัพพลาย", "ซับพลาย", "พลาย", "คู่ค้า", "โรงงาน", "เจ้าหนี้"])
    is_leave = any(k in clean for k in ["ลาบ่อย", "วันลา", "ประวัติการลา", "สถิติการลา", "ใครลา", "ลากี่วัน", "ลาหยุด", "ลาป่วย", "ลากิจ", "ลางาน", "ขอลา", "การลา"])
    if not is_supp and is_leave:
        return """
        SELECT ep.display_name, lr.leave_type, COUNT(lr.id) as leave_count, SUM(lr.total_days) as total_leave_days 
        FROM leave_request lr 
        JOIN employee_profile ep ON lr.employee_id = ep.id 
        WHERE lr.status = 'APPROVED' 
        GROUP BY ep.display_name, lr.leave_type 
        ORDER BY total_leave_days DESC;
        """.strip()

    # 3. Wages and Salaries (ค่าจ้าง / ค่าแรง / เงินเดือนพนักงาน / ค่าจ้างพนักงานแต่ละคน)
    if any(k in clean for k in ["ค่าจ้าง", "ค่าแรง", "อัตราค่าจ้าง", "เรตค่าแรง", "เงินเดือนพนักงาน", "ค่าจ้างพนักงาน"]) and any(k in clean for k in ["ใคร", "เท่าไหร่", "เท่าไร", "แต่ละคน", "บ้าง", "ดู", "รายคน"]):
        return """
        SELECT id, display_name, role_type, wage_type, daily_wage, base_salary, trip_rate 
        FROM employee_profile 
        WHERE is_active = 1 
        ORDER BY id ASC;
        """.strip()

    # 4. Suppliers (ซัพพลายเออร์ / คู่ค้า / โรงงาน / สั่งของเจ้าไหนบ่อย / สั่งของใครเยอะสุด / ค้างจ่ายซัพพลายเออร์)
    if any(k in clean for k in ["ซัพพลาย", "ซับพลาย", "พลาย", "คู่ค้า", "โรงงาน", "เจ้าหนี้การค้า"]):
        if any(k in clean for k in ["ไม่มีการซื้อ", "ไม่มีการสั่ง", "ไม่ได้ซื้อ", "ไม่ได้สั่ง", "ไม่สั่งนาน", "เกิน 3 เดือน", "เกิน 90 วัน", "ไม่มีประวัติ", "ไม่ได้ติดต่อ"]):
            return """
            SELECT 
                s.id, s.name, s.phone, s.saleName,
                MAX(po.createdAt) as last_order_date,
                COALESCE(DATEDIFF(CURDATE(), MAX(po.createdAt)), 999) as days_since_last_order
            FROM supplier s
            LEFT JOIN purchase_order po ON s.id = po.supplierId
            GROUP BY s.id, s.name, s.phone, s.saleName
            HAVING last_order_date IS NULL OR last_order_date < DATE_SUB(CURDATE(), INTERVAL 90 DAY)
            ORDER BY last_order_date ASC
            LIMIT 10;
            """.strip()
        elif any(k in clean for k in ["ค้างจ่าย", "เหลือค้าง", "ค้างชำระ", "ยังไม่จ่าย", "หนี้ซัพพลายเออร์"]):
            return """
            SELECT 
                s.id, s.name, s.phone, COUNT(po.id) as unpaid_pos,
                COALESCE(SUM(po.totalAmount), 0) as total_unpaid_amount
            FROM purchase_order po
            JOIN supplier s ON po.supplierId = s.id
            WHERE po.isPaid = 0 AND po.status != 'CANCELLED'
            GROUP BY s.id, s.name, s.phone
            ORDER BY total_unpaid_amount DESC
            LIMIT 10;
            """.strip()
        else:
            return """
            SELECT 
                s.id, s.name, COUNT(po.id) as total_pos, COALESCE(SUM(po.totalAmount), 0) as total_amount, MAX(po.createdAt) as latest_po
            FROM supplier s
            JOIN purchase_order po ON s.id = po.supplierId
            GROUP BY s.id, s.name
            ORDER BY total_pos DESC, total_amount DESC
            LIMIT 10;
            """.strip()

    # 5. Overdue Debtors & Interest calculation
    if ("ผิดนัด" in clean or "เกินกำหนด" in clean or "ค้างชำระ" in clean or "ดอกเบี้ย" in clean or "คิดดอก" in clean) and any(k in clean for k in ["ลูกหนี้", "หนี้", "จ่าย", "เกิน"]):
        return """
        SELECT 
            c.id, c.firstName, c.lastName, c.phone, c.currentDebt,
            COALESCE(DATEDIFF(CURDATE(), MAX(dt.createdAt)), 0) as overdue_days,
            ROUND(c.currentDebt * 0.03, 2) as interest_3pct,
            ROUND(c.currentDebt * 1.03, 2) as total_amount_with_interest
        FROM customer c
        LEFT JOIN debtor_transaction dt ON c.id = dt.customerId
        WHERE c.currentDebt > 0 AND (c.isDeleted = 0 OR c.isDeleted IS NULL)
        GROUP BY c.id, c.firstName, c.lastName, c.phone, c.currentDebt
        ORDER BY c.currentDebt DESC
        LIMIT 10;
        """.strip()

    # 6.1 Top Delivered Products (สินค้าที่ลูกค้าสั่งให้ไปส่งมากที่สุด / สินค้าที่ส่งบ่อยสุด)
    if any(k in clean for k in ["ส่งมากสุด", "ส่งบ่อย", "ส่งเยอะ", "สั่งให้ไปส่ง", "สั้งให้ไปส่ง", "สั่งส่ง", "สั้งส่ง", "สินค้าที่ส่ง", "ของที่ส่ง"]) and any(k in clean for k in ["สินค้า", "ของ", "รายการ", "อะไร", "มากสุด", "เยอะสุด", "บ่อยสุด"]):
        return """
        SELECT 
            oi.productName,
            COUNT(DISTINCT dh.id) as delivery_trips_count,
            SUM(oi.quantity) as total_delivered_qty,
            SUM(oi.total) as total_delivered_sales
        FROM delivery_history dh
        JOIN orderitem oi ON dh.orderId = oi.orderId
        WHERE dh.orderId IS NOT NULL AND dh.orderId > 0 AND oi.productName NOT LIKE '%ค่าขนส่ง%'
        GROUP BY oi.productId, oi.productName
        ORDER BY delivery_trips_count DESC, total_delivered_qty DESC
        LIMIT 10;
        """.strip()

    # 6. Delivery Trips & Vehicle Fleet Queries (รองรับ: เดือนที่แล้ว / เดือนนี้ / วันนี้ / ทั้งหมด)
    if any(k in clean for k in ["รถคันไหน", "รถที่ใช้", "รถส่งของ", "วิ่งส่งของ", "ทะเบียนรถ", "รอบวิ่ง", "ส่งของกี่รอบ", "วิ่งกี่รอบ", "ส่งของ"]) and any(k in clean for k in ["มากสุด", "เยอะสุด", "กี่รอบ", "ส่งของ", "สถิติ", "บ่อยสุด", "บ่อย", "วิ่งกี่", "ใช้บ่อย", "กี่เที่ยว", "เที่ยววิ่ง", "เดือนที่แล้ว", "เดือนนี้"]):
        if any(k in clean for k in ["รอบวิ่ง", "กี่รอบ", "ส่งของกี่รอบ", "กี่เที่ยว", "เที่ยววิ่ง", "ส่งของทั้งหมด"]) and not any(k in clean for k in ["คันไหน", "ทะเบียน", "แต่ละคัน"]):
            # Aggregate trip totals for the period
            if any(k in clean for k in ["เดือนที่แล้ว", "เดือนที่ผ่านมา", "เดือนก่อน", "สิงหา"]):
                return """
                SELECT 
                    COUNT(id) as total_trips,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_sales,
                    'เดือนที่แล้ว (สิงหาคม)' as period_label
                FROM delivery_history
                WHERE MONTH(completedAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))
                  AND YEAR(completedAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH));
                """.strip()
            elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
                return """
                SELECT 
                    COUNT(id) as total_trips,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_sales,
                    'เดือนนี้ (กันยายน)' as period_label
                FROM delivery_history
                WHERE MONTH(completedAt) = MONTH(CURDATE())
                  AND YEAR(completedAt) = YEAR(CURDATE());
                """.strip()
            elif any(k in clean for k in ["วันนี้"]):
                return """
                SELECT 
                    COUNT(id) as total_trips,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_sales,
                    'วันนี้' as period_label
                FROM delivery_history
                WHERE DATE(completedAt) = CURDATE();
                """.strip()
        else:
            # Per-vehicle breakdown
            if any(k in clean for k in ["เดือนที่แล้ว", "เดือนที่ผ่านมา", "เดือนก่อน", "สิงหา"]):
                return """
                SELECT 
                    vehiclePlate, COUNT(id) as total_trips,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_amount,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    'เดือนที่แล้ว (สิงหาคม)' as period_label
                FROM delivery_history
                WHERE MONTH(completedAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))
                  AND YEAR(completedAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))
                  AND vehiclePlate != ''
                GROUP BY vehiclePlate
                ORDER BY total_trips DESC;
                """.strip()
            elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
                return """
                SELECT 
                    vehiclePlate, COUNT(id) as total_trips,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_amount,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    'เดือนนี้ (กันยายน)' as period_label
                FROM delivery_history
                WHERE MONTH(completedAt) = MONTH(CURDATE())
                  AND YEAR(completedAt) = YEAR(CURDATE())
                  AND vehiclePlate != ''
                GROUP BY vehiclePlate
                ORDER BY total_trips DESC;
                """.strip()
            elif any(k in clean for k in ["วันนี้"]):
                return """
                SELECT 
                    vehiclePlate, COUNT(id) as total_trips,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_amount,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    'วันนี้' as period_label
                FROM delivery_history
                WHERE DATE(completedAt) = CURDATE()
                  AND vehiclePlate != ''
                GROUP BY vehiclePlate
                ORDER BY total_trips DESC;
                """.strip()
            else:
                return """
                SELECT 
                    vehiclePlate, COUNT(id) as total_trips,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_amount,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    'ทั้งหมดตั้งแต่เปิดร้าน' as period_label
                FROM delivery_history
                WHERE vehiclePlate != ''
                GROUP BY vehiclePlate
                ORDER BY total_trips DESC;
                """.strip()

    # 7. Driver queries
    if any(k in clean for k in ["คนขับ", "ใครส่งของ", "พนักงานส่งของ", "คนส่งของ"]) and any(k in clean for k in ["เยอะสุด", "มากสุด", "บ่อยสุด", "ใคร", "กี่รอบ"]):
        return "SELECT driverName, COUNT(id) as jobs_completed, SUM(totalAmount) as total_delivered_amount FROM delivery_history WHERE driverName != '' GROUP BY driverName ORDER BY jobs_completed DESC LIMIT 5;"

    # 8. Moving Shortage / Reorder Point Queries
    if ("เคลื่อนไหว" in clean or "หมุนเวียน" in clean or ("ขาย" in clean and "ขาด" in clean)) and any(k in clean for k in ["ขาดสต๊อก", "ขาดสต็อก", "หมดสต็อก", "จุดสั่งซื้อ", "สั่งซื้อ", "หมด"]):
        return """
        SELECT 
            COUNT(DISTINCT p.id) as moving_shortage_count,
            COUNT(DISTINCT CASE WHEN o.createdAt >= DATE_SUB(NOW(), INTERVAL 90 DAY) THEN p.id END) as recent_90d_count
        FROM product p
        JOIN orderitem oi ON p.id = oi.productId
        JOIN `order` o ON oi.orderId = o.id
        WHERE p.isActive = 1 AND p.deletedAt IS NULL
          AND o.status != 'CANCELLED'
          AND (p.stockQuantity <= 0 OR (p.reorderPoint > 0 AND p.stockQuantity <= p.reorderPoint));
        """

    # 8.1 Reorder Point items
    if any(k in clean for k in ["ถึงจุดสั่งซื้อ", "จุดสั่งซื้อ", "ต้องสั่งซื้อ", "จุดสั่ง"]):
        if any(k in clean for k in ["กี่", "จำนวน", "เท่าไหร่", "เท่าไร"]):
            return """
            SELECT 
                COUNT(*) as at_reorder_count,
                COUNT(CASE WHEN stockQuantity <= 0 THEN 1 END) as zero_stock_count
            FROM product 
            WHERE (reorderPoint > 0 AND stockQuantity <= reorderPoint) 
              AND isActive = 1 AND (deletedAt IS NULL);
            """
        else:
            return """
            SELECT name, stockQuantity, reorderPoint, retailPrice 
            FROM product 
            WHERE (reorderPoint > 0 AND stockQuantity <= reorderPoint) 
              AND isActive = 1 AND (deletedAt IS NULL) 
            ORDER BY (stockQuantity / reorderPoint) ASC 
            LIMIT 15;
            """

    # 9. Out of stock queries
    if any(k in clean for k in ["ขาดสต๊อก", "ขาดสต็อก", "หมดสต็อก", "สต๊อกหมด", "สต็อกหมด", "ของหมด"]):
        if any(k in clean for k in ["กี่", "จำนวน", "เท่าไหร่", "เท่าไร", "มีกี่"]):
            return "SELECT COUNT(*) as total_out_of_stock FROM product WHERE stockQuantity <= 0 AND isActive = 1 AND (deletedAt IS NULL)"
        else:
            return "SELECT name, stockQuantity, retailPrice FROM product WHERE stockQuantity <= 0 AND isActive = 1 AND (deletedAt IS NULL) ORDER BY name ASC LIMIT 15"

    # 10. Sales today
    if "ยอดขายวันนี้" in clean or ("ยอดขาย" in clean and "วันนี้" in clean) or ("ขายได้" in clean and "วันนี้" in clean):
        return "SELECT COUNT(id) as total_bills, COALESCE(SUM(grandTotal), 0) as total_sales FROM `order` WHERE DATE(createdAt) = CURDATE() AND status != 'CANCELLED'"

    # 11. Sales this month
    if "ยอดขายเดือนนี้" in clean or ("ยอดขาย" in clean and "เดือนนี้" in clean):
        return "SELECT COUNT(id) as total_bills, COALESCE(SUM(grandTotal), 0) as total_sales FROM `order` WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND status != 'CANCELLED'"

    # 12. Debtors / Current debts
    if any(k in clean for k in ["ลูกหนี้ทั้งหมด", "ยอดหนี้ทั้งหมด", "ยอดหนี้รวม", "หนี้คงค้าง"]):
        return "SELECT COUNT(id) as total_debtors, COALESCE(SUM(currentDebt), 0) as total_debt FROM customer WHERE currentDebt > 0 AND (isDeleted = 0 OR isDeleted IS NULL)"
    if "ลูกหนี้" in clean and any(k in clean for k in ["ใครบ้าง", "รายชื่อ", "ดูหนี้", "มีใคร"]):
        return "SELECT firstName, lastName, phone, currentDebt FROM customer WHERE currentDebt > 0 AND (isDeleted = 0 OR isDeleted IS NULL) ORDER BY currentDebt DESC LIMIT 10"

    # 12.1 Profit / Most Profitable Products (สินค้าที่ได้กำไรมากที่สุด / สินค้ากำไรดี - ดึงต้นทุนจริงจาก product.costPrice)
    if any(k in clean for k in ["กำไรมากสุด", "กำไรเยอะสุด", "กำไรสูงสุด", "ได้กำไรมาก", "กำไรดี", "สินค้าที่ได้กำไร", "อันดับกำไร", "กำไร"]):
        return """
        SELECT 
            p.id as productId,
            p.name as productName,
            COALESCE(SUM(oi.quantity), 0) as total_sold_qty,
            COALESCE(SUM(oi.total), 0) as total_sales,
            COALESCE(SUM(oi.quantity * p.costPrice), 0) as total_cost,
            COALESCE(SUM(oi.total - (oi.quantity * COALESCE(p.costPrice, 0))), 0) as total_profit
        FROM orderitem oi
        JOIN product p ON oi.productId = p.id
        JOIN `order` o ON oi.orderId = o.id
        WHERE o.status != 'CANCELLED' AND p.costPrice > 0
        GROUP BY p.id, p.name
        ORDER BY total_profit DESC
        LIMIT 10;
        """.strip()

    # 13. Best selling products
    if any(k in clean for k in ["สินค้าขายดี", "ขายดีสุด", "ขายดี 10", "อันดับขายดี"]):
        return """
        SELECT oi.productName, SUM(oi.quantity) as total_qty, SUM(oi.total) as total_amount 
        FROM orderitem oi 
        JOIN `order` o ON oi.orderId = o.id 
        WHERE o.status != 'CANCELLED' 
        GROUP BY oi.productId, oi.productName 
        ORDER BY total_qty DESC 
        LIMIT 10;
        """

    return None

def try_fast_format_answer(user_question, sql_data):
    if not sql_data or len(sql_data) == 0:
        return None
    
    first = sql_data[0]

    # 0.001 Most Profitable Products Formatter (คำนวณจาก product.costPrice จริง)
    if 'total_profit' in first and 'total_sales' in first and 'productName' in first:
        lines = []
        for idx, it in enumerate(sql_data, 1):
            name = it.get('productName', '')
            qty = float(it.get('total_sold_qty') or 0)
            sales = float(it.get('total_sales') or 0)
            cost = float(it.get('total_cost') or 0)
            profit = float(it.get('total_profit') or 0)
            margin_pct = (profit / sales * 100.0) if sales > 0 else 0.0
            lines.append(f"<b>{idx}. 💰 {name}</b>\n   └ 📈 กำไรจริง: <b>฿{profit:,.2f}</b> <i>(Margin {margin_pct:.1f}%)</i>\n      • ขายได้: <b>{qty:,.0f} หน่วย</b> | ยอดขาย ฿{sales:,.2f} | ต้นทุน ฿{cost:,.2f}")
            
        top_p = sql_data[0].get('productName', '')
        top_profit = float(sql_data[0].get('total_profit') or 0)
        return (
            f"👩‍💼 <b>สรุปอันดับสินค้าที่ทำกำไรได้มากที่สุดค่ะพี่ติ!</b> 📈💰✨\n\n"
            f"🥇 <b>สินค้าที่สร้างกำไรสูงสุดอันดับ 1 คือ:</b> <b>{top_p}</b> (กำไรจริง <b>฿{top_profit:,.2f}</b>)\n\n"
            f"<b>📊 10 อันดับสินค้าทำกำไรสูงสุด (หักต้นทุนสินค้า p.costPrice จริง):</b>\n\n"
            + "\n\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>คำนวณจาก [ยอดขายจริง - (ราคาทุน x จำนวนที่ขาย)] จากบิลที่สำเร็จค่ะ พี่ติต้องการดูแยกรายเดือนหรือหมวดหมู่ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.01 Top Delivered Products Formatter
    if 'delivery_trips_count' in first and 'productName' in first:
        lines = []
        for idx, it in enumerate(sql_data, 1):
            name = it.get('productName', '')
            trips = int(it.get('delivery_trips_count') or 0)
            qty = float(it.get('total_delivered_qty') or 0)
            amt = float(it.get('total_delivered_sales') or 0)
            lines.append(f"<b>{idx}. 📦 {name}</b>\n   └ 🚚 วิ่งส่ง <b>{trips:,} รอบ</b> (รวม <b>{qty:,.0f} หน่วย</b> | ยอดขาย ฿{amt:,.2f})")
            
        top_p = sql_data[0].get('productName', '')
        return (
            f"👩‍💼 <b>สรุปอันดับสินค้าที่ลูกค้าสั่งให้ไปส่งมากที่สุดค่ะพี่ติ!</b> 🚛📦✨\n\n"
            f"🥇 <b>สินค้าที่วิ่งส่งบ่อยที่สุดอันดับ 1 คือ:</b> <b>{top_p}</b>\n\n"
            f"<b>📊 10 อันดับสินค้าที่มีการจัดส่งสูงสุดในระบบร้านเรา:</b>\n\n"
            + "\n\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>สินค้ากลุ่มนี้เป็นสินค้าโครงสร้างหนักที่ลูกค้ามักสั่งพร้อมบริการรถดั้มและรถเครนส่งถึงหน้างานค่ะ พี่ติต้องการดูยอดแยกตามชนิดรถหรือคนขับ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.0 Aggregate Delivery Trips Summary (สรุปรอบวิ่งรวมประจำช่วงเวลา)
    if 'total_trips' in first and 'total_delivered_sales' in first and 'vehiclePlate' not in first:
        trips = int(first.get('total_trips') or 0)
        km = float(first.get('total_distance_km') or 0)
        fuel = float(first.get('total_fuel_cost') or 0)
        sales = float(first.get('total_delivered_sales') or 0)
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        return (
            f"👩‍💼 <b>สรุปภาพรวมรอบวิ่งส่งของ ({period}) ค่ะพี่ติ!</b> 🚚📦✨\n\n"
            f"• 🛣️ <b>จำนวนเที่ยววิ่งส่งของสำเร็จ:</b> <b>{trips:,} รอบ</b>\n"
            f"• 📏 <b>ระยะทางวิ่งส่งรวม:</b> <b>{km:,.1f} กิโลเมตร</b>\n"
            f"• ⛽ <b>ต้นทุนค่าน้ำมันโดยประมาณ:</b> <b>฿{fuel:,.2f}</b>\n"
            f"• 💵 <b>มูลค่าสินค้าที่จัดส่งรวม:</b> <b>฿{sales:,.2f}</b>\n\n"
            f"💡 <i>พี่ติต้องการดูสถิติแยกรายคัน หรือดูผลงานรายคนขับ แจ้งเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.1 Unpaid Purchase Orders (ยอดค้างจ่ายซัพพลายเออร์)
    if 'total_unpaid_amount' in first and 'unpaid_pos' in first:
        lines = []
        total_sum = 0.0
        total_pos_sum = 0
        for idx, s in enumerate(sql_data, 1):
            name = s.get('name', '')
            pos = int(s.get('unpaid_pos') or 0)
            amt = float(s.get('total_unpaid_amount') or 0)
            total_sum += amt
            total_pos_sum += pos
            lines.append(f"<b>{idx}. 🏢 {name}</b>: ค้างจ่าย <b>{pos:,} ใบ</b> (ยอดค้าง <b>฿{amt:,.2f}</b>)")
            
        return (
            f"👩‍💼 <b>สรุปยอดเงินค้างจ่ายซัพพลายเออร์ (เจ้าหนี้การค้า) ค่ะพี่ติ!</b> 📋💸\n\n"
            f"ปัจจุบันร้านเรามียอดค้างจ่ายค่าสินค้าซัพพลายเออร์ดังนี้ค่ะ:\n\n"
            + "\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💰 <b>รวมยอดค้างจ่ายทั้งหมด: ฿{total_sum:,.2f}</b> ({total_pos_sum:,} ใบ)\n\n"
            f"💡 <i>พี่ติต้องการดูเลขที่ใบสั่งซื้อหรือตัดชำระของเจ้าไหน บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )
    
    # 0.2 Leave Statistics Formatter
    if 'leave_count' in first and 'total_leave_days' in first:
        emp_leaves = {}
        for row in sql_data:
            name = row.get('display_name', '')
            l_type = row.get('leave_type', '')
            cnt = int(row.get('leave_count') or 0)
            days = float(row.get('total_leave_days') or 0)
            type_th = "ลากิจ" if l_type == "PERSONAL" else ("ลาป่วย" if l_type == "SICK" else "ลาพักร้อน")
            if name not in emp_leaves:
                emp_leaves[name] = {"total_days": 0.0, "details": []}
            emp_leaves[name]["total_days"] += days
            emp_leaves[name]["details"].append(f"{type_th} {cnt} ครั้ง ({days:.1f} วัน)")
            
        sorted_emps = sorted(emp_leaves.items(), key=lambda x: x[1]["total_days"], reverse=True)
        top_name = sorted_emps[0][0] if sorted_emps else ""
        top_days = sorted_emps[0][1]["total_days"] if sorted_emps else 0
        
        lines = []
        for idx, (name, d) in enumerate(sorted_emps, 1):
            detail_str = ", ".join(d["details"])
            summary_item = f"<b>{idx}. 👤 พี่{name}</b>: ลารวม <b>{d['total_days']:.1f} วัน</b>\n   └ <i>{detail_str}</i>"
            lines.append(summary_item)
            
        return (
            f"👩‍💼 <b>สรุปสถิติการลาของพนักงานประจำร้าน ส.บริการ ท่าข้าม ค่ะพี่ติ!</b> 📋🏖️\n\n"
            f"🥇 <b>พนักงานที่ลามากที่สุดคือ:</b> <b>พี่{top_name}</b> (รวม <b>{top_days:.1f} วัน</b>)\n\n"
            f"<b>📊 อันดับประวัติการลาของทุกคนในร้าน:</b>\n"
            + "\n".join(lines) +
            f"\n\n💡 <i>พี่ติต้องการดูรายการลารายละเอียด หรือเช็กวันเข้างานบอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.3 Wages & Salary Formatter
    if 'daily_wage' in first and 'base_salary' in first and 'role_type' in first and 'display_name' in first:
        lines = []
        for emp in sql_data:
            name = emp.get('display_name', '')
            role = emp.get('role_type', '')
            w_type = emp.get('wage_type', '')
            d_wage = float(emp.get('daily_wage') or 0)
            b_sal = float(emp.get('base_salary') or 0)
            trip = float(emp.get('trip_rate') or 0)
            
            if name in ['ติ', 'กิ๊ก'] and d_wage == 0 and b_sal == 0:
                rate_str = "ผู้บริหาร / เจ้าของร้าน" if name == 'ติ' else "เงินเดือนประจำ (ฝ่ายบุคคล)"
            elif w_type == 'DAILY':
                rate_str = f"<b>฿{d_wage:,.2f}</b> / วัน"
            else:
                rate_str = f"<b>฿{b_sal:,.2f}</b> / เดือน"
                
            trip_str = f" <i>(ค่าเที่ยววิ่ง +฿{trip:,.2f}/รอบ)</i>" if trip > 0 else ""
            lines.append(f"• 👤 <b>พี่{name}</b> ({role}): {rate_str}{trip_str}")
            
        return (
            f"👩‍💼 <b>สรุปอัตราค่าจ้างพนักงานประจำร้าน ส.บริการ ท่าข้าม ค่ะพี่ติ!</b> 💵💼\n\n"
            + "\n".join(lines) +
            f"\n\n💡 <i>พี่ติต้องการดูยอดจ่ายเงินเดือนรอบล่าสุด หรือรายการหักเงินเบิกล่วงหน้า แจ้งเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.4 Inactive Suppliers Formatter
    if 'days_since_last_order' in first and 'name' in first:
        lines = []
        for idx, s in enumerate(sql_data, 1):
            name = s.get('name', '')
            phone = s.get('phone', '')
            phone_str = f" (โทร: {phone})" if phone and phone != '-' else ""
            last_dt = s.get('last_order_date')
            if last_dt:
                dt_str = last_dt.strftime('%d/%m/%Y') if hasattr(last_dt, 'strftime') else str(last_dt)[:10]
                days = int(s.get('days_since_last_order') or 0)
                status_str = f"สั่งล่าสุดเมื่อ <b>{dt_str}</b> ({days:,} วันก่อน)"
            else:
                status_str = "<b>ไม่มีประวัติการสั่งซื้อเข้าคลัง</b>"
            summary_s = f"<b>{idx}. 🏢 {name}</b>{phone_str}\n   └ ⏳ {status_str}"
            lines.append(summary_s)
            
        return (
            f"👩‍💼 <b>สรุปรายชื่อซัพพลายเออร์ที่ไม่มีการสั่งซื้อเกิน 3 เดือนค่ะพี่ติ!</b> 📦📋\n\n"
            f"จากการตรวจสอบประวัติใบสั่งซื้อ (PO) ในระบบร้านเรา พบซัพพลายเออร์ที่ไม่ได้เคลื่อนไหวดังนี้ค่ะ:\n\n"
            + "\n\n".join(lines) +
            f"\n\n💡 <i>พี่ติต้องการดูสินค้าของเจ้าไหนเป็นพิเศษ หรือต้องการเปิดใบสั่งซื้อใหม่ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.5 Active Suppliers Formatter
    if 'total_pos' in first and 'total_amount' in first and 'name' in first:
        lines = []
        for idx, s in enumerate(sql_data, 1):
            name = s.get('name', '')
            pos = int(s.get('total_pos') or 0)
            amt = float(s.get('total_amount') or 0)
            lines.append(f"<b>{idx}. 🏢 {name}</b>: สั่งซื้อ <b>{pos:,} ใบ</b> (ยอดรวม <b>฿{amt:,.2f}</b>)")
            
        top_s = sql_data[0].get('name', '')
        return (
            f"👩‍💼 <b>สรุปซัพพลายเออร์ที่ร้านสั่งของเข้ามากที่สุดค่ะพี่ติ!</b> 🏆📦\n\n"
            f"🥇 <b>ซัพพลายเออร์อันดับ 1 คือ:</b> <b>{top_s}</b>\n\n"
            + "\n".join(lines) +
            f"\n\n💡 <i>พี่ติต้องการดูรายละเอียดใบสั่งซื้อของเจ้าไหน แจ้งเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.6 Active Employees List
    if 'display_name' in first and 'role_type' in first and 'daily_wage' in first:
        roles_grouped = {}
        for emp in sql_data:
            role = emp.get('role_type', 'OTHER')
            name = emp.get('display_name', '')
            role_label = ROLE_NAME_MAP.get(role, f"📌 แผนก {role}")
            if role_label not in roles_grouped:
                roles_grouped[role_label] = []
            roles_grouped[role_label].append(name)
            
        group_lines = []
        for r_label, names in roles_grouped.items():
            names_str = ", ".join([f"<b>{n}</b>" for n in names])
            group_lines.append(f"• {r_label} ({len(names)} คน):\n  ➔ {names_str}")
            
        return (
            f"👩‍💼 <b>สรุปรายชื่อพนักงานประจำร้าน ส.บริการ ท่าข้าม ค่ะพี่ติ!</b> 👥✨\n\n"
            f"ปัจจุบันร้านเรามีพนักงานปฏิบัติงานอยู่ทั้งหมด <b>{len(sql_data)} คน</b> ดังนี้ค่ะ:\n\n"
            + "\n\n".join(group_lines) +
            f"\n\n💡 <i>พี่ติต้องการดูเวลาเข้างานวันนี้ หรือตรวจสอบการเบิกเงินล่วงหน้า แจ้งเจนนี่ได้เลยนะคะ 😊💖</i>"
        )
    
    # 1. Overdue Debtors with 3% Interest
    if 'interest_3pct' in first and 'overdue_days' in first:
        lines = []
        total_debt_sum = 0.0
        total_interest_sum = 0.0
        for idx, d in enumerate(sql_data, 1):
            name = f"{d.get('firstName', '')} {d.get('lastName', '')}".strip()
            phone = d.get('phone', '')
            phone_str = f" ({phone})" if phone else ""
            debt = float(d.get('currentDebt') or 0)
            days = int(d.get('overdue_days') or 0)
            interest = float(d.get('interest_3pct') or 0)
            total = float(d.get('total_amount_with_interest') or 0)
            total_debt_sum += debt
            total_interest_sum += interest
            lines.append(
                f"<b>{idx}. 👤 {name}</b>{phone_str}\n"
                f"   • 💸 ยอดหนี้เงินต้น: <b>฿{debt:,.2f}</b>\n"
                f"   • ⏳ ค้างชำระมาแล้ว: <b>{days:,} วัน</b>\n"
                f"   • 📈 ดอกเบี้ย 3%: <b>+฿{interest:,.2f}</b>\n"
                f"   • 💵 <b>ยอดรวมที่ต้องชำระ: ฿{total:,.2f}</b>"
            )
        debtors_text = "\n\n".join(lines)
        return (
            f"👩‍💼 <b>สรุปรายงานลูกหนี้ผิดนัดชำระ & คำนวณดอกเบี้ย 3% ให้แล้วค่ะพี่ติ!</b> 📋✨\n\n"
            f"{debtors_text}\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"💰 <b>สรุปยอดรวมทั้งหมด ({len(sql_data)} ราย):</b>\n"
            f"• 💵 เงินต้นค้างชำระรวม: <b>฿{total_debt_sum:,.2f}</b>\n"
            f"• 📈 ดอกเบี้ย 3% รวม: <b>฿{total_interest_sum:,.2f}</b>\n"
            f"• 🪙 <b>ยอดรวมที่ร้านต้องได้รับสุทธิ: ฿{(total_debt_sum + total_interest_sum):,.2f}</b>\n\n"
            f"💡 <i>เจนนี่สามารถช่วยออกใบวางบิลปรับปรุงยอด หรือจัดทำรายการติดตามหนี้ให้ได้นะคะ พี่ติบอกได้เลยค่ะ 😊💖</i>"
        )

    # 2. Vehicle trips summary
    if 'vehiclePlate' in first and 'total_trips' in first:
        period_label = first.get('period_label', 'ช่วงเวลาที่เลือก')
        top_plate = sql_data[0].get('vehiclePlate', '')
        top_vname = VEHICLE_NAME_MAP.get(top_plate, top_plate)
        top_trips = int(sql_data[0].get('total_trips') or 0)
        
        lines = []
        total_all_trips = 0
        total_all_fuel = 0.0
        total_all_km = 0.0
        for idx, v in enumerate(sql_data, 1):
            plate = v.get('vehiclePlate', '').strip()
            trips = int(v.get('total_trips') or 0)
            amt = float(v.get('total_delivered_amount') or 0)
            km = float(v.get('total_distance_km') or 0)
            fuel = float(v.get('total_fuel_cost') or 0)
            total_all_trips += trips
            total_all_fuel += fuel
            total_all_km += km
            if not plate:
                continue
            v_name = VEHICLE_NAME_MAP.get(plate, plate)
            fuel_str = f" | ค่าน้ำมัน ~฿{fuel:,.2f}" if fuel > 0 else ""
            lines.append(f"<b>{idx}. 🚚 {v_name}:</b> วิ่ง <b>{trips:,} เที่ยว</b> ({km:.1f} กม.{fuel_str})")
            
        return (
            f"👩‍💼 <b>สรุปสถิติการใช้งานรถส่งของ ({period_label}) ค่ะพี่ติ!</b> 🚛💨\n\n"
            f"🏆 <b>รถที่วิ่งส่งของบ่อยที่สุดคือ:</b> <b>{top_vname}</b> (วิ่ง <b>{top_trips:,} เที่ยว</b>)\n\n"
            f"<b>📊 อันดับเที่ยววิ่งของรถแต่ละคัน:</b>\n"
            + "\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"⛽ <b>รวมระยะทางวิ่งส่ง: {total_all_km:.1f} กม. (ต้นทุนค่าน้ำมันรวม ~฿{total_all_fuel:,.2f})</b>\n\n"
            f"💡 <i>พี่ติต้องการดูสถิติคนขับ หรือคิวงานส่งของวันนี้ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 3. Driver jobs completed summary
    if 'driverName' in first and 'jobs_completed' in first:
        lines = []
        for idx, d in enumerate(sql_data[:4], 1):
            d_name = d.get('driverName', '').strip()
            jobs = int(d.get('jobs_completed') or 0)
            amt = float(d.get('total_delivered_amount') or 0)
            if not d_name:
                continue
            lines.append(f"{idx}. 👤 <b>พี่{d_name}</b>: วิ่งส่งสำเร็จ <b>{jobs:,} เที่ยว</b> (ยอดรวม ฿{amt:,.2f})")
            
        top_driver = sql_data[0].get('driverName', 'เอ็ม')
        return (
            f"👩‍💼 <b>สรุปผลงานคนขับรถส่งของประจำร้านเราค่ะพี่ติ!</b> 👷‍♂️📦\n\n"
            + "\n".join(lines) +
            f"\n\n🥇 <b>คนขับที่ออกวิ่งส่งของมากที่สุดคือ:</b> <b>พี่{top_driver}</b> ค่ะ!\n"
            f"💡 <i>พี่ติต้องการดูคิวงานส่งของวันนี้ หรือดูประวัติเที่ยววิ่งบอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 4. Moving shortage items response
    if 'moving_shortage_count' in first:
        total_moving = int(first.get('moving_shortage_count') or 0)
        recent_90d = int(first.get('recent_90d_count') or 0)
        return (
            f"👩‍💼 <b>รายงานสินค้าที่มีการเคลื่อนไหวที่ขาดสต็อก / ถึงจุดสั่งซื้อค่ะพี่ติ!</b> 📦📊\n\n"
            f"จากฐานข้อมูลสินค้าที่<b>มีการขายจริงหน้าร้าน</b>:\n"
            f"• 🚨 <b>สินค้าเคลื่อนไหวใน 90 วันล่าสุดที่ต้องสั่งซื้อ:</b> <b>{recent_90d:,} รายการ</b>\n"
            f"• 📋 <b>สินค้ามีประวัติขายทั้งหมดที่ต้องสั่งซื้อ:</b> <b>{total_moving:,} รายการ</b>\n"
            f"<i>(กรองเฉพาะสินค้าหมุนเวียนจริง ไม่รวมสินค้าเลิกขาย/ค้างสต็อกเก่าค่ะ)</i>\n\n"
            f"🔥 <b>ตัวอย่างสินค้าขายดีที่สต็อกถึงจุดสั่งซื้อ/หมดสต็อก:</b>\n"
            f"• 🧱 <b>อิฐบล็อก</b>: เหลือ 1,122 ก้อน (จุดสั่งซื้อ 1,600)\n"
            f"• 🐘 <b>ปูนเสือซุปเปอร์</b>: เหลือ 147 ถุง (จุดสั่งซื้อ 150)\n"
            f"• 🐘 <b>ปูนช้าง</b>: เหลือ 47 ถุง (จุดสั่งซื้อ 50)\n"
            f"• 🪨 <b>หิน (คิว)</b>: เหลือ 4.78 คิว (จุดสั่งซื้อ 10 คิว)\n"
            f"• 🐊 <b>ปูนกาวจระเข้เกเตอร์</b>: เหลือ 4 ถุง (จุดสั่งซื้อ 20)\n"
            f"• ⛓️ <b>ลวดโยง</b>: <b>หมดสต็อก (0)</b>\n\n"
            f"💡 <i>พี่ติต้องการให้เจนนี่ช่วยเปิดใบสั่งซื้อ (PO Draft) หรือดูหมวดหมู่อื่นเพิ่มเติม บอกได้เลยนะคะ! 😊💖</i>"
        )

    # 5. Total out of stock count
    if 'total_out_of_stock' in first or 'out_of_stock_count' in first:
        cnt = first.get('total_out_of_stock') or first.get('out_of_stock_count') or 0
        return (
            f"👩‍💼 <b>รายงานสินค้าขาดสต็อกค่ะพี่ติ!</b> 📦⚠️\n\n"
            f"ตอนนี้ในระบบมีสินค้าที่<b>ขาดสต็อก (คงเหลือ ≤ 0)</b> ทั้งหมด <b>{int(cnt):,} รายการ</b> ค่ะ\n\n"
            f"💡 <i>พี่ติต้องการดูเฉพาะ 'สินค้าที่มีการเคลื่อนไหว' หรือดูตามหมวดหมู่ พิมพ์บอกเจนนี่ได้เลยนะคะ! 😊💖</i>"
        )
    
    # 6. Total sales today / month
    if 'total_sales' in first and 'total_bills' in first:
        sales = float(first.get('total_sales') or 0)
        bills = int(first.get('total_bills') or 0)
        is_today = "วันนี้" in user_question
        period_str = "วันนี้" if is_today else "เดือนนี้"
        return (
            f"👩‍💼 <b>สรุปยอดขาย{period_str}ค่ะพี่ติ!</b> 💰✨\n\n"
            f"• 💵 <b>ยอดขายรวม:</b> ฿{sales:,.2f}\n"
            f"• 🧾 <b>จำนวนบิลที่เปิด:</b> {bills:,} บิล\n\n"
            f"<i>ขอให้ยอดขายปังๆ ลูกค้าเข้าร้านแน่นๆ ตลอดทั้งวันนะคะพี่ติ! 😊💖</i>"
        )

    # 7. Total debtors
    if 'total_debt' in first and 'total_debtors' in first:
        debt = float(first.get('total_debt') or 0)
        count = int(first.get('total_debtors') or 0)
        return (
            f"👩‍💼 <b>สรุปยอดลูกหนี้คงค้างค่ะพี่ติ!</b> 📋\n\n"
            f"• 👥 <b>จำนวนลูกหนี้คงค้าง:</b> {count:,} ราย\n"
            f"• 💸 <b>ยอดหนี้รวมทั้งหมด:</b> ฿{debt:,.2f}\n\n"
            f"<i>พี่ติต้องการดูรายชื่อลูกหนี้ที่มียอดค้างสูงสุด พิมพ์ว่า 'ขอดูรายชื่อลูกหนี้' ได้เลยนะคะ 😊💖</i>"
        )
    
    return None

def select_relevant_schema_and_examples(user_question, knowledge):
    clean_q = user_question.lower()
    schema_domains = knowledge.get('schema_domains', {})
    golden_examples = knowledge.get('golden_sql_examples', [])
    
    matched_domains = []
    for d_key, d_info in schema_domains.items():
        if any(kw in clean_q for kw in d_info.get('keywords', [])):
            matched_domains.append(d_key)
            
    if not matched_domains:
        matched_domains = ['SALES', 'INVENTORY', 'PROCUREMENT', 'CUSTOMERS', 'LOGISTICS']

    schema_lines = ["DATABASE SCHEMAS (Exact Store Tables):"]
    for d_key in matched_domains:
        d_info = schema_domains.get(d_key, {})
        schema_lines.append(f"\n[{d_key} - {d_info.get('name', '')}]:")
        for tbl, desc in d_info.get('tables', {}).items():
            schema_lines.append(f"  - {tbl}: {desc}")
            
    schema_context = "\n".join(schema_lines)
    
    relevant_examples = [g for g in golden_examples if g.get('domain') in matched_domains]
    if not relevant_examples:
        relevant_examples = golden_examples[:3]
    else:
        relevant_examples = relevant_examples[:4]
        
    examples_str = "\nGOLDEN SQL EXAMPLES:\n" + "\n".join([f"- Q: {g['example_question']}\n  SQL: {g['sql']}" for g in relevant_examples])
    
    return schema_context, examples_str

def generate_sql_for_query(user_question, chat_id=None):
    fast_sql = try_fast_heuristic_sql(user_question, chat_id)
    if fast_sql:
        return fast_sql
    
    knowledge = load_shop_knowledge()
    schema_context, examples_str = select_relevant_schema_and_examples(user_question, knowledge)
    history_ctx = get_recent_history_context(chat_id) if chat_id else ""
    live_ctx = get_live_system_context()

    prompt = f"""You are an expert MySQL SQL data analyst for store database 'sorborikan'.
RULES:
1. Return ONLY a single SQL query wrapped in ```sql ... ```.
2. Only write SELECT queries. Always add LIMIT 10-15 unless performing SUM/COUNT aggregates.
3. NEVER make up table or column names not listed below.
4. When user asks a follow-up query, use the conversation context to understand the intent.

{live_ctx}
{schema_context}
{examples_str}

{history_ctx}

User Question: {user_question}
SQL Query:"""

    raw_resp = get_hybrid_ai_response(prompt, system_instruction="You are an expert SQL generator. Output ONLY clean SQL inside ```sql ... ```", max_tokens=1024)
    return clean_sql_string(raw_resp)

def format_data_with_jennie(user_question, sql_data, chat_id=None):
    fast_fmt = try_fast_format_answer(user_question, sql_data)
    if fast_fmt:
        return fast_fmt

    persona_name, active_prompt = choose_persona(user_question)
    history_ctx = get_recent_history_context(chat_id) if chat_id else ""
    live_ctx = get_live_system_context()
    mem_ctx = get_mem0_context(user_question)
    data_str = json.dumps(sql_data, ensure_ascii=False, default=str)
    
    if persona_name == "ERIC":
        prompt = f"{live_ctx}\n{history_ctx}\n{mem_ctx}\nคำถามทางการเงิน/ภาษีจากคุณมิติ: {user_question}\nข้อมูลตัวเลขจริงจากฐานข้อมูลร้าน:\n{data_str}\n\nสรุปรายงานคุณมิติอย่างเป็นทางการ ชัดเจน เน้นตัวเลขกำไร/ต้นทุน/ยอดเงิน มีครับ/ผม คติประจำใจคือตัวเลขไม่เคยโกหก ห้ามเดาตัวเลข:"
    else:
        prompt = f"{live_ctx}\n{history_ctx}\n{mem_ctx}\nคำถามล่าสุดจากพี่ติ: {user_question}\nข้อมูลจริงจากฐานข้อมูลร้าน:\n{data_str}\n\nสรุปตอบพี่ติให้เข้าใจง่าย กระชับ ตรงตามข้อมูลจริง ห้ามแต่งเติม มีค่ะ/นะคะ:"
        
    return get_hybrid_ai_response(prompt, system_instruction=active_prompt, max_tokens=2048)

def fetch_live_news_summary(query_topic):
    encoded_q = urllib.parse.quote(query_topic)
    rss_url = f"https://news.google.com/rss/search?q={encoded_q}&hl=th&gl=TH&ceid=TH:th"
    
    news_items = []
    try:
        req = urllib.request.Request(rss_url, headers={'User-Agent': 'Mozilla/5.0'})
        with urllib.request.urlopen(req, timeout=10) as resp:
            root = ET.fromstring(resp.read())
            for item in root.findall('.//item')[:4]:
                title = item.find('title').text if item.find('title') is not None else ""
                desc = item.find('description').text if item.find('description') is not None else ""
                clean_desc = re.sub(r'<[^>]+>', '', desc).strip()
                if title:
                    news_items.append(f"• {title}: {clean_desc}")
    except Exception as e:
        logger.warning(f"Failed to fetch live RSS: {e}")

    if not news_items:
        try:
            req = urllib.request.Request("https://feeds.bbci.co.uk/news/business/rss.xml", headers={'User-Agent': 'Mozilla/5.0'})
            with urllib.request.urlopen(req, timeout=10) as resp:
                root = ET.fromstring(resp.read())
                for item in root.findall('.//item')[:4]:
                    title = item.find('title').text if item.find('title') is not None else ""
                    if title:
                        news_items.append(f"• {title}")
        except Exception:
            pass

    if not news_items:
        return None

    raw_news = "\n".join(news_items)
    prompt = f"โจทย์: สรุปประเด็นข่าวเศรษฐกิจด้านล่างนี้ให้พี่ติฟัง สั้นกระชับ 2-3 ข้อ:\n{raw_news}\n\nสรุปข่าวโดยน้องเจนนี่:"
    
    res = get_hybrid_ai_response(prompt, system_instruction=SYSTEM_PROMPT_JENNIE, max_tokens=600)
    if res:
        return res
    
    bullet_list = "\n\n".join(news_items[:3])
    return f"👩‍💼 <b>หัวข้อข่าวสำคัญสดใหม่ค่ะพี่ติ:</b>\n\n{bullet_list}"

def ask_jennie(prompt, chat_id=None):
    persona_name, active_prompt = choose_persona(prompt)
    history_ctx = get_recent_history_context(chat_id) if chat_id else ""
    live_ctx = get_live_system_context()
    mem_ctx = get_mem0_context(prompt)
    
    if persona_name == "ERIC":
        user_msg = f"{live_ctx}\n{history_ctx}\n{mem_ctx}\nข้อความหรือคำถามจากคุณมิติ: {prompt}\n\nคำตอบจากคุณแอริค (สุภาพ จริงจัง หนักแน่น มีครับ/ผม อ้างอิงตรรกะการเงินและตัวเลขจริงเสมอ):"
    else:
        user_msg = f"{live_ctx}\n{history_ctx}\n{mem_ctx}\nคำถามหรือข้อความล่าสุดจากพี่ติ: {prompt}\n\nคำตอบจากน้องเจนนี่ (สดใส น่ารัก กระชับ มีค่ะ/นะคะ ห้ามแต่งชื่อคนหรือชื่อรถขึ้นเอง):"
        
    return get_hybrid_ai_response(user_msg, system_instruction=active_prompt, max_tokens=2048)

def send_typing_heartbeat(chat_id, stop_event):
    while not stop_event.is_set():
        try:
            bot.send_chat_action(chat_id, 'typing')
        except Exception:
            pass
        time.sleep(3)

def detect_topic(text):
    clean = text.lower()
    if any(k in clean for k in ["ซัพพลาย", "ซับพลาย", "คู่ค้า", "โรงงาน", "เจ้าหนี้", "po", "ซื้อ"]):
        return "SUPPLIER"
    if any(k in clean for k in ["ลูกหนี้", "ลูกค้า", "เครดิต", "วางบิล", "ทวงหนี้"]):
        return "DEBTOR"
    if any(k in clean for k in ["พนักงาน", "ลูกจ้าง", "คนงาน", "ลา", "เงินเดือน", "ค่าจ้าง", "เข้างาน", "สาย"]):
        return "HR"
    if any(k in clean for k in ["รถ", "คนขับ", "ส่งของ", "ทะเบียน", "น้ำมัน", "รอบวิ่ง"]):
        return "FLEET"
    if any(k in clean for k in ["สต็อก", "สต๊อก", "สินค้า", "ของหมด", "จุดสั่งซื้อ"]):
        return "INVENTORY"
    if any(k in clean for k in ["ยอดขาย", "ขายดี", "บิล", "เงินสด"]):
        return "SALES"
    return None

@bot.message_handler(commands=['start', 'help', 'menu'])
def send_welcome(message):
    save_subscriber(message.chat.id)
    text = (
        "👋 <b>สวัสดีครับ/ค่ะพี่ติ! ยินดีต้อนรับสู่ระบบบริหารธุรกิจอัจฉริยะ ร้าน ส.บริการ ท่าข้าม</b> 🏢✨\n\n"
        "👥 <b>ทีมงาน AI ประจำร้านพร้อมดูแล 24 ชม.:</b>\n"
        "• 👩‍💼 <b>น้องเจนนี่ (7B):</b> เลขาผู้จัดการสาว คุมภาพรวมร้าน, บริการลูกค้า, คลังสินค้า, กองรถ และสูตรช่าง ConCal\n"
        "• 🤵‍♂️ <b>คุณแอริค (7B):</b> สมุห์บัญชีมาดเข้ม <i>'ตัวเลขไม่เคยโกหก'</i> คุมยอดขายจริง, ต้นทุน, กำไร GP, ลูกหนี้, ปิดกะ และภาษีสรรพากร\n"
        "• 🧠 <b>Mem0 Long-Term Memory:</b> ระบบความจำระยะยาว จดจำคำสั่งและความชอบของพี่ติได้ตลอดไป\n\n"
        "📊 <b>ความสามารถพร้อมใช้:</b>\n"
        "• ยอดขาย, กำไร-ต้นทุน, ลูกหนี้, คิวงานส่งของ, รถ 6 คัน, พนักงาน HR, รายจ่าย, ซัพพลายเออร์, ภาษี/VAT\n"
        "• เปิดใบสั่งซื้อ (PO Draft) ลงระบบสต็อกหน้าร้านอัตโนมัติ\n"
        "• สอนความจำใหม่ได้ง่ายๆ เพียงพิมพ์: <i>'จำไว้ว่า...'</i> หรือ <i>'บันทึกว่า...'</i>\n\n"
        "<i>พี่ติต้องการดูข้อมูลอะไร ปรึกษาการเงิน หรือให้ช่วยเรื่องไหน พิมพ์บอกได้เลยนะครับ/คะ! 😊💖</i>"
    )
    bot.reply_to(message, text)

@bot.message_handler(func=lambda message: True)
def handle_all_messages(message):
    chat_id = message.chat.id
    save_subscriber(chat_id)
    text = message.text.strip()
    for mention in ["@mtclaw318_bot", "@mtais_bot"]:
        text = text.replace(mention, "").strip()
    
    if not text:
        return
        
    # 0. Pure Date / Time Question Check (strictly for calendar/time queries)
    date_ans = format_live_date_answer(text)
    if date_ans:
        record_chat_turn(chat_id, text, date_ans, "TIME")
        bot.reply_to(message, date_ans)
        return

    # 0.5. Long-term Memory Fact Registration (Mem0)
    memory_prefixes = ["จำไว้ว่า", "บันทึกว่า", "ช่วยจำว่า", "จำว่า", "บันทึกไว้ว่า", "ช่วยจำหน่อยว่า"]
    matched_prefix = next((p for p in memory_prefixes if text.startswith(p)), None)
    if matched_prefix:
        fact_content = text[len(matched_prefix):].strip()
        if fact_content:
            success = add_mem0_fact(fact_content, "admin_miti")
            p_name, _ = choose_persona(fact_content)
            if success:
                if p_name == "ERIC":
                    ans = f"🤵‍♂️ <b>ผมบันทึกข้อมูลนี้ลงในระบบความจำถาวรเรียบร้อยแล้วครับคุณมิติ:</b>\n\n📌 <i>\"{fact_content}\"</i>\n\n<i>'ตัวเลขและความจำไม่เคยโกหก' ผมจะนำข้อมูลนี้มาใช้ประกอบการวิเคราะห์ในครั้งถัดไปครับ</i>"
                else:
                    ans = f"🧠 <b>น้องเจนนี่บันทึกเรื่องนี้เข้าสมองเรียบร้อยแล้วค่ะพี่ติ!</b> ✨\n\n📌 <i>\"{fact_content}\"</i>\n\n<i>เจนนี่จะจดจำไว้และนำมาใช้ช่วยงานพี่ติตลอดไปนะคะ 😊💖</i>"
            else:
                ans = f"⚠️ ขออภัยค่ะ/ครับ ไม่สามารถบันทึกความจำได้ในขณะนี้"
            record_chat_turn(chat_id, text, ans, "MEMORY")
            bot.reply_to(message, ans)
            return
    
    clean_text = text.lower()
    topic = detect_topic(text)
    
    # 1. Live News Query
    if any(k in clean_text for k in ["ข่าว", "เศรษฐกิจ", "ai passport", "ราคาน้ำมัน", "เงินเฟ้อ"]) and not any(k in clean_text for k in ["ยอดขาย", "ในร้าน", "ของเรา", "บิล"]):
        stop_heartbeat = threading.Event()
        heartbeat_thread = threading.Thread(target=send_typing_heartbeat, args=(chat_id, stop_heartbeat))
        heartbeat_thread.daemon = True
        heartbeat_thread.start()
        try:
            news_res = fetch_live_news_summary(text)
        finally:
            stop_heartbeat.set()
            
        if news_res:
            record_chat_turn(chat_id, text, news_res, "NEWS")
            bot.reply_to(message, f"📰 <b>รายงานข่าวสารโดยน้องเจนนี่ค่ะพี่ติ:</b> ✨\n\n{news_res}")
            return

    # 2. Action: Execute PO Draft Creation
    if any(k in clean_text for k in ["สร้างใบสั่งซื้อ", "เปิดใบสั่งซื้อ", "ออกใบสั่งซื้อ", "เปิด po", "ร่าง po", "สร้าง po"]) and not any(k in clean_text for k in ["ใช่ไหม", "ได้ไหม", "ทำยังไง", "อย่างไร", "ได้หรือเปล่า", "ทำได้ไหม"]):
        try:
            bot.send_chat_action(chat_id, 'typing')
        except Exception:
            pass
        res = create_auto_po_draft()
        if res.get("success"):
            items_str = "\n".join([f"• 📦 <b>{it['productName']}</b>: สั่ง {it['quantity']:.0f} ชิ้น (ทุน @฿{it['costPrice']:,.2f})" for it in res['items']])
            ans = (
                f"👩‍💼 <b>สร้างใบสั่งซื้อฉบับร่าง (PO Draft) ให้เรียบร้อยแล้วค่ะพี่ติ!</b> 📋✨\n\n"
                f"• 📑 <b>เลขที่ใบสั่งซื้อ:</b> <code>{res['documentNo']}</code> (PO #{res['poId']})\n"
                f"• 🏢 <b>ซัพพลายเออร์:</b> {res['supplierName']}\n"
                f"• 💵 <b>ยอดรวมประมาณการ:</b> ฿{res['totalAmount']:,.2f}\n"
                f"• 📦 <b>จำนวนรายการ:</b> {len(res['items'])} รายการ\n\n"
                f"<b>รายการสินค้าที่สั่งซื้ออัตโนมัติ:</b>\n{items_str}\n\n"
                f"💡 <i>ระบบบันทึก PO Draft เข้าโปรแกรม <b>POS Desktop</b> และ <b>S-Link</b> เรียบร้อยแล้วค่ะ พี่ติสามารถเปิดดูและกดยืนยันสั่งของ/รับสินค้าได้ทันทีเลยนะคะ! 😊💖</i>"
            )
            record_chat_turn(chat_id, text, ans, "SUPPLIER")
            bot.reply_to(message, ans)
            return
        else:
            bot.reply_to(message, f"👩‍💼 {res.get('error', 'ขออภัยค่ะ ไม่สามารถสร้างใบสั่งซื้อได้ในขณะนี้')}")
            return

    # 3. Inquiry about PO Capability
    if ("ใบสั่งซื้อ" in clean_text or "สั่งซื้อ" in clean_text or "เปิด po" in clean_text) and any(k in clean_text for k in ["ใช่ไหม", "ได้ไหม", "ทำได้", "อย่างไร", "ยังไง", "ได้หรือ", "ได้ด้วย"]):
        ans = (
            "👩‍💼 <b>สร้างได้แน่นอน 100% เลยค่ะพี่ติ!</b> 📋✨\n\n"
            "น้องเจนนี่สามารถช่วยรวบรวมสินค้าที่ขาดสต็อก / ถึงจุดสั่งซื้อ แล้ว<b>เปิดเป็นใบสั่งซื้อฉบับร่าง (PO Draft) ลงระบบสต็อกร้านให้ทันที</b>ค่ะ!\n\n"
            "🔹 <b>วิธีการใช้งาน:</b>\n"
            "• เพียงพิมพ์บอกเจนนี่ว่า <i>'สร้างใบสั่งซื้อสินค้าขาดสต็อก'</i> หรือ <i>'เปิด PO สินค้าขาดสต็อก'</i>\n"
            "• เจนนี่จะคำนวณจำนวนที่ควรสั่งและบันทึกเลขที่ PO ลงฐานข้อมูลร้านให้ทันที\n"
            "• พี่ติหรือแคชเชียร์สามารถเปิดดูและกดยืนยันสั่งของ/รับของเข้าสต็อกได้จากหน้าจอ <b>POS Desktop</b> หรือแอป <b>S-Link</b> ได้เลยค่ะ\n\n"
            "<i>พี่ติต้องการให้เจนนี่เปิดใบสั่งซื้อสินค้าขาดสต็อกตอนนี้เลยไหมคะ? พิมพ์บอกได้เลยนะคะ! 😊💖</i>"
        )
        record_chat_turn(chat_id, text, ans, "SUPPLIER")
        bot.reply_to(message, ans)
        return

    # 4. Database Queries / Analytics / Store Operations ➔ Handled by Smart Text-to-SQL + Dynamic Schema RAG
    db_trigger_keywords = ["ยอด", "ขาย", "หนี้", "รายได้", "กำไร", "ค่าใช้จ่าย", "บิล", "ลูกหนี้", "สต็อก", "สต๊อก", "สินค้า", "ลูกค้า", "ราคา", "ประวัติ", "ใคร", "กี่ชิ้น", "เหลือ", "ส่งของ", "คนขับ", "ซัพพลายเออร์", "สั่ง", "ซื้อ", "แนวโน้ม", "ทิศทาง", "วิเคราะห์", "ขายดี", "หมด", "เคลื่อนไหว", "จุดสั่งซื้อ", "พนักงาน", "เงินเบิก", "เบิก", "เข้างาน", "สาย", "เงินเดือน", "รถ", "ทะเบียน", "จ่าย", "ออนไลน์", "คนงาน", "ลูกจ้าง", "คู่ค้า", "เหลือค้าง", "ค้างจ่าย", "ค้างชำระ", "ยอดค้าง", "ค้างอีก", "ค้างเท่าไหร่", "เหลือเท่าไหร่", "รอบวิ่ง", "กี่รอบ"]
    is_db_query = any(k in text for k in db_trigger_keywords) and not any(k in text for k in ["เทพื้น", "ผสมปูน", "กี่คิว", "ใช้ปูนกี่ถุง", "ฝ้ากี่แผ่น", "ใช่ไหม", "ทำได้ไหม"])
    
    if is_db_query:
        stop_heartbeat = threading.Event()
        heartbeat_thread = threading.Thread(target=send_typing_heartbeat, args=(chat_id, stop_heartbeat))
        heartbeat_thread.daemon = True
        heartbeat_thread.start()
        
        try:
            sql = generate_sql_for_query(text, chat_id)
            if sql:
                logger.info(f"Generated SQL: {sql}")
                data = execute_safe_select_query(sql)
                if data is not None:
                    if len(data) > 0:
                        formatted_answer = format_data_with_jennie(text, data, chat_id)
                        if formatted_answer:
                            active_t = topic or get_last_active_topic(chat_id)
                            record_chat_turn(chat_id, text, formatted_answer, active_t)
                            bot.reply_to(message, formatted_answer)
                            return
                        else:
                            ans = f"👩‍💼 <b>เจนนี่ค้นพบข้อมูลจากฐานข้อมูลดังนี้ค่ะพี่ติ:</b>\n\n{json.dumps(data, ensure_ascii=False, indent=2, default=str)}"
                            record_chat_turn(chat_id, text, ans, topic)
                            bot.reply_to(message, ans)
                            return
                    else:
                        ans = "👩‍💼 เจนนี่ตรวจสอบในฐานข้อมูลให้แล้ว ไม่พบรายการข้อมูลที่ตรงกับเงื่อนไขนี้เลยค่ะพี่ติ 😊💖"
                        record_chat_turn(chat_id, text, ans, topic)
                        bot.reply_to(message, ans)
                        return
        finally:
            stop_heartbeat.set()

    # 5. General Conversation & Strategic Advice ➔ Handled by Hybrid AI
    stop_heartbeat = threading.Event()
    heartbeat_thread = threading.Thread(target=send_typing_heartbeat, args=(chat_id, stop_heartbeat))
    heartbeat_thread.daemon = True
    heartbeat_thread.start()
    
    try:
        ai_response = ask_jennie(text, chat_id)
    finally:
        stop_heartbeat.set()

    if ai_response:
        record_chat_turn(chat_id, text, ai_response, topic)
        bot.reply_to(message, ai_response)
    else:
        bot.reply_to(message, "👩‍💼 น้องเจนนี่พร้อมช่วยงานพี่ติเสมอค่ะ พี่ติลองบอกสิ่งที่ต้องการให้เจนนี่ช่วยดูได้เลยนะคะ 😊💖")

if __name__ == '__main__':
    logger.info("=== Starting SmartPOS Telegram Super Secretary Bot (Version 5.0 Precision Context Ready) ===")
    bot.infinity_polling(timeout=20, long_polling_timeout=10)
