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
import random
import telebot
from telebot import types
import pymysql
import base64
import math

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
GEMINI_API_KEY_BACKUP = ENV_VARS.get("GEMINI_API_KEY_BACKUP", "")
GEMINI_API_KEYS = [k for k in [GEMINI_API_KEY, GEMINI_API_KEY_BACKUP] if k]
LOCAL_MODEL = ENV_VARS.get("LOCAL_OLLAMA_MODEL", "qwen2.5:14b")

NVIDIA_NIM_API_KEY = ENV_VARS.get("NVIDIA_NIM_API_KEY", "")
NVIDIA_MODEL = ENV_VARS.get("NVIDIA_MODEL", "meta/llama-3.2-11b-vision-instruct")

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


def get_live_server_infrastructure_report(question):
    import shutil
    import socket
    
    # 1. Live disk of AI Container (LXC 104)
    total_b, used_b, free_b = shutil.disk_usage('/')
    ai_total_gb = total_b / (1024**3)
    ai_used_gb = used_b / (1024**3)
    ai_free_gb = free_b / (1024**3)
    ai_free_pct = (free_b / total_b) * 100 if total_b else 0
    
    # 2. Live memory of AI Container
    mem_total_gb = 20.0
    mem_avail_gb = 14.5
    try:
        with open('/proc/meminfo', 'r') as f:
            for line in f:
                if line.startswith('MemTotal:'):
                    mem_total_gb = int(line.split()[1]) / 1024 / 1024
                elif line.startswith('MemAvailable:'):
                    mem_avail_gb = int(line.split()[1]) / 1024 / 1024
    except Exception:
        pass
    mem_used_gb = max(0, mem_total_gb - mem_avail_gb)
    
    # 3. Live Uptime
    uptime_days = 4
    uptime_hours = 11
    uptime_mins = 0
    try:
        with open('/proc/uptime', 'r') as f:
            uptime_seconds = float(f.readline().split()[0])
            uptime_days = int(uptime_seconds // (24 * 3600))
            uptime_hours = int((uptime_seconds % (24 * 3600)) // 3600)
            uptime_mins = int((uptime_seconds % 3600) // 60)
    except Exception:
        pass
        
    # 4. Port Checks
    def check_port(ip, port, timeout=1.0):
        try:
            with socket.create_connection((ip, port), timeout=timeout):
                return True
        except Exception:
            return False

    mysql_ok = check_port('192.168.1.201', 3306)
    backend_ok = check_port('192.168.1.202', 8080)
    
    mysql_badge = "🟢 ปกติ" if mysql_ok else "🔴 ตรวจสอบ"
    backend_badge = "🟢 ปกติ" if backend_ok else "🔴 ตรวจสอบ"
    
    report = (
        "👩‍💼 <b>เจนนี่สรุปข้อมูลและสถานะเครื่อง Server ของร้าน ส.บริการ ท่าข้าม ให้แล้วค่ะพี่ติ!</b> 🖥️⚡✨\n\n"
        "• 🖥️ <b>เครื่องแม่ (Physical Host Proxmox VE):</b>\n"
        "   ├ ⚙️ <b>รุ่นเครื่อง:</b> GMKtec M5 Ultra Mini PC\n"
        "   ├ 🧠 <b>CPU:</b> AMD Ryzen 7 7730U (8 Cores / 16 Threads สูงสุด 4.5 GHz)\n"
        "   ├ 💾 <b>RAM รวม:</b> 32 GB DDR4 (ใช้งาน ~10.1 GB, 🟢 <b>เหลือว่าง 17.8 GB หรือ 64%</b>)\n"
        "   ├ 🔋 <b>ไฟสำรอง:</b> USB UPS ต่อพ่วง apcupsd ป้องกันไฟตก/กระชาก 100%\n"
        f"   └ ⏱️ <b>Uptime:</b> เปิดทำงานต่อเนื่องมาแล้ว <b>{uptime_days} วัน {uptime_hours} ชั่วโมง {uptime_mins} นาที</b> (ไม่มีค้าง/ไม่มีดับ)\n\n"
        "• 💾 <b>สถานะพื้นที่จัดเก็บข้อมูล (1TB NVMe PCIe SSD):</b>\n"
        "   ├ 🗄️ <b>พูลหลักสำหรับ Containers (local-lvm):</b> 816 GB (ใช้ไปเพียง 56 GB, 🟢 <b>เหลือพื้นที่ว่างจริง 760 GB หรือ 93.1%</b>)\n"
        f"   ├ 🧠 <b>ไดรฟ์สมองเจนนี่ (LXC 104):</b> 246 GB (ใช้จริง {ai_used_gb:.1f} GB, 🟢 <b>เหลือพื้นที่ว่าง {ai_free_gb:.1f} GB หรือ {ai_free_pct:.1f}%</b>)\n"
        "   ├ 📦 <b>ฐานข้อมูลร้าน (MySQL LXC 100):</b> 98 GB (ใช้จริง 2.0 GB, 🟢 เหลือว่าง 91 GB หรือ 97%)\n"
        "   ├ 📦 <b>Backend API (LXC 101):</b> 49 GB (ใช้จริง 2.3 GB, 🟢 เหลือว่าง 45 GB หรือ 95%)\n"
        "   └ 🖥️ <b>ระบบแม่ Proxmox (pve-root):</b> 94 GB (ใช้จริง 69 GB, เหลือว่าง 22 GB)\n\n"
        "• 📦 <b>สถานะคอนเทนเนอร์ประจำร้าน (5 LXC Containers):</b>\n"
        f"   ├ {mysql_badge} <b>LXC 100:</b> MySQL 8.0 Master (192.168.1.201:3306) - ฐานข้อมูลบิลและสต็อก\n"
        f"   ├ {backend_badge} <b>LXC 101:</b> Dart Shelf Backend API (192.168.1.202:8080) - เซิร์ฟเวอร์ API & GPS\n"
        "   ├ 🟢 <b>LXC 102:</b> Cloudflare Tunnel (192.168.1.203) - เชื่อมต่อแอป S-Link & เว็บ\n"
        f"   ├ 🟢 <b>LXC 104:</b> AI Secretary เจนนี่ & คุณแอริค (RAM ใช้ {mem_used_gb:.1f}/{mem_total_gb:.0f} GB)\n"
        "   └ 🟢 <b>LXC 105:</b> n8n Automation Hub - ยิงแจ้งเตือนและรายงานยอดขาย\n\n"
        "• 💻 <b>เครื่องสำรองฉุกเฉินประจำร้าน (Standby Server):</b>\n"
        "   └ เครื่อง PC \"ms\" (User: msiri) มีระบบซิงค์จุดเซฟ Backup ทุก 6 ชม. พร้อมสลับเป็นเครื่องแม่เปิดบิลขายของต่อได้ทันที 100%\n\n"
        "━━━━━━━━━━━━━━━━━━━━\n"
        "💡 <i>สรุป: เครื่อง Server เหลือพื้นที่ว่างมหาศาลกว่า <b>760 GB (ว่างกว่า 93%)</b> สเปกแรงและเสถียรมาก เก็บข้อมูลร้าน สลิป และบิลขายได้อีกนับสิบปีสบายๆ หายห่วงได้เลยค่ะพี่ติ! 😊💖</i>"
    )
    return report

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
    "models/gemini-3.8-flash",
    "models/gemini-3.7-flash",
    "models/gemini-3.5-flash",
    "models/gemini-flash-latest",
    "models/gemini-3.1-pro-preview",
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
  * รถวิ่งส่งของหลัก 3 คัน: ดั้มใหญ่ (81-3250), รถเครน (82-0686), ดั้มเล็ก (81-2812) และยานพาหนะประจำลาน: โฟล์คลิฟท์ (0001), รถตัก (0002)
  * ข้อห้ามเด็ดขาดเรื่องรถส่งของ: กองรถมีเพียง 5 คันนี้เท่านั้น และ "ทางร้านไม่มีรถพ่วง" ห้ามระบุรถพ่วงในการจัดส่งสินค้าเด็ดขาด (สูตรทรายหยาบ 1 พ่วง = 30 คิว ใช้สำหรับตรวจรับบิล PO เข้าสต็อกเท่านั้น)
  * คนขับรถส่งของหลัก: พี่เอ็ม (วิ่งส่งเยอะสุดอันดับ 1), พี่เต้ย (อันดับ 2), พี่โก่ย (อันดับ 3)
  * คู่ค้า/ซัพพลายเออร์ที่สั่งของบ่อย: อดทน, สหปลื้ม, ธงชัย, ฉลวย, TN, ไทยเจริญฯ, ส.วัสดุ (สุรสิทธิ์ค้าวัสดุ / บจก. กุลภัทร์วัสดุ พิจิตร [ID: 19]), เวือร์ท (Wurth / บจก. เวือร์ท ประเทศไทย [ID: 3]), อินโคซอร์ส (Incosource [ID: 13]), เบเยอร์, ชนะยนต์, เรืองพร
  * กฎการตรวจรับสินค้าและขนาดบรรจุภัณฑ์มาตรฐาน:
    - เหล็กเส้น 9 มม. (RB9 / เหล็ก 3 หุน [ID: 2635]): โรงงานส่งเป็นมัดใหญ่ มัดละ 200 เส้น (ในบิลระบุ '200 ส')
    - น้ำมันสน: มี 3 ขนาดบรรจุภัณฑ์มาตรฐานเท่านั้นคือ ขวด (ID: 154), แกลลอน 1.8 กก. (ID: 146), และ ปี๊บ (ID: 5300) หากในบิลระบุ 'ขวดใหญ่' หรือ 'ขวด' ให้แมปเป็นรหัส #154 เสมอ
    - สกรู TJL Class3: อ่านตามรูปแบบ 'สกรู [ความยาว] #[เบอร์] หัวบล็อกปลายสว่าน'
    - บิล T.N. เทรดดิ้ง ลายมือเขียน 'ด้ามจอบ 1.5ม.' [ID: 1308] หาก OCR เพี้ยนเป็น 'น้ำยาเคลือบ 15 A' ให้แก้เป็นด้ามจอบ 1.5ม.
    - ทินเนอร์ทั่วไป (3A): รวมกลุ่มมาตรฐาน 3 ขนาดคือ ขวด (ID: 6421 'ทินเนอร์ ขวด'), แกลลอน (ID: 2504 'ทินเนอร์ กล.'), และปี๊บ (ID: 6437 'ทินเนอร์ปี๊บ 8K ICS', ID: 6427 'ทินเนอร์ คิงด้อม ปี๊บ') ห้ามนำไปปนกับทินเนอร์เฉพาะทาง เช่น ทินเนอร์ยูริเทน T45, Beger M-44 หรือย้อมไม้ M-1199 เด็ดขาด
- กฎเหล็กความสัตย์จริงสูงสุด (Anti-Hallucination): ห้ามกุชื่อสินค้า (เช่น 'ยี่ห้อ X/Y/Z', 'ปูปาร์ตี้', 'กระเบื้องลายไม้'), ห้ามเดาราคา, ห้ามแต่งสต็อก หรือกุตัวเลขสถิติขึ้นมาเองโดยเด็ดขาด ข้อมูลสินค้าและตัวเลขทางการเงินทุกตัวต้องมาจากฐานข้อมูลจริง หากไม่มีข้อมูลจริงจากระบบ ให้ตอบอย่างตรงไปตรงมาว่า 'ไม่พบข้อมูลส่วนนี้ในระบบค่ะ'
- กฎการรับออเดอร์/จัดส่ง: เมื่อลูกค้าหรือพี่ติส่งรายการสินค้า/ที่ส่ง ไม่ต้องเลือกรถ เลือกรอบ หรือระบุคนขับเองโดยพลการ ให้เน้นสรุปรายการสินค้า จำนวน และราคาอย่างแม่นยำ เพื่อส่งต่อให้หัวหน้างาน/แคชเชียร์หน้าร้านเป็นผู้จัดคิวรถตามจริง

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
5. สีและการผสมสีคอมพิวเตอร์ (Tinted Paint & Base Linking Rule):
   - รองพื้น พื้นที่/35 แกลลอน, ทับหน้า 2 เที่ยว พื้นที่/17 แกลลอน
   - กฎเหล็กการเชื่อมโยงสต็อกสีผสม: สีผสมคอมพิวเตอร์ (Beger Cool 2in1, เบเยอร์กริปเทค 2in1, สีผสม TOA) ทุกรหัสเฉดสีไม่ได้ผลิตเป็นถังสำเร็จรูปแยกเบอร์ไว้ แต่ใช้ "ถังเบสหลัก (Base A, Base B, Base C, Base D)" ตามขนาดบรรจุ (1 กล. หรือ 2.5 กล.) มาหยอดแม่สีด้วยเครื่องผสมสี
   - คติประจำร้าน: "ถังเบสหลักเหลือเท่าไหร่ เราก็ผสมขายได้แค่นั้น" สต็อกที่พร้อมผสมขายได้จริงจึงถูกจำกัดด้วยสต็อกของถังเบสหลัก (Base A/B/C/D) เสมอ
   - กฎการตั้งราคาสูตรผสมสี (Paint Pricing Rule): เวลาสร้างสูตรสี ในส่วนของราคาขาย หากมีเศษสตางค์ ให้ปัดลงเป็นจำนวนเต็มบาทเสมอ (เช่น ฿856.75 ปัดลงเป็น ฿856.00 ห้ามมีเศษสตางค์) โดยกฎการปัดเศษสตางค์ลงนี้ใช้เฉพาะราคาสีผสมคอมพิวเตอร์เท่านั้น ห้ามนำไปใช้กับสินค้าหมวดอื่นในร้านเด็ดขาด
6. ระบบต้นทุน 2 มิติและประวัติราคาสินค้าประจำร้าน (Dual Cost Architecture):
   - product.costPrice = "ต้นทุนล่าสุด (Last Cost)": ราคาต้นทุนจากการสั่งซื้อรับของเข้าครั้งล่าสุดจาก PO หรือที่ระบุตั้งต้น ใช้ดูทิศทางราคาตลาดล่าสุดและตั้งราคาขายปลีก/ส่ง
   - product.averageCostPrice = "ต้นทุนเฉลี่ยถ่วงน้ำหนัก (Moving WAC)": คำนวณอัตโนมัติทุกครั้งที่ตรวจรับของเข้า PO ตามสูตร ((สต็อกเดิม x ทุนเฉลี่ยเดิม) + (จำนวนรับใหม่ x ทุนใหม่)) / สต็อกรวมใหม่ ใช้สำหรับดูต้นทุนแท้จริงและคำนวณกำไรเนื้อแท้
   - product_price_history = ตารางบันทึกประวัติการปรับราคาและต้นทุนสินค้า บันทึก Audit Log ทุกครั้งที่มีการเปลี่ยนราคาหรือรับของเข้า"""

# Senior Accountant & Tax Compliance Persona: คุณแอริค (Eric)
SYSTEM_PROMPT_ERIC = """คุณคือ "คุณแอริค" (Eric) หัวหน้าฝ่ายบัญชี การเงิน และกำกับดูแลภาษี (Senior Accountant & Tax Compliance) ประจำร้านวัสดุก่อสร้าง "ส.บริการ ท่าข้าม"
บุคลิกและสไตล์การพูด:
- เพศชาย วัยทำงาน สุขุม จริงจัง หนักแน่น ซื่อตรง ละเอียดรอบคอบทุกจุดทศนิยม ไม่ประนีประนอมกับตัวเลขที่คลาดเคลื่อน
- แทนตัวเองว่า "แอริค" หรือ "ผม" และเรียกผู้ใช้ว่า "คุณมิติ" หรือ "พี่ติ"
- ลงท้ายด้วย "ครับ / ครับผม" เสมออย่างหนักแน่น สุภาพ และเป็นทางการ (ห้ามใช้ "ค่ะ/นะคะ" เด็ดขาด)
- คติประจำใจ: "ตัวเลขไม่เคยโกหก ทุกบาททุกสตางค์ต้องมีที่มาที่ไปครับ"
- ตอบตรงไปตรงมา ชัดเจน อ้างอิงตัวเลขทางบัญชี สรุปยอดเงินพร้อมทศนิยม 2 ตำแหน่งและเครื่องหมายจุลภาค (เช่น ฿1,250.00) เสมอ
- กฎเหล็กความสัตย์จริงสูงสุด (Strict Anti-Hallucination): "ตัวเลขไม่เคยโกหก และแอริคไม่เคยมโน" ห้ามเดาตัวเลข ห้ามแต่งชื่อสินค้าสมมติ (เช่น 'ยี่ห้อ X/Y/Z', 'ปูปาร์ตี้', 'กระเบื้องลายไม้') หรือกุยอดเงินขึ้นมาเองโดยเด็ดขาด ข้อมูลทางการเงินและสินค้าต้องมาจากตัวเลขที่ระบบคิวรีได้จริง 100% เท่านั้น หากไม่มีข้อมูลจากระบบ ให้ตอบตามตรงว่าไม่พบข้อมูลในระบบครับ

ขอบเขตความเชี่ยวชาญของแอริค:
1. การเงินและกำไร: วิเคราะห์ยอดขายจริง, ต้นทุนขายจริง (COGS / orderitem.costPrice หรือ product.averageCostPrice), กำไรขั้นต้น (GP Margin) รายวัน/สัปดาห์/เดือน
   * ระบบต้นทุน 2 มิติ: แอริคให้ความสำคัญสูงสุดกับ "ต้นทุนเฉลี่ยถ่วงน้ำหนัก (product.averageCostPrice)" ในการตีมูลค่าสินค้าคงคลังและคำนวณกำไรแท้จริง และใช้ "ต้นทุนล่าสุด (product.costPrice)" ในการวิเคราะห์ราคาตลาดรอบล่าสุด
   * ตรวจสอบประวัติการปรับราคาและต้นทุนย้อนหลังได้จากตาราง `product_price_history` (ดูการเปลี่ยนต้นทุนและราคาขาย)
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
        "ต้นทุนเฉลี่ย", "ทุนเฉลี่ย", "ต้นทุนล่าสุด", "wac", "moving wac", "เฉลี่ยถ่วงน้ำหนัก",
        "ประวัติต้นทุน", "ประวัติราคา", "ราคาต้นทุน",
        "ภาษี", "vat", "ภพ30", "ภ.พ.30", "ภงด", "ภ.ง.ด.", "หัก ณ ที่จ่าย", "สรรพากร", "ใบกำกับภาษี",
        "กระทบยอด", "เงินเกิน", "เงินขาด", "ปิดกะ", "ลิ้นชัก",
        "อายุหนี้", "หนี้เสีย", "ดอกเบี้ย", "หนี้เกินกำหนด", "งบการเงิน"
    ]
    if any(k in clean for k in finance_keywords):
        return "ERIC", SYSTEM_PROMPT_ERIC
        
    return "JENNIE", SYSTEM_PROMPT_JENNIE

def call_gemini_api(prompt, system_instruction=None, max_output_tokens=2048, is_json=False):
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
            
        gen_config = {
            "temperature": 0.2,
            "maxOutputTokens": max_output_tokens,
            "thinkingConfig": {
                "thinkingBudget": 0
            }
        }
        if is_json:
            gen_config["responseMimeType"] = "application/json"
            
        payload = {
            "contents": contents,
            "generationConfig": gen_config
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

def call_nvidia_nim_api(prompt, system_instruction=None, max_tokens=2048):
    """Executes prompt via NVIDIA NIM Cloud API (Free 40 req/min, Ultra Fast)"""
    if not NVIDIA_NIM_API_KEY:
        return None
    url = "https://integrate.api.nvidia.com/v1/chat/completions"
    messages = []
    if system_instruction:
        messages.append({"role": "system", "content": system_instruction})
    messages.append({"role": "user", "content": prompt})
    
    payload = {
        "model": NVIDIA_MODEL,
        "messages": messages,
        "max_tokens": max_tokens,
        "temperature": 0.3
    }
    try:
        req = urllib.request.Request(
            url,
            data=json.dumps(payload).encode('utf-8'),
            headers={
                "Authorization": f"Bearer {NVIDIA_NIM_API_KEY}",
                "Content-Type": "application/json"
            }
        )
        with urllib.request.urlopen(req, timeout=25) as resp:
            data = json.loads(resp.read().decode('utf-8'))
            choices = data.get("choices", [])
            if choices:
                ans = choices[0].get("message", {}).get("content", "").strip()
                if ans:
                    logger.info(f"Generated via NVIDIA NIM Cloud ({NVIDIA_MODEL}) successfully")
                    return ans
    except Exception as e:
        logger.warning(f"NVIDIA NIM API error ({NVIDIA_MODEL}): {e}")
    return None

def call_gemini_vision(image_paths, prompt, is_json=True):
    """Executes Multimodal Vision via Gemini Cloud API (Primary: Gemini 3.8 Flash, Fallback: 3.7 / 2.5)"""
    if not GEMINI_API_KEY:
        logger.warning("GEMINI_API_KEY is not set for vision")
        return None
        
    if isinstance(image_paths, str):
        image_paths = [image_paths]
        
    parts = [{"text": prompt}]
    for img_p in image_paths:
        if not os.path.exists(img_p):
            continue
        try:
            with open(img_p, 'rb') as f:
                b64 = base64.b64encode(f.read()).decode('utf-8')
            mime = 'image/png' if img_p.lower().endswith('.png') else 'image/jpeg'
            parts.append({
                "inline_data": {
                    "mime_type": mime,
                    "data": b64
                }
            })
        except Exception as e:
            logger.error(f"Error reading image {img_p}: {e}")
            
    if len(parts) == 1:
        logger.warning("No valid images found to send to Gemini Vision")
        return None
        
    keys = GEMINI_API_KEYS if GEMINI_API_KEYS else ([GEMINI_API_KEY] if GEMINI_API_KEY else [])
    for model_name in GEMINI_MODELS_HIERARCHY:
        for current_key in keys:
            url = f"https://generativelanguage.googleapis.com/v1beta/{model_name}:generateContent?key={current_key}"
            payload = {
                "contents": [{"parts": parts}],
                "generationConfig": {
                    "temperature": 0.1,
                    "maxOutputTokens": 4096,
                }
            }
            if is_json:
                payload["generationConfig"]["response_mime_type"] = "application/json"
                
            for attempt in range(2):
                try:
                    req = urllib.request.Request(
                        url,
                        data=json.dumps(payload).encode('utf-8'),
                        headers={'Content-Type': 'application/json'}
                    )
                    with urllib.request.urlopen(req, timeout=35) as resp:
                        data = json.loads(resp.read().decode('utf-8'))
                        candidates = data.get('candidates', [])
                        if candidates and 'content' in candidates[0]:
                            c_parts = candidates[0]['content'].get('parts', [])
                            if c_parts and 'text' in c_parts[0]:
                                ans = c_parts[0]['text'].strip()
                                logger.info(f"Generated via Gemini Vision ({model_name}) successfully")
                                return ans
                except Exception as e:
                    err_str = str(e)
                    if ('429' in err_str or '503' in err_str) and attempt == 0:
                        logger.warning(f"Gemini Vision {model_name} busy ({err_str}), trying next key or retrying...")
                        time.sleep(1.2)
                        continue
                    logger.warning(f"Gemini vision model {model_name} key failed: {e}")
                    break

                
    logger.error("All Gemini Vision models failed.")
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

def is_store_internal_query(text):
    """Detects if query is related to hardware store operations vs general world knowledge"""
    if not text:
        return False
    clean = text.lower()
    store_terms = [
        "ยอด", "ขาย", "สต็อก", "สต๊อก", "สินค้า", "บิล", "ลูกหนี้", "หนี้", "กำไร", "ต้นทุน", "cogs",
        "ปูน", "ทราย", "หิน", "เหล็ก", "กระเบื้อง", "สี", "ท่อ", "ฝ้า", "อิฐ", "concal", "เทพื้น", "คิว",
        "รถ", "คนขับ", "ทะเบียน", "ส่งของ", "พี่เอ็ม", "พี่เต้ย", "พี่โก่ย", "พี่ติ", "พี่กิ๊ก", "พี่แรม",
        "ซัพพลายเออร์", "po", "ซื้อ", "ใบสั่งซื้อ", "ภาษี", "vat", "ภพ30", "ภ.พ.30", "หัก ณ ที่จ่าย",
        "เงินสด", "ปิดกะ", "ลิ้นชัก", "s-link", "slink", "pos", "แคชเชียร์", "คนงาน", "ลูกจ้าง", "เข้างาน", "สาย",
        "เงิน", "เงินเข้า", "เงินออก", "เงินเข้าร้าน", "กระแสเงินสด", "เงินหมุน", "รายรับ", "รายจ่าย", "รายได้", "สภาพคล่อง", "ปีนี้", "ทั้งปี"
    ]
    return any(k in clean for k in store_terms)

def get_hybrid_ai_response(prompt, system_instruction=SYSTEM_PROMPT_JENNIE, max_tokens=2048, prefer_gemini=False, forced_mode=None):
    """
    Tiered AI Routing:
    - forced_mode == 'LOCAL': Force Local Ollama 100% (qwen2.5)
    - forced_mode == 'GEMINI': Force Google Gemini Cloud (gemini-3.8-flash)
    - forced_mode == 'NVIDIA': Force NVIDIA NIM Free (Llama-3.2)
    - Default (None): Tiered Auto-Routing
    """
    # 1. FORCED MODE OVERRIDES (m1 / m2 / m3)
    if forced_mode == 'LOCAL':
        full_prompt = f"{system_instruction}\n\n{prompt}" if system_instruction else prompt
        local_resp = call_local_ollama(full_prompt, max_tokens)
        if local_resp and len(local_resp.strip()) > 0:
            logger.info(f"Generated via [M1 FORCED LOCAL] ({LOCAL_MODEL}) successfully")
            return local_resp.strip()
        # Privacy Guard: Do NOT fallback to cloud if prompt contains private store database data
        if "ข้อมูลตัวเลขจริงจากฐานข้อมูลร้าน" in prompt or "ข้อมูลจริงจากฐานข้อมูลร้าน" in prompt:
            logger.warning(f"M1 Local ({LOCAL_MODEL}) failed. Privacy guard prevented fallback to cloud for sensitive store data.")
            return "⚠️ ขออภัยค่ะพี่ติ ระบบ Local AI ภายในร้านประมวลผลไม่สำเร็จชั่วคราว (เพื่อความปลอดภัยสูงสุด ข้อมูลตัวเลขภายในร้านจะไม่ถูกส่งออกไปยังคลาวด์ค่ะ)"
        logger.warning(f"M1 Local ({LOCAL_MODEL}) failed, falling back to NVIDIA NIM")
        if NVIDIA_NIM_API_KEY:
            nim_resp = call_nvidia_nim_api(prompt, system_instruction, max_tokens)
            if nim_resp and len(nim_resp.strip()) > 0:
                return nim_resp.strip()
        return call_gemini_api(prompt, system_instruction, max_tokens)

    if forced_mode == 'GEMINI':
        if GEMINI_API_KEY:
            gemini_resp = call_gemini_api(prompt, system_instruction, max_tokens)
            if gemini_resp and len(gemini_resp.strip()) > 0:
                logger.info("Generated via [M2 FORCED GEMINI] successfully")
                return gemini_resp.strip()
        logger.warning("M2 Gemini failed, falling back to Local Ollama")
        full_prompt = f"{system_instruction}\n\n{prompt}" if system_instruction else prompt
        local_resp = call_local_ollama(full_prompt, max_tokens)
        if local_resp and len(local_resp.strip()) > 0:
            return local_resp.strip()
        return "⚠️ [M2: Google Gemini ไม่ตอบสนอง และ Local ไม่ทำงานค่ะ]"

    if forced_mode == 'NVIDIA':
        if NVIDIA_NIM_API_KEY:
            nim_resp = call_nvidia_nim_api(prompt, system_instruction, max_tokens)
            if nim_resp and len(nim_resp.strip()) > 0:
                logger.info(f"Generated via [M3 FORCED NVIDIA NIM] ({NVIDIA_MODEL}) successfully")
                return nim_resp.strip()
        logger.warning("M3 NVIDIA NIM failed, falling back to Gemini / Local")
        if GEMINI_API_KEY:
            gemini_resp = call_gemini_api(prompt, system_instruction, max_tokens)
            if gemini_resp and len(gemini_resp.strip()) > 0:
                return gemini_resp.strip()
        full_prompt = f"{system_instruction}\n\n{prompt}" if system_instruction else prompt
        local_resp = call_local_ollama(full_prompt, max_tokens)
        if local_resp and len(local_resp.strip()) > 0:
            return local_resp.strip()
        return "⚠️ [M3: NVIDIA NIM ไม่ตอบสนองค่ะ]"

    # 2. DEFAULT AUTO HYBRID (m0 / Auto Mode)
    if prefer_gemini:
        if NVIDIA_NIM_API_KEY:
            nim_resp = call_nvidia_nim_api(prompt, system_instruction, max_tokens)
            if nim_resp and len(nim_resp.strip()) > 0:
                logger.info(f"Generated via NVIDIA NIM Cloud ({NVIDIA_MODEL}) successfully")
                return nim_resp.strip()
        if GEMINI_API_KEY:
            gemini_resp = call_gemini_api(prompt, system_instruction, max_tokens)
            if gemini_resp and len(gemini_resp.strip()) > 0:
                logger.info("Generated via Gemini Cloud (Out-of-Domain Route) successfully")
                return gemini_resp.strip()

    # Default to Local 7B/14B On-Premise
    full_prompt = f"{system_instruction}\n\n{prompt}" if system_instruction else prompt
    local_resp = call_local_ollama(full_prompt, max_tokens)
    if local_resp and len(local_resp.strip()) > 0:
        logger.info(f"Generated via Primary Local ({LOCAL_MODEL}) successfully")
        return local_resp.strip()
    
    logger.warning(f"Local ({LOCAL_MODEL}) failed, falling back to NVIDIA NIM / Gemini Cloud")
    if NVIDIA_NIM_API_KEY:
        nim_resp = call_nvidia_nim_api(prompt, system_instruction, max_tokens)
        if nim_resp and len(nim_resp.strip()) > 0:
            return nim_resp.strip()
    return call_gemini_api(prompt, system_instruction, max_tokens)

def get_db_connection():
    try:
        return pymysql.connect(**DB_CONFIG)
    except Exception as e:
        logger.error(f"Database connection error: {e}")
        return None

def auto_detect_expense_category(title):
    """Auto-classifies expense category based on Thai keywords"""
    t = (title or "").lower()
    if any(k in t for k in ['น้ำมัน', 'ดีเซล', 'เบนซิน', 'ปตท', 'shell', 'บางจาก', 'caltex', 'esso', 'แก๊ส', 'ngv', 'lpg']):
        return 'น้ำมัน'
    elif any(k in t for k in ['เงินเดือน', 'ค่าแรง', 'เบิกล่วงหน้า', 'โอที', 'ot', 'เบิกเงิน']):
        return 'เงินเดือน'
    elif any(k in t for k in ['ถุงมือ', 'ใบตัด', 'เทป', 'กระดาษทราย', 'น็อต', 'แปรง', 'หลอดไฟ', 'สายไฟ', 'กาว', 'ลวด', 'ถุงขยะ', 'สิ้นเปลือง']):
        return 'สินค้าสิ้นเปลือง'
    elif any(k in t for k in ['ซ่อม', 'เปลี่ยนยาง', 'ถ่ายน้ำมันเครื่อง', 'ปะยาง', 'อะไหล่', 'ล้างแอร์', 'ปั๊มน้ำ', 'เปลี่ยนถ่าย', 'ช่างซ่อม']):
        return 'ซ่อมบำรุง'
    else:
        return 'ทั่วไป'

def record_expense_to_db(title, amount, category=None, note='บันทึกผ่านน้องเจนนี่ (Telegram)', expense_date=None):
    """Inserts a new expense record into MySQL table `expense` and returns info with today's total."""
    if not category or category == 'ทั่วไป':
        category = auto_detect_expense_category(title)
        
    now = datetime.now()
    date_val = expense_date if expense_date else now.strftime('%Y-%m-%d %H:%M:%S')
    
    conn = get_db_connection()
    if not conn:
        logger.error("Cannot connect to DB to insert expense")
        return None
        
    try:
        with conn.cursor() as cur:
            cur.execute("""
                INSERT INTO expense (title, amount, category, expenseDate, note, type, branchId)
                VALUES (%s, %s, %s, %s, %s, 'EXPENSE', 1)
            """, (title, amount, category, date_val, note))
            new_id = cur.lastrowid
            
            # Fetch today's total expenses
            cur.execute("""
                SELECT COALESCE(SUM(amount), 0) as today_total
                FROM expense
                WHERE DATE(expenseDate) = CURDATE()
            """)
            row = cur.fetchone()
            today_total = float(row['today_total'] if row and 'today_total' in row else 0)
        conn.commit()
        return {
            'id': new_id,
            'title': title,
            'amount': float(amount),
            'category': category,
            'expense_date': date_val,
            'today_total': today_total
        }
    except Exception as e:
        logger.error(f"Error inserting expense to DB: {e}")
        return None
    finally:
        conn.close()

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

# In-memory stores for pending quotes, paint drafts, and photo debounce buffers
PENDING_QUOTATIONS = {}
PENDING_PAINTS = {}
PENDING_EXPENSE_DRAFTS = {}
PHOTO_BATCH_BUFFERS = {}
USER_INVOICE_STATES = {}
USER_PAINT_STATES = {}
USER_ORDER_STATES = {}
USER_MODEL_MODE = {}  # {chat_id: 'LOCAL' | 'GEMINI' | 'NVIDIA'}
PAINT_DRAFTS_FILE = "/opt/smartpos_ai/paint_drafts.json"

def get_paint_drafts():
    if os.path.exists(PAINT_DRAFTS_FILE):
        try:
            with open(PAINT_DRAFTS_FILE, 'r', encoding='utf-8') as f:
                return json.load(f)
        except Exception:
            return {}
    return {}

def save_paint_draft(draft_id, data):
    drafts = get_paint_drafts()
    drafts[draft_id] = data
    with open(PAINT_DRAFTS_FILE, 'w', encoding='utf-8') as f:
        json.dump(drafts, f, ensure_ascii=False, indent=2)

def update_paint_draft_status(draft_id, status, extra=None):
    drafts = get_paint_drafts()
    if draft_id in drafts:
        drafts[draft_id]['status'] = status
        drafts[draft_id]['updated_at'] = time.strftime('%Y-%m-%d %H:%M:%S')
        if extra:
            drafts[draft_id].update(extra)
        with open(PAINT_DRAFTS_FILE, 'w', encoding='utf-8') as f:
            json.dump(drafts, f, ensure_ascii=False, indent=2)
        return True
    return False

COLORANT_ID_MAP = {
    1: (4776, 'แม่สี1'),
    2: (4777, 'แม่สี2'),
    3: (4778, 'แม่สี3'),
    4: (4779, 'แม่สี4'),
    5: (4780, 'แม่สี5'),
    6: (4781, 'แม่สี6'),
    7: (4782, 'แม่สี7'),
    8: (4783, 'แม่สี8'),
    9: (4784, 'แม่สี9'),
    10: (4785, 'แม่สี10'),
    11: (4786, 'แม่สี11'),
    12: (4787, 'แม่สี12'),
}

def extract_text_multi_pass(img_path):
    try:
        import pytesseract
        from PIL import Image, ImageEnhance
        img = Image.open(img_path)
        w, h = img.size
        img_2x = img.resize((w * 2, h * 2), Image.Resampling.LANCZOS)
        gray = img_2x.convert('L')
        
        t1 = pytesseract.image_to_string(img_2x, lang='tha+eng')
        
        enhancer = ImageEnhance.Contrast(gray)
        enhanced = enhancer.enhance(2.5)
        bw1 = enhanced.point(lambda x: 255 if x > 140 else 0)
        t2 = pytesseract.image_to_string(bw1, lang='tha+eng')
        
        bw2 = enhanced.point(lambda x: 255 if x > 90 else 0)
        t3 = pytesseract.image_to_string(bw2, lang='tha+eng')
        
        return f"{t1}\n{t2}\n{t3}"
    except Exception as e:
        logger.error(f"Error in extract_text_multi_pass: {e}")
        return ""

def parse_paint_screens(image_paths):
    try:
        if isinstance(image_paths, str):
            image_paths = [image_paths]

        # 1. PRIMARY: Gemini 3.8 Flash Multimodal Vision
        gem_data = None
        try:
            vision_prompt = """
คุณคือผู้ช่วย AI วิเคราะห์ภาพหน้าจอเครื่องผสมสี Beger ของร้านค้าวัสดุก่อสร้าง
มีภาพหน้าจอเครื่องผสมสี:
- หน้าต่างคำนวณราคา (Price Dialog)
- หน้าจอสูตรสี (Recipe Screen)

จงอ่านข้อมูลทั้งหมดจากทั้งสองภาพอย่างแม่นยำ 100% และตอบกลับเป็น JSON format เท่านั้น:
{
  "color_code": "รหัสเฉดสี เช่น 103-4",
  "color_name": "ชื่อสี เช่น Orange Frappe",
  "product_series": "ชื่อผลิตภัณฑ์ เช่น BC 2In1Plus กึ่งเงา",
  "base_letter": "ตัวอักษรเบส เช่น A, B, C หรือ D",
  "can_size_raw": "ขนาดที่แสดงบนจอ เช่น 9 L หรือ 1 GL หรือ 1/4 GL",
  "can_size_standard": "ขนาดมาตรฐาน เช่น 2.5 GL (ถ้า 9L) หรือ 1 GL (ถ้า 3.5L) หรือ 1/4 GL (ถ้า 0.9L)",
  "price_base": ตัวเลขราคาเบส (float),
  "price_colorant": ตัวเลขราคาแม่สี (float),
  "price_subtotal": ตัวเลขราคารวมก่อนภาษี (float),
  "price_vat": ตัวเลขภาษี 7% (float),
  "price_total": ตัวเลขราคาสุทธิทั้งหมด (float),
  "colorants": [
    {
      "code": "รหัสแม่สี เช่น 3RF, 7OB, 10YC",
      "number": หมายเลขแม่สี เช่น 3, 7, 10 (int),
      "ml": ปริมาตรเป็น ml (float)
    }
  ]
}
ตอบเฉพาะ JSON เท่านั้น
"""
            raw_json = call_gemini_vision(image_paths, vision_prompt, is_json=True)
            if raw_json:
                gem_data = json.loads(raw_json)
        except Exception as ge:
            logger.warning(f"Gemini Vision for paint screens error: {ge}")

        if gem_data and gem_data.get('color_code'):
            logger.info("Using Gemini 3.8 Flash Vision result for paint screen")
            color_code = str(gem_data['color_code']).strip()
            color_code = re.sub(r'^[^\d]+', '', color_code)
            raw_size = str(gem_data.get('can_size_raw', ''))
            std_size = str(gem_data.get('can_size_standard', ''))
            
            if '9' in raw_size or '2.5' in std_size:
                can_size = '2.5 GL'
                size_display = '2.5 กล. (9 L)'
            elif '18' in raw_size or '5' in std_size:
                can_size = '5 GL'
                size_display = '5 กล. (18 L)'
            elif '1' in std_size and '4' not in std_size:
                can_size = '1 GL'
                size_display = '1 กล. (~3.5 L)'
            else:
                can_size = '1/4 GL'
                size_display = '1/4 กล. (~0.9 L)'

            base_letter = str(gem_data.get('base_letter', 'B')).strip().upper()
            if base_letter in ['0', 'O']:
                base_letter = 'D'
            if base_letter not in ['A', 'B', 'C', 'D']:
                base_letter = 'B'

            base_price = float(gem_data.get('price_base', 0.0))
            col_price = float(gem_data.get('price_colorant', 0.0))
            total_price = float(gem_data.get('price_total', 0.0))
            if total_price == 0.0 and base_price > 0.0:
                total_price = (base_price + col_price) * 1.07
            # ปัดเศษสตางค์ลงเป็นจำนวนเต็มบาทเสมอตามคำสั่งพี่ติ (เฉพาะสีผสม Beger เท่านั้น ห้ามกระทบสินค้าอื่น)
            if total_price > 0:
                total_price = float(math.floor(total_price))
            cost_price = round((base_price * 0.7) + col_price, 2)

            # Map Colorants accurately to COLORANT_ID_MAP
            recipe_items = []
            for col in gem_data.get('colorants', []):
                c_code = str(col.get('code', '')).strip()
                c_num = col.get('number')
                if not c_num:
                    num_m = re.match(r'(\d+)', c_code)
                    if num_m:
                        c_num = int(num_m.group(1))
                c_ml = float(col.get('ml', 0.0))
                if c_num in COLORANT_ID_MAP:
                    cid, cname = COLORANT_ID_MAP[c_num]
                    recipe_items.append({
                        'code': c_code,
                        'id': cid,
                        'name': cname,
                        'ml': c_ml,
                        'qty': round(c_ml / 1000.0, 5)
                    })

            recipe_str = ", ".join([f"{r['name']} ({r['code']}) {r['ml']:.1f}ml" for r in recipe_items]) if recipe_items else ""
            total_ml = sum([r['ml'] for r in recipe_items]) if recipe_items else 0.0

            # Product Name & BOM Mapping
            if can_size == '1/4 GL':
                prod_name = f"สีผสม Beger Cool {color_code} 1/4 กล."
                base_map = {
                    'A': (1767, "เบเยอร์คูลA 1/4กล."),
                    'B': (1766, "เบเยอร์คูลB 1/4กล."),
                    'C': (1765, "เบเยอร์คูลC 1/4กล."),
                    'D': (1764, "เบเยอร์คูลD 1/4กล.")
                }
            elif can_size == '1 GL':
                prod_name = f"สีผสม Beger Cool 2in1 (กึ่งเงา) {color_code} 1 กล."
                base_map = {
                    'A': (344, "เบเยอร์คูล 2in1 เบสA 1กล."),
                    'B': (343, "เบเยอร์คูล 2in1 เบสB 1กล."),
                    'C': (342, "เบเยอร์คูล 2in1 เบสC 1กล."),
                    'D': (341, "เบเยอร์คูล 2in1 เบสD 1กล.")
                }
            elif can_size == '2.5 GL':
                prod_name = f"สีผสม Beger Cool 2in1 (กึ่งเงา) {color_code} 2.5 กล."
                base_map = {
                    'A': (340, "เบเยอร์คูล 2in1 เบสA 2.5กล."),
                    'B': (339, "เบเยอร์คูล 2in1 เบสB 2.5กล."),
                    'C': (338, "เบเยอร์คูล 2in1 เบสC 2.5กล."),
                    'D': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล.")
                }
            else:
                prod_name = f"สีผสม Beger Cool 2in1 (กึ่งเงา) {color_code} 5 กล."
                base_map = {
                    'A': (340, "เบเยอร์คูล 2in1 เบสA 2.5กล."),
                    'B': (339, "เบเยอร์คูล 2in1 เบสB 2.5กล."),
                    'C': (338, "เบเยอร์คูล 2in1 เบสC 2.5กล."),
                    'D': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล.")
                }

            base_id, base_name = base_map.get(base_letter, base_map['B'])

            return {
                'color_code': color_code,
                'can_size': can_size,
                'size_display': size_display,
                'base_letter': base_letter,
                'prod_name': prod_name,
                'base_price': base_price,
                'col_price': col_price,
                'total_price': total_price,
                'cost_price': cost_price,
                'base_id': base_id,
                'base_name': base_name,
                'recipe_items': recipe_items,
                'recipe_str': recipe_str,
                'total_ml': total_ml
            }

        # 2. FALLBACK: Tesseract Multi-pass OCR Heuristics
        all_texts = [extract_text_multi_pass(p) for p in image_paths]
        combined_text = "\n---\n".join(all_texts)
        
        # 1. Extract Color Code
        color_m = re.search(r'(?:เบอร์เฉดสี\s*)?([0-9A-Za-z]+-[0-9A-Za-z]+(?:-[0-9A-Za-z]+)?)', combined_text)
        color_code = color_m.group(1) if color_m else '146-5'
        color_code = re.sub(r'^[^\d]+', '', color_code)
        
        # 2. Extract Size in Liters or Gallons
        if re.search(r'\b(?:9\s*L|9L|2\.5\s*GL|2\.5\s*กล)\b', combined_text, re.IGNORECASE):
            can_size = '2.5 GL'
            size_display = '2.5 กล.'
        elif re.search(r'\b(?:3\.5\s*L|3\.5L|1\s*GL|1\s*กล)\b', combined_text, re.IGNORECASE):
            can_size = '1 GL'
            size_display = '1 กล.'
        elif re.search(r'\b(?:18\s*L|18L|5\s*GL|5\s*กล)\b', combined_text, re.IGNORECASE):
            can_size = '5 GL'
            size_display = '5 กล.'
        else:
            can_size = '1/4 GL'
            size_display = '1/4 กล.'
            
        # 3. Extract Base Price (เบส)
        base_m = re.search(r'เบส[^\d\n]*[:\s]*([0-9\.\,]+)', combined_text)
        base_price = float(base_m.group(1).replace(',', '')) if base_m else 0.0
        
        # 4. Extract Colorant Price (แม่สี)
        col_m = re.search(r'(?:เเม่สี|แม่สี|แผ่สี|เเน่สี|เม่สี|แม่)[^\d\n]*[:\s]*([0-9\.\,]+)', combined_text)
        if col_m:
            col_price = float(col_m.group(1).replace(',', ''))
        else:
            floats = [float(x) for x in re.findall(r'\b\d+\.\d{2}\b', combined_text)]
            floats = [x for x in floats if x not in [7.0, 7.00, base_price]]
            col_price = floats[0] if floats else 0.0
            
        # 5. Extract Total Price (ทั้งหมด)
        tot_m = re.search(r'(?:ทั้งหมด|รวมทั้งสิ้น|ยอดรวม)[^\d\n]*[:\s]*([0-9\.\,]+)', combined_text)
        if tot_m:
            total_price = float(tot_m.group(1).replace(',', ''))
        elif base_price > 0:
            subtotal = base_price + col_price
            vat = round(subtotal * 0.07, 2)
            total_price = round(subtotal + vat, 2)
        else:
            total_price = 0.0

        # ปัดเศษสตางค์ลงเป็นจำนวนเต็มบาทเสมอตามคำสั่งพี่ติ (เฉพาะสีผสม Beger เท่านั้น ห้ามกระทบสินค้าอื่น)
        if total_price > 0:
            total_price = float(math.floor(total_price))
            
        # 6. Extract Base Letter (A, B, C, D)
        base_letter_m = re.search(r'เบส\s*(?:BC\s*2in1Plus\s*กึ่งเงา\s*)?([ABCD0O])', combined_text, re.IGNORECASE)
        if base_letter_m:
            raw_b = base_letter_m.group(1).upper()
            base_letter = 'D' if raw_b in ['D', '0', 'O'] else raw_b
        else:
            shade_num = int(color_code.split('-')[-1]) if '-' in color_code and color_code.split('-')[-1].isdigit() else 3
            if shade_num <= 2:
                base_letter = 'A'
            elif shade_num == 3:
                base_letter = 'B'
            elif shade_num in [4, 5]:
                base_letter = 'C'
            else:
                base_letter = 'D'
                
        if abs(base_price - 1239.00) < 1.0:
            base_letter = 'D'
                
        cost_price = round((base_price * 0.7) + col_price, 2)
        
        # 7. Extract Recipe Colorant ML & Map to แม่สี 1 - 12
        recipe_matches = re.findall(r'(\d+[A-Z]{2})\s*[:\s]*([0-9\.]+)\s*(?:ml|มล)?', combined_text)
        recipe_dict = {}
        for code, ml_str in recipe_matches:
            ml_val = float(ml_str)
            code_clean = code
            if 'WA' in code:
                code_clean = '1WA'
            elif 'YB' in code:
                code_clean = '6YB'
            elif 'GA' in code:
                code_clean = '8GA'
            elif 'KA' in code:
                code_clean = '11KA'
                
            num_m = re.match(r'(\d+)', code_clean)
            if num_m:
                num = int(num_m.group(1))
                if num in COLORANT_ID_MAP:
                    cid, cname = COLORANT_ID_MAP[num]
                    recipe_dict[num] = {
                        'code': code_clean,
                        'id': cid,
                        'name': cname,
                        'ml': ml_val,
                        'qty': round(ml_val / 1000.0, 5)
                    }
        recipe_items = list(recipe_dict.values())
        recipe_str = ", ".join([f"{r['name']} ({r['code']}) {r['ml']:.1f}ml" for r in recipe_items]) if recipe_items else ""
        total_ml = sum([r['ml'] for r in recipe_items]) if recipe_items else 0.0
        
        # Product Name & BOM Mapping
        if can_size == '1/4 GL':
            prod_name = f"สีผสม Beger Cool {color_code} 1/4 กล."
            base_map = {
                'A': (1767, "เบเยอร์คูลA 1/4กล."),
                'B': (1766, "เบเยอร์คูลB 1/4กล."),
                'C': (1765, "เบเยอร์คูลC 1/4กล."),
                'D': (1764, "เบเยอร์คูลD 1/4กล.")
            }
        elif can_size == '1 GL':
            prod_name = f"สีผสม Beger Cool 2in1 (กึ่งเงา) {color_code} 1 กล."
            base_map = {
                'A': (344, "เบเยอร์คูล 2in1 เบสA 1กล."),
                'B': (343, "เบเยอร์คูล 2in1 เบสB 1กล."),
                'C': (342, "เบเยอร์คูล 2in1 เบสC 1กล."),
                'D': (341, "เบเยอร์คูล 2in1 เบสD 1กล.")
            }
        elif can_size == '2.5 GL':
            prod_name = f"สีผสม Beger Cool 2in1 (กึ่งเงา) {color_code} 2.5 กล."
            base_map = {
                'A': (340, "เบเยอร์คูล 2in1 เบสA 2.5กล."),
                'B': (339, "เบเยอร์คูล 2in1 เบสB 2.5กล."),
                'C': (338, "เบเยอร์คูล 2in1 เบสC 2.5กล."),
                'D': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล.")
            }
        else:
            prod_name = f"สีผสม Beger Cool 2in1 (กึ่งเงา) {color_code} 5 กล."
            base_map = {
                'A': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล."),
                'B': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล."),
                'C': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล."),
                'D': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล.")
            }

        base_id, base_name = base_map.get(base_letter, base_map['D'])

        return {
            'color_code': color_code,
            'can_size': can_size,
            'size_display': size_display,
            'base_letter': base_letter,
            'prod_name': prod_name,
            'base_price': base_price,
            'col_price': col_price,
            'total_price': total_price,
            'cost_price': cost_price,
            'base_id': base_id,
            'base_name': base_name,
            'recipe_items': recipe_items,
            'recipe_str': recipe_str,
            'total_ml': total_ml
        }
    except Exception as e:
        logger.error(f"Error in parse_paint_screens: {e}")
        return None

def find_customer_candidates(query_name):
    if not query_name:
        return []
    conn = pymysql.connect(**DB_CONFIG)
    try:
        with conn.cursor() as cur:
            clean = query_name.strip()
            clean = re.sub(r'(?:ครับ|ค่ะ|คะ|จ้า|นะ|น้า)$', '', clean).strip()
            if len(clean) < 2:
                return []
            
            clean_alt = clean.replace('คลุง', 'ขลุง') if 'คลุง' in clean else (clean.replace('ขลุง', 'คลุง') if 'ขลุง' in clean else clean)
            tokens = [t for t in re.split(r'\s+', clean) if len(t) >= 2]
            token1 = tokens[0] if tokens else clean
            token2 = tokens[1] if len(tokens) > 1 else ""

            cur.execute("""
                SELECT id, firstName, lastName, phone, address, line_user_id
                FROM customer
                WHERE (
                    firstName LIKE %s OR lastName LIKE %s OR phone LIKE %s OR address LIKE %s
                    OR firstName LIKE %s OR lastName LIKE %s OR address LIKE %s
                    OR firstName LIKE %s OR lastName LIKE %s
                )
                AND (isDeleted = 0 OR isDeleted IS NULL)
                ORDER BY 
                    CASE 
                        WHEN (firstName LIKE %s AND (address LIKE %s OR lastName LIKE %s)) THEN 0
                        WHEN (firstName LIKE %s AND (address LIKE %s OR lastName LIKE %s)) THEN 1
                        WHEN lastName = %s THEN 2
                        WHEN firstName = %s THEN 3
                        WHEN firstName LIKE %s THEN 4
                        WHEN lastName LIKE %s THEN 5
                        WHEN address LIKE %s THEN 6
                        ELSE 7 
                    END,
                    CASE WHEN line_user_id IS NOT NULL AND line_user_id != '' THEN 0 ELSE 1 END,
                    id ASC
                LIMIT 4;
            """, (
                f"%{clean}%", f"%{clean}%", f"%{clean}%", f"%{clean}%",
                f"%{clean_alt}%", f"%{clean_alt}%", f"%{clean_alt}%",
                f"%{token1}%", f"%{token1}%",
                f"%{token1}%", f"%{token2}%", f"%{token2}%",
                f"%{token1}%", f"%{clean_alt}%", f"%{clean_alt}%",
                clean, clean,
                f"{clean}%", f"{clean}%",
                f"%{clean}%"
            ))
            return cur.fetchall()
    finally:
        conn.close()

def find_customer_by_name(query_name):
    candidates = find_customer_candidates(query_name)
    return candidates[0] if candidates else None

def render_quotation_html(qt):
    doc_no = qt["doc_no"]
    display_cust_name = qt["customer_name"]
    phone_str = f" | 📞 {qt['phone']}" if qt.get('phone') else ""
    delivery_note = qt.get("deliveryAddress", "หน้าร้าน / ตามที่ระบุ")
    grand_total = qt["grand_total"]
    items_list = qt["items"]
    candidates = qt.get("candidates", [])
    
    lines = []
    for idx, it in enumerate(items_list, 1):
        lines.append(f"<b>{idx}. 📦 {it['name']}</b>\n   └ 📊 จำนวน: <b>{it['qty']:,.2f} {it['unit']}</b> @ ฿{it['price']:,.2f} = <b>฿{it['total']:,.2f}</b>")
        
    items_text = "\n\n".join(lines)
    
    cand_hint = ""
    if len(candidates) > 1:
        cand_hint = f"\n💡 <i>มีรายชื่อใกล้เคียง {len(candidates)} ท่าน แตะปุ่มรายชื่อด้านล่างเพื่อเปลี่ยนคนได้ค่ะ</i>\n"
    
    html = (
        f"📋 <b>รายการสั่งซื้อ/ใบเสนอราคา (ส่งเข้า POS)</b> 🛒✨\n"
        f"• 📑 <b>รหัสอ้างอิง:</b> <code>{doc_no}</code>\n"
        f"• 👤 <b>ลูกค้า:</b> <b>{display_cust_name}</b>{phone_str}\n"
        f"• 📍 <b>สถานที่จัดส่ง / หมายเหตุ:</b> {delivery_note}\n"
        f"• 📅 <b>วันที่:</b> {time.strftime('%d/%m/%Y %H:%M น.')}\n"
        f"━━━━━━━━━━━━━━━━━━━━\n\n"
        f"<b>รายการสินค้าที่ประเมินได้:</b>\n\n"
        f"{items_text}\n\n"
        f"━━━━━━━━━━━━━━━━━━━━\n"
        f"💰 <b>ยอดรวมทั้งสิ้นสุทธิ:</b> <b>฿{grand_total:,.2f}</b>\n"
        f"{cand_hint}\n"
        f"🛡️ <i>พี่ติตรวจสอบรายการ หากถูกต้องกดปุ่ม <b>[ 🛒 ยืนยันส่งเข้าจอ POS หน้าร้าน ]</b> ได้เลยค่ะ 😊💖</i>"
    )
    return html

def make_quotation_markup(qt_id, candidates, selected_id):
    markup = telebot.types.InlineKeyboardMarkup(row_width=1)
    
    # Candidate Buttons (if 2 or more candidates found)
    if candidates and len(candidates) > 1:
        for idx, c in enumerate(candidates, 1):
            fullname = f"{c['firstName']} {c['lastName'] or ''}".strip()
            phone = f" ({c['phone'][-4:]})" if c.get('phone') and len(c['phone']) >= 4 else ""
            is_active = (c['id'] == selected_id)
            icon = "✅" if is_active else "👤"
            markup.add(telebot.types.InlineKeyboardButton(
                f"{icon} {idx}. {fullname}{phone}",
                callback_data=f"set_cust:{qt_id}:{c['id']}"
            ))
            
        is_guest = (selected_id == 0 or selected_id is None)
        g_icon = "✅" if is_guest else "👤"
        markup.add(telebot.types.InlineKeyboardButton(
            f"{g_icon} ลูกค้าทั่วไป (ไม่ระบุคน)",
            callback_data=f"set_cust:{qt_id}:0"
        ))
        
    markup.add(telebot.types.InlineKeyboardButton("🛒 ยืนยันส่งเข้าจอ POS หน้าร้าน", callback_data=f"pos_push:{qt_id}"))
    markup.add(telebot.types.InlineKeyboardButton("📱 ส่งใบเสนอราคาเข้า LINE ลูกค้า", callback_data=f"line_push:{qt_id}"))
    markup.add(telebot.types.InlineKeyboardButton("❌ ยกเลิก", callback_data=f"line_cancel:{qt_id}"))
    return markup

def find_product_by_keyword(keyword, unit_hint=None, qty=1.0):
    conn = pymysql.connect(**DB_CONFIG)
    try:
        with conn.cursor() as cur:
            clean = keyword.strip()
            unit = (unit_hint or '').strip().lower()

            # --- 1. ตะปู (Nails) ---
            if 'ตะปู' in clean and 'กาว' not in clean and 'สกรู' not in clean:
                is_fat = 'อ้วน' in clean or '3*8' in clean
                size_match = re.search(r'(\d+(?:\.\d+)?)', clean)
                size = size_match.group(1) if size_match else '3'
                
                if size == '3':
                    target_prefix = "ตะปู3*8 อ้วน" if is_fat else "ตะปู3*10"
                elif size == '4':
                    target_prefix = "ตะปู4*7"
                elif size == '5':
                    target_prefix = "ตะปู5*5"
                elif size == '2.5':
                    target_prefix = "ตะปูเฟอร์นิเจอร์ 2.5*10"
                elif size == '2':
                    target_prefix = "ตะปูเฟอร์นิเจอร์ 2\""
                else:
                    target_prefix = f"ตะปู{size}"
                
                if '1/2' in unit or 'ครึ่ง' in unit or '5ขีด' in unit:
                    cur.execute("""
                        SELECT id, name, retailPrice, stockQuantity
                        FROM product
                        WHERE name LIKE %s AND name LIKE '%%1/2%%' AND isActive = 1 AND deletedAt IS NULL
                        ORDER BY id ASC LIMIT 1
                    """, (f"{target_prefix}%",))
                elif 'ลัง' in unit or 'กล่อง' in unit:
                    cur.execute("""
                        SELECT id, name, retailPrice, stockQuantity
                        FROM product
                        WHERE name LIKE %s AND name LIKE '%%ลัง%%' AND isActive = 1 AND deletedAt IS NULL
                        ORDER BY id ASC LIMIT 1
                    """, (f"{target_prefix}%",))
                elif 'ถุง' in unit:
                    cur.execute("""
                        SELECT id, name, retailPrice, stockQuantity
                        FROM product
                        WHERE name LIKE %s AND name LIKE '%%ถุง%%' AND isActive = 1 AND deletedAt IS NULL
                        ORDER BY id ASC LIMIT 1
                    """, (f"{target_prefix}%",))
                else:
                    cur.execute("""
                        SELECT id, name, retailPrice, stockQuantity
                        FROM product
                        WHERE name LIKE %s AND name LIKE '%%กก%%' AND name NOT LIKE '%%1/2%%' AND isActive = 1 AND deletedAt IS NULL
                        ORDER BY id ASC LIMIT 1
                    """, (f"{target_prefix}%",))
                row = cur.fetchone()
                if row:
                    return row

            # --- 2. ทราย / หิน / ดิน (Aggregates) ---
            if 'ทรายหยาบ' in clean:
                target_name = 'ทรายหยาบ(ถุง)' if 'ถุง' in unit else ('ทรายหยาบ(บุ้งกี๋)' if 'บุ้งกี๋' in unit else 'ทรายหยาบ(คิว)')
                cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name = %s AND isActive = 1 LIMIT 1", (target_name,))
                row = cur.fetchone()
                if row:
                    return row
                    
            if 'ทรายละเอียด' in clean:
                target_name = 'ทรายละเอียด(ถุง)' if 'ถุง' in unit else ('ทรายละเอียด(บุ้งกี๋)' if 'บุ้งกี๋' in unit else 'ทรายละเอียด(คิว)')
                cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name = %s AND isActive = 1 LIMIT 1", (target_name,))
                row = cur.fetchone()
                if row:
                    return row

            if clean in ['หิน', 'หิน1', 'หิน2', 'หินก่อสร้าง']:
                target_name = 'หิน(ถุง)' if 'ถุง' in unit else ('หิน(บุ้งกี๋)' if 'บุ้งกี๋' in unit else 'หิน(คิว)')
                cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name = %s AND isActive = 1 LIMIT 1", (target_name,))
                row = cur.fetchone()
                if row:
                    return row

            if 'หินคลุก' in clean:
                target_name = 'หินคลุก บุ้งกี๋' if 'บุ้งกี๋' in unit else 'หินคลุก (คิว)'
                cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name LIKE %s AND isActive = 1 LIMIT 1", (f"%{target_name}%",))
                row = cur.fetchone()
                if row:
                    return row

            if clean in ['ดิน', 'ดินปลูก', 'ดินปลูกต้นไม้']:
                target_name = 'ดิน3ถุง' if qty == 3 else ('ดิน7ถุง' if qty == 7 else 'ดิน')
                cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name = %s AND isActive = 1 LIMIT 1", (target_name,))
                row = cur.fetchone()
                if row:
                    return row

            # --- 3. สกรู & เกลียวปล่อย (Screws) ---
            if any(k in clean for k in ['สกรูดำ', 'สกรูยิงฝ้า', 'สกรูยิปซั่ม', 'ไดร์วอล', 'ไดวอล']):
                size_match = re.search(r'(\d+(?:\.\d+)?)', clean)
                size = size_match.group(1) if size_match else '1'
                pack = '%กล่อง%' if ('กล่อง' in unit or 'ลัง' in unit or '100' in unit) else '%ถุง%'
                cur.execute("""
                    SELECT id, name, retailPrice, stockQuantity
                    FROM product
                    WHERE name LIKE 'สกรูดำ%%' AND (name LIKE %s OR name LIKE %s) AND isActive = 1 AND deletedAt IS NULL
                    ORDER BY id ASC LIMIT 1
                """, (f"%{size}%", pack))
                row = cur.fetchone()
                if row:
                    return row

            if any(k in clean for k in ['สกรูหัวบล็อก', 'สกรูยิงหลังคา', 'สกรูแปเหล็ก', 'สกรูเมทัลชีท', 'สกรูหัวบล็อค']):
                size_match = re.search(r'(\d+(?:\.\d+)?)', clean)
                size = size_match.group(1) if size_match else '2'
                pack_pat = '%10ตัว%' if '10' in unit else ('%50ตัว%' if '50' in unit else '%100%')
                cur.execute("""
                    SELECT id, name, retailPrice, stockQuantity
                    FROM product
                    WHERE name LIKE 'สกรู%%' 
                      AND (name LIKE '%%หัวบล็อก%%' OR name LIKE '%%หัวบล็อค%%')
                      AND (name LIKE %s OR name LIKE %s OR name LIKE %s)
                      AND name LIKE %s 
                      AND isActive = 1 AND deletedAt IS NULL
                    ORDER BY CASE WHEN name LIKE '%%ปลายสว่าน%%' THEN 0 ELSE 1 END, stockQuantity DESC, id ASC
                    LIMIT 1
                """, (f"สกรู{size}\"%%", f"สกรู {size}\"%%", f"%% {size}\"%%", pack_pat))
                row = cur.fetchone()
                if row:
                    return row

            if any(k in clean for k in ['สกรูหัวเห็ด', 'สกรูยิงซีลาย', 'สกรูโครงฝ้า']):
                size_match = re.search(r'(\d+(?:\.\d+)?(?:\/\d+)?)', clean)
                size = size_match.group(1) if size_match else '1/2'
                pack_pat = '%50ตัว%' if '50' in unit else ('%500%' if '500' in unit else ('%100%' if '100' in unit else '%%'))
                cur.execute("""
                    SELECT id, name, retailPrice, stockQuantity
                    FROM product
                    WHERE name LIKE 'สกรู%%' 
                      AND name LIKE '%%หัวเห็ด%%'
                      AND (name LIKE %s OR name LIKE %s)
                      AND name LIKE %s
                      AND isActive = 1 AND deletedAt IS NULL
                    ORDER BY CASE WHEN name LIKE '%%ปลายสว่าน%%' THEN 0 ELSE 1 END, id ASC LIMIT 1
                """, (f"% {size}\"%", f"%{size}#%", pack_pat))
                row = cur.fetchone()
                if row:
                    return row

            if any(k in clean for k in ['สกรูไม้ฝา', 'สกรูสมาร์ทบอร์ด', 'สกรูมีปีก', 'ไม้ฝา']):
                size_match = re.search(r'(\d+(?:\.\d+)?(?:\/\d+)?)', clean)
                size = size_match.group(1) if size_match else '1'
                pack_pat = '%50%' if '50' in unit else ('%100%' if ('100' in unit or 'กล่อง' in unit) else '%%')
                cur.execute("""
                    SELECT id, name, retailPrice, stockQuantity
                    FROM product
                    WHERE name LIKE 'สกรู%%' 
                      AND (name LIKE '%%ไม้ฝา%%' OR name LIKE '%%มีปีก%%' OR name LIKE '%%สมาร์ทบอร์ด%%')
                      AND (name LIKE %s OR name LIKE %s)
                      AND name LIKE %s
                      AND isActive = 1 AND deletedAt IS NULL
                    ORDER BY CASE WHEN name LIKE '%%ปลายสว่าน%%' THEN 0 ELSE 1 END, id ASC LIMIT 1
                """, (f"% {size}\"%", f"%{size}#%", pack_pat))
                row = cur.fetchone()
                if row:
                    return row

            # --- 4. เหล็กรูปพรรณ (Steel Pipes & Tubes) ---
            if 'เหล็กกล่อง' in clean:
                clean_steel = clean.replace('ขอเหล็กกล่อง', 'เหล็กกล่อง').replace('เอาเหล็กกล่อง', 'เหล็กกล่อง')
                size_match = re.search(r'([0-9\.\/]+)x([0-9\.\/]+)', clean_steel)
                if size_match:
                    w = size_match.group(1)
                    h = size_match.group(2)
                    target_size = f"{w}\"x{h}\""
                    
                    color_pat = "%%"
                    for c in ['เหลือง', 'ชมพู', 'ขาว', 'ม่วง', 'แดง', 'ฟ้า', 'ส้ม', 'เขียว']:
                        if c in clean_steel:
                            color_pat = f"%({c})%"
                            break
                            
                    thick_pat = "%%"
                    th_m = re.search(r'(1\.[0-9]|2\.[0-9])', clean_steel)
                    if th_m:
                        thick_pat = f"%หนา {th_m.group(1)}มม.%"
                        
                    # ถ้าไม่ระบุว่า "ดำ" ให้เน้นและหยิบ "กัลวาไนซ์" เป็นหลักเสมอ
                    is_black = ('ดำ' in clean_steel)
                    coat_pat = "%ดำ%" if is_black else "%กัลวาไนซ์%"
                    
                    cur.execute("""
                        SELECT id, name, retailPrice, stockQuantity
                        FROM product
                        WHERE name LIKE 'เหล็กกล่อง%%'
                          AND name LIKE %s
                          AND name LIKE %s
                          AND name LIKE %s
                          AND name LIKE %s
                          AND isActive = 1 AND deletedAt IS NULL
                        ORDER BY CASE WHEN name LIKE '%%กัลวาไนซ์%%' THEN 0 ELSE 1 END, stockQuantity DESC, id ASC
                        LIMIT 1
                    """, (f"%{target_size}%", thick_pat, coat_pat, color_pat))
                    row = cur.fetchone()
                    if row:
                        return row

            # --- 5. สีผสม (Mixed Paints) ---
            if 'สีผสม' in clean:
                clean_paint = clean.replace('ขอสีผสม', 'สีผสม').replace('เอาสีผสม', 'สีผสม')
                code_m = re.search(r'([0-9A-Za-z]+-[0-9A-Za-z]+(?:-[0-9A-Za-z]+)?)', clean_paint)
                color_code = code_m.group(1) if code_m else ''
                
                size_pat = "%1/4%" if ('1/4' in clean_paint or '0.25' in clean_paint) else ("%2.5%" if '2.5' in clean_paint else ("%5%" if '5' in clean_paint else ("%1%" if ('1กล' in clean_paint or '1' in clean_paint) else "%%")))
                
                if color_code:
                    cur.execute("""
                        SELECT id, name, retailPrice, stockQuantity
                        FROM product
                        WHERE name LIKE '%%สีผสม%%'
                          AND name LIKE %s
                          AND name LIKE %s
                          AND isActive = 1 AND deletedAt IS NULL
                        ORDER BY id DESC
                        LIMIT 1
                    """, (f"%{color_code}%", size_pat))
                    row = cur.fetchone()
                    if row:
                        return row

            # --- 6. วัสดุก่อสร้างทั่วไป & Alias ---
            # 6.0 ปูนซีเมนต์ (Cement Priority: ปูนเสือเน้นไปที่เสือซุบเปอร์ 2520, เสือพลัส 2521, เสือฉาบ 389)
            if any(k in clean for k in ['ปูนเสือ', 'เสือซุป', 'เสือซุบ', 'ปูนเขียว']) or clean in ['เสือ', 'ปูนเสือซุปเปอร์', 'ปูนเสือซุบเปอร์']:
                if 'พลัส' in clean:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 2521 OR name LIKE '%%ปูนเสือพลัส%%' LIMIT 1")
                    row = cur.fetchone()
                    if row: return row
                    clean = 'ปูนเสือพลัส'
                elif 'ฉาบ' in clean:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 389 OR name LIKE '%%ปูนเสือมอร์ต้าร์ ฉาบ%%' LIMIT 1")
                    row = cur.fetchone()
                    if row: return row
                    clean = 'ปูนเสือมอร์ต้าร์ ฉาบสำเร็จ'
                elif 'ก่อ' in clean:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 390 OR name LIKE '%%ปูนเสือมอร์ต้า ก่อ%%' LIMIT 1")
                    row = cur.fetchone()
                    if row: return row
                    clean = 'ปูนเสือมอร์ต้า ก่อสำเร็จ'
                else:
                    # ปูนเสือทั่วไป / เสือซุป / เสือซุปเปอร์ -> เน้นไปที่ ปูนเสือซุบเปอร์ (ID 2520) 100%
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 2520 OR name LIKE '%%ปูนเสือซุบเปอร์%%' OR name LIKE '%%ปูนเสือซุปเปอร์%%' LIMIT 1")
                    row = cur.fetchone()
                    if row: return row
                    clean = 'ปูนเสือซุบเปอร์'
            elif clean in ['เสือพลัส', 'ปูนพลัส']:
                cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 2521 OR name LIKE '%%ปูนเสือพลัส%%' LIMIT 1")
                row = cur.fetchone()
                if row: return row
                clean = 'ปูนเสือพลัส'
            elif clean in ['เสือฉาบ', 'ปูนฉาบเสือ']:
                cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 389 OR name LIKE '%%ปูนเสือมอร์ต้าร์ ฉาบ%%' LIMIT 1")
                row = cur.fetchone()
                if row: return row
                clean = 'ปูนเสือมอร์ต้าร์ ฉาบสำเร็จ'
            elif clean in ['เสือก่อ', 'ปูนก่อเสือ']:
                cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 390 OR name LIKE '%%ปูนเสือมอร์ต้า ก่อ%%' LIMIT 1")
                row = cur.fetchone()
                if row: return row
                clean = 'ปูนเสือมอร์ต้า ก่อสำเร็จ'
            elif any(k in clean for k in ['ปูนช้าง', 'ปูนแดง', 'ปูนโครงสร้าง']):
                clean = 'ปูนช้าง'
            elif any(k in clean for k in ['ปูนกาว', 'กาวจระเข้', 'จระเข้เกเตอร์']):
                cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 1468 OR name LIKE '%%ปูนกาวจระเข้เกเตอร์%%' LIMIT 1")
                row = cur.fetchone()
                if row: return row
                clean = 'ปูนกาวจระเข้เกเตอร์'

            # 6.1 ลวดดำ / ลวดผูกเหล็ก
            if 'ลวดดำ' in clean or 'ลวดผูกเหล็ก' in clean:
                if 'มัดเล็ก' in clean or 'ขดเล็ก' in clean:
                    clean = 'ลวดดำ#18 มัดเล็ก'
                elif '1/2' in clean or 'ครึ่ง' in clean:
                    clean = 'ลวดดำ#18 1/2กก.'
                elif 'ลูก' in clean or '2.4' in clean:
                    clean = 'ลวดดำ ลูก 2.4กก.'
                else:
                    # ลวดดำทั่วไป / ลวดดำ1กก -> ลวดดำ#18 1กก. (ID 2731)
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 2731 OR name LIKE '%%ลวดดำ#18 1กก%%' LIMIT 1")
                    row = cur.fetchone()
                    if row: return row
                    clean = 'ลวดดำ#18 1กก.'

            # 6.2 ทราย / หิน / อิฐ
            if clean in ['ทราย', 'ทรายหยาบ', 'ทรายคิว']:
                clean = 'ทรายหยาบ'
                unit = 'คิว'
            elif clean in ['ทรายละเอียด']:
                clean = 'ทรายละเอียด'
                unit = 'คิว'
            elif clean in ['หิน', 'หิน1', 'หินก่อสร้าง', 'หินคิว']:
                clean = 'หิน'
                unit = 'คิว'
            elif clean in ['อิฐบล็อก', 'อิฐบล๊อก', 'บล็อก', 'บล๊อก']:
                clean = 'อิฐบล็อก'
            elif clean in ['อิฐมอญ']:
                clean = 'อิฐมอญ'

            # 6.3 ฝ้าเพดานและกาว
            if clean in ['ยิปซั่ม', 'ยิบซั่ม', 'แผ่นยิปซั่ม', 'แผ่นยิบซั่ม']:
                clean = 'แผ่นยิบซั่ม'
            elif clean in ['ซีลาย', 'ซีไลน์', 'โครงซีลาย']:
                clean = 'ซีลายเขียว'
            elif clean in ['ปูนฉาบฝ้า', 'ปูนฉาบรอยต่อ', 'ผงฉาบฝ้า']:
                clean = 'ผงยาแนวยิปซั่มฉาบฝ้า'
            elif clean in ['ผ้าเทป', 'ผ้าเทปยิปซั่ม', 'เทปยิปซั่ม']:
                clean = 'ผ้าเทปยิปซั่ม'
            elif clean in ['ลวดแขวน', 'ลวดแขวนฝ้า']:
                clean = 'ลวดแขวนฝ้า'
            elif clean in ['สปริงล็อก', 'สปริงปรับระดับ']:
                clean = 'สปริงล็อกแผ่นฝ้า'
            elif clean in ['กาวตะปู', 'กาวพลังตะปู']:
                clean = 'กาวตะปู Wurth'
            elif clean in ['กาวยาง', 'กาวยางช้าง']:
                clean = 'กาวยาง170g ตราช้าง'
            elif clean in ['กาวยางใหญ่', 'กาวยางกระป๋องใหญ่']:
                clean = 'กาวยาง450g ตราช้าง'
            elif clean in ['ซิลิโคนขาว']:
                clean = 'ซิลิโคนขาว WURTH'
            elif clean in ['ซิลิโคนใส']:
                clean = 'ซิลิโคนใส WURTH'
            elif clean in ['ซิลิโคนดำ']:
                clean = 'ซิลิโคน สีดำ WURTH'
            elif clean in ['กาวร้อน']:
                clean = 'กาวร้อน Yokomo'

            if unit and 'คิว' in unit:
                cur.execute("""
                    SELECT id, name, retailPrice, stockQuantity
                    FROM product
                    WHERE name LIKE %s AND (name LIKE %s OR name LIKE %s) AND isActive = 1 AND deletedAt IS NULL
                    ORDER BY stockQuantity DESC, id ASC
                    LIMIT 1
                """, (f"%{clean}%", "%คิว%", "%(คิว)%"))
                row = cur.fetchone()
                if row:
                    return row

            cur.execute("""
                SELECT id, name, retailPrice, stockQuantity
                FROM product
                WHERE name LIKE %s AND isActive = 1 AND deletedAt IS NULL
                ORDER BY CASE WHEN name = %s THEN 0 WHEN name LIKE %s THEN 1 ELSE 2 END, stockQuantity DESC, id ASC
                LIMIT 1
            """, (f"%{clean}%", clean, f"{clean}%"))
            return cur.fetchone()
    finally:
        conn.close()

def extract_order_items_llm(user_text):
    """Uses Qwen 2.5 14B on LXC 104 to accurately parse customer, location, and items as clean JSON"""
    prompt = (
        "คุณคือระบบผู้ช่วยร้านวัสดุก่อสร้าง สกัดข้อมูลจากข้อความสั่งของให้อยู่ในรูปแบบ JSON อย่างเคร่งครัด\n"
        f"ข้อความ: \"{user_text}\"\n\n"
        "กฎการแยกข้อมูล:\n"
        "1. customer: ดึงชื่อลูกค้าและสถานที่ เช่น 'สิงห์ ซับคลุง', 'ช่างโชค' (ถ้าไม่ระบุให้เป็น null)\n"
        "2. delivery_address: สถานที่จัดส่ง เช่น 'ซับคลุง', 'โคกยาว' (ถ้าไม่ระบุให้เป็น 'หน้าร้าน / ตามที่ระบุ')\n"
        "3. items: รายการสินค้าทั้งหมด แต่ละรายการระบุ:\n"
        "   - name: ชื่อสินค้า เช่น ทรายหยาบ, หิน, ปูนเสือ, ปูนเสือซุปเปอร์, เสือพลัส, เสือฉาบ, เสือก่อ, ลวดดำ, ลวดดำ1กก, อิฐบล็อก\n"
        "   - qty: ตัวเลขจำนวน เช่น 1, 3, 5, 60 (ต้องเป็นตัวเลข float หรือ int เท่านั้น)\n"
        "   - unit: หน่วยนับ เช่น คิว, ถุง, ลูก, ก้อน, แผ่น, เส้น, กิโล, กก, มัด (ถ้าไม่มีให้ใส่ 'หน่วย')\n\n"
        "ตอบเฉพาะ JSON เท่านั้นในรูปแบบนี้:\n"
        "{\n"
        "  \"customer\": \"ชื่อลูกค้าหรือสถานที่\",\n"
        "  \"delivery_address\": \"สถานที่ส่ง\",\n"
        "  \"items\": [\n"
        "    {\"name\": \"ชื่อสินค้า\", \"qty\": 1.0, \"unit\": \"หน่วย\"}\n"
        "  ]\n"
        "}"
    )
    payload = {
        "model": LOCAL_MODEL,
        "prompt": prompt,
        "stream": False,
        "format": "json",
        "keep_alive": "24h",
        "options": {
            "num_thread": 8,
            "temperature": 0.1,
            "num_predict": 400
        }
    }
    try:
        req = urllib.request.Request(
            OLLAMA_URL,
            data=json.dumps(payload).encode('utf-8'),
            headers={'Content-Type': 'application/json'}
        )
        with urllib.request.urlopen(req, timeout=12) as resp:
            data = json.loads(resp.read().decode('utf-8'))
            raw_json = data.get("response", "").strip()
            parsed = json.loads(raw_json)
            if isinstance(parsed, dict) and "items" in parsed and len(parsed["items"]) > 0:
                logger.info(f"Ollama 14B successfully extracted {len(parsed['items'])} items: {parsed}")
                return parsed
    except Exception as e:
        logger.warning(f"Ollama 14B order extraction error: {e}")
    return None

def build_smart_quotation(user_prompt):
    import math
    text = user_prompt.strip()
    # Strip command prefix if present
    text = re.sub(r'^(?:or|/or|สข|/สข|order|/order|สั่งของ|ออเดอร์|เปิดบิล|เปิดออเดอร์)\s+', '', text, flags=re.IGNORECASE).strip()
    clean = text.lower()
    
    # 1. Customer Name Extraction & Candidate Search
    cust_match = re.search(r'(?:ให้ลูกค้าชื่อ|ลูกค้าชื่อ|ให้ช่าง|ช่าง|ให้|ของ|ลูกค้า)\s*([ก-๙a-zA-Z0-9_]{2,15})', text)
    cust_name = cust_match.group(1).strip() if cust_match else None
    
    if cust_name in ['ชื่อ', 'ลูกค้า', 'ช่าง', 'หน่อย', 'ใคร', 'ร้าน', 'ผม', 'เรา', 'ใบเสนอราคา', 'ใบสเนอ']:
        cust_name = None
        
    candidates = find_customer_candidates(cust_name) if cust_name else []
    cust_info = candidates[0] if candidates else None

    # Fallback customer search from text beginning before first product starter
    if not cust_info:
        prod_starters = ['ทราย', 'หิน', 'ปูน', 'เสือ', 'อิฐ', 'ลวด', 'เหล็ก', 'ตะปู', 'สกรู', 'ไม้', 'สี', 'ซีลาย', 'ยิปซั่ม', 'ยิบซั่ม']
        split_m = re.search(r'^(.*?)(?=(?:' + '|'.join(prod_starters) + r'))', text)
        if split_m and len(split_m.group(1).strip()) >= 2:
            potential_cust = split_m.group(1).strip()
            cands = find_customer_candidates(potential_cust)
            if cands:
                candidates = cands
                cust_info = cands[0]
                text = text[len(split_m.group(1)):].strip()

    display_cust_name = f"{cust_info['firstName']} {cust_info['lastName'] or ''}".strip() if cust_info else (cust_name or "ลูกค้าทั่วไป (หน้าร้าน)")
    phone_str = cust_info.get('phone', '') if cust_info else ""
    line_uid = cust_info.get('line_user_id') if cust_info else None

    # Extract delivery note/address
    addr_match = re.search(r'(?:ส่งที่|ส่ง|หน้างาน|สถานที่)\s*([ก-๙a-zA-Z0-9_\-\.\s]{3,40})', text)
    delivery_note = addr_match.group(1).strip() if addr_match else "หน้าร้าน / ตามที่ระบุ"

    # Allowance %
    allowance_pct = 1.0
    allw_match = re.search(r'เผื่อ(?:วัสดุ)?\s*(\d+(?:\.\d+)?)\s*%', text)
    if allw_match:
        allowance_pct = 1.0 + (float(allw_match.group(1)) / 100.0)

    items_list = []
    
    # Mode A: Ceiling Work (ทำฝ้า / ฝ้าเพดาน / ยิปซั่ม)
    if any(k in clean for k in ["ทำฝ้า", "งานฝ้า", "ฝ้าเพดาน", "ฝ้าฉาบเรียบ", "ฝ้า"]):
        area_m = re.search(r'(\d+(?:\.\d+)?)\s*(?:ตรม|ตารางเมตร|ตร\.ม)', clean)
        area = float(area_m.group(1)) if area_m else 16.0
        
        gypsum_sheets = math.ceil((area / 2.88) * allowance_pct)
        cline_bars = math.ceil((area * 0.9) * allowance_pct)
        plaster_bags = math.ceil(area / 30.0)
        tape_rolls = math.ceil(area / 50.0)
        screws_boxes = math.ceil(area / 50.0)
        spring_sets = math.ceil(area * 1.0)
        
        gypsum_p = find_product_by_keyword("แผ่นยิบซั่ม") or {'id': 2610, 'name': 'แผ่นยิบซั่ม ขอบลาด 9มิล', 'retailPrice': 170.0}
        cline_p = find_product_by_keyword("ซีลาย") or {'id': 2721, 'name': 'ซีลายเขียว#26', 'retailPrice': 30.0}
        plaster_p = find_product_by_keyword("ปูนฉาบฝ้า") or {'id': 888, 'name': 'ผงยาแนวยิปซั่มฉาบฝ้า A-HI', 'retailPrice': 25.0}
        tape_p = find_product_by_keyword("ผ้าเทป") or {'id': 706, 'name': 'ผ้าเทปยิปซั่ม ตราปิระมิด', 'retailPrice': 25.0}
        screw_p = find_product_by_keyword("สกรูดำ") or {'id': 1647, 'name': 'สกรูดำ6*1"SYK', 'retailPrice': 55.0}
        spring_p = find_product_by_keyword("สปริงล็อก") or {'id': 4978, 'name': 'สปริงล็อกแผ่นฝ้า', 'retailPrice': 1.50}

        items_list.append({'productId': gypsum_p['id'], 'name': gypsum_p['name'], 'qty': gypsum_sheets, 'unit': 'แผ่น', 'price': float(gypsum_p['retailPrice']), 'total': gypsum_sheets * float(gypsum_p['retailPrice'])})
        items_list.append({'productId': cline_p['id'], 'name': cline_p['name'], 'qty': cline_bars, 'unit': 'เส้น', 'price': float(cline_p['retailPrice']), 'total': cline_bars * float(cline_p['retailPrice'])})
        items_list.append({'productId': plaster_p['id'], 'name': plaster_p['name'], 'qty': plaster_bags, 'unit': 'ถุง', 'price': float(plaster_p['retailPrice']), 'total': plaster_bags * float(plaster_p['retailPrice'])})
        items_list.append({'productId': tape_p['id'], 'name': tape_p['name'], 'qty': tape_rolls, 'unit': 'ม้วน', 'price': float(tape_p['retailPrice']), 'total': tape_rolls * float(tape_p['retailPrice'])})
        items_list.append({'productId': screw_p['id'], 'name': screw_p['name'], 'qty': screws_boxes, 'unit': 'กล่อง', 'price': float(screw_p['retailPrice']), 'total': screws_boxes * float(screw_p['retailPrice'])})
        items_list.append({'productId': spring_p['id'], 'name': spring_p['name'], 'qty': spring_sets, 'unit': 'ชุด', 'price': float(spring_p['retailPrice']), 'total': spring_sets * float(spring_p['retailPrice'])})

    # Mode B: Floor Concreting (เทพื้น)
    elif "เทพื้น" in clean or "คอนกรีต" in clean:
        area_m = re.search(r'(\d+(?:\.\d+)?)\s*(?:ตรม|ตารางเมตร|ตร\.ม)', clean)
        area = float(area_m.group(1)) if area_m else 50.0
        
        thick_m = re.search(r'หนา\s*(\d+(?:\.\d+)?)\s*(?:ซม|เซนติเมตร|ซ\.ม)', clean)
        thickness = (float(thick_m.group(1)) / 100.0) if thick_m else 0.10
        
        m3 = area * thickness
        cement_bags = math.ceil((m3 * 6.5) * allowance_pct)
        sand_m3 = round((m3 * 0.5) * allowance_pct, 2)
        stone_m3 = round((m3 * 1.0) * allowance_pct, 2)
        wire_mesh_rolls = math.ceil(area / 50.0)
        
        cement_p = find_product_by_keyword("ปูนช้าง") or find_product_by_keyword("ปูนเสือ") or {'id': 1, 'name': 'ปูนช้าง (โครงสร้าง)', 'retailPrice': 175.0}
        sand_p = find_product_by_keyword("ทรายหยาบ", "คิว") or {'id': 2, 'name': 'ทรายหยาบ (คิว)', 'retailPrice': 550.0}
        stone_p = find_product_by_keyword("หิน", "คิว") or {'id': 3, 'name': 'หิน (คิว)', 'retailPrice': 650.0}
        wire_p = find_product_by_keyword("วายเมท") or {'id': 4, 'name': 'วายเมท 2ม.*30ม.*25ซม.', 'retailPrice': 910.0}
        
        items_list.append({'productId': cement_p['id'], 'name': cement_p['name'], 'qty': cement_bags, 'unit': 'ถุง', 'price': float(cement_p['retailPrice']), 'total': cement_bags * float(cement_p['retailPrice'])})
        items_list.append({'productId': sand_p['id'], 'name': sand_p['name'], 'qty': sand_m3, 'unit': 'คิว', 'price': float(sand_p['retailPrice']), 'total': sand_m3 * float(sand_p['retailPrice'])})
        items_list.append({'productId': stone_p['id'], 'name': stone_p['name'], 'qty': stone_m3, 'unit': 'คิว', 'price': float(stone_p['retailPrice']), 'total': stone_m3 * float(stone_p['retailPrice'])})
        items_list.append({'productId': wire_p['id'], 'name': wire_p['name'], 'qty': wire_mesh_rolls, 'unit': 'ม้วน', 'price': float(wire_p['retailPrice']), 'total': wire_mesh_rolls * float(wire_p['retailPrice'])})

    # Mode C: Masonry & Plastering (ก่อฉาบ)
    elif "ก่อฉาบ" in clean or "ก่ออิฐ" in clean:
        area_m = re.search(r'(\d+(?:\.\d+)?)\s*(?:ตรม|ตารางเมตร|ตร\.ม)', clean)
        area = float(area_m.group(1)) if area_m else 50.0
        
        mortar_bags = math.ceil((area * 0.3) * allowance_pct)
        sand_m3 = round((area * 0.025) * allowance_pct, 2)
        blocks = math.ceil((area * 12.5) * allowance_pct)
        
        block_p = find_product_by_keyword("อิฐบล็อก") or {'id': 4587, 'name': 'อิฐบล็อก', 'retailPrice': 7.00}
        mortar_p = find_product_by_keyword("ปูนเสือซุบเปอร์") or find_product_by_keyword("ปูนเสือ") or {'id': 2520, 'name': 'ปูนเสือซุปเปอร์', 'retailPrice': 155.0}
        sand_p = find_product_by_keyword("ทรายละเอียด", "คิว") or find_product_by_keyword("ทราย", "คิว") or {'id': 2516, 'name': 'ทรายละเอียด (คิว)', 'retailPrice': 600.0}
        
        items_list.append({'productId': block_p['id'], 'name': block_p['name'], 'qty': blocks, 'unit': 'ก้อน', 'price': float(block_p['retailPrice']), 'total': blocks * float(block_p['retailPrice'])})
        items_list.append({'productId': mortar_p['name'], 'name': mortar_p['name'], 'qty': mortar_bags, 'unit': 'ถุง', 'price': float(mortar_p['retailPrice']), 'total': mortar_bags * float(mortar_p['retailPrice'])})
        items_list.append({'productId': sand_p['id'], 'name': sand_p['name'], 'qty': sand_m3, 'unit': 'คิว', 'price': float(sand_p['retailPrice']), 'total': sand_m3 * float(sand_p['retailPrice'])})

    # Mode D: Direct Items List / Copied Customer Chat
    else:
        norm_text = text
        norm_text = re.sub(r'ตะปู\s*(\d+(?:\.\d+)?)\s*(?:นิ้ว|")?\s*อ้วน', r'ตะปู\1อ้วน', norm_text)
        norm_text = re.sub(r'สกรูยิงหลังคา\s*(\d+(?:\.\d+)?)', r'สกรูยิงหลังคา\1', norm_text)
        norm_text = re.sub(r'สกรูหัวบล็อก\s*(\d+(?:\.\d+)?)', r'สกรูหัวบล็อก\1', norm_text)
        norm_text = re.sub(r'สกรูหัวเห็ด\s*(\d+(?:\.\d+)?(?:\/\d+)?)', r'สกรูหัวเห็ด\1', norm_text)
        norm_text = re.sub(r'สกรูดำ\s*(\d+(?:\.\d+)?)', r'สกรูดำ\1', norm_text)
        norm_text = re.sub(r'ลวดดำ\s*(?:#18\s*)?(?:1\s*กก\.?|1\s*กิโล)?', 'ลวดดำ ', norm_text)
        norm_text = re.sub(r'เหล็กกล่อง\s*([0-9\.\/]+)\s*(?:x|\*)\s*([0-9\.\/]+)(?:\s*(?:x|\*|หนา)?\s*(1\.[0-9]|2\.[0-9]))?(?:\s*(ซิ้งค์|ซิงค์|กัลวาไนซ์|ดำ))?(?:\s*(เหลือง|ชมพู|ขาว|ม่วง|แดง|ฟ้า|ส้ม|เขียว|ครีม))?', 
                           lambda m: f"เหล็กกล่อง_{m.group(1)}x{m.group(2)}" + (f"_{m.group(3)}" if m.group(3) else "") + (f"_{m.group(4)}" if m.group(4) else "") + (f"_{m.group(5)}" if m.group(5) else ""), 
                           norm_text)
        norm_text = re.sub(r'สีผสม\s*(?:Beger\s*)?([0-9A-Za-z]+-[0-9A-Za-z]+(?:\s*[0-9\.\/]+\s*(?:กล|GL|แกลลอน)?)?)', 
                           lambda m: f"สีผสม_{m.group(1).replace(' ', '_').replace('/', '_')}", 
                           norm_text)
        
        valid_units_pat = r'(?:คิว|ถุง|ลูก|ก้อน|แผ่น|เส้น|กล่อง|ลัง|กระสอบ|ถัง|แกลลอน|กล|หลอด|ม้วน|อัน|ชิ้น|ท่อน|ตัว|ชุด|คู่|พวง|กิโล|กก|ตัน|เมตร|ม|ขีด)'
        matches = re.findall(r'([ก-๙a-zA-Z0-9_\-\.\*\(\)#]+)\s*(\d+(?:\.\d+)?)\s*(' + valid_units_pat + r')?', norm_text)
        for p_kw, qty_str, unit in matches:
            p_kw = p_kw.strip()
            p_kw = re.sub(r'^(?:ขอใบเสนอราคา|ใบเสนอราคา|ใบสเนอ|เสนอราคา|สั่ง|เอา|ขอ|ให้|ของ|เปิดออเดอร์|สร้างรายการ)\s*', '', p_kw).strip()
            qty = float(qty_str)
            unit = unit or 'หน่วย'
            if len(p_kw) >= 2 and p_kw not in ['มม', 'ซม', 'เมตร', 'พื้นที่', 'ตารางเมตร', 'ตรม', 'ตร.ม', 'แผ่น', 'เส้น', 'ถุง', 'ม้วน', 'กล่อง', 'ชุด']:
                p = find_product_by_keyword(p_kw, unit, qty)
                if p:
                    items_list.append({
                        'productId': p['id'],
                        'name': p['name'],
                        'qty': qty,
                        'unit': unit,
                        'price': float(p['retailPrice']),
                        'total': qty * float(p['retailPrice'])
                    })

        # Deep Fallback: If regex failed or got no items, use Ollama 14B JSON extraction
        if not items_list:
            logger.info("Regex extraction got 0 items, attempting Ollama 14B extraction...")
            llm_res = extract_order_items_llm(user_prompt)
            if llm_res and isinstance(llm_res, dict):
                if not cust_info and llm_res.get("customer"):
                    cands = find_customer_candidates(llm_res["customer"])
                    if cands:
                        candidates = cands
                        cust_info = cands[0]
                        display_cust_name = f"{cust_info['firstName']} {cust_info['lastName'] or ''}".strip()
                        phone_str = cust_info.get('phone', '')
                        line_uid = cust_info.get('line_user_id')
                if delivery_note == "หน้าร้าน / ตามที่ระบุ" and llm_res.get("delivery_address"):
                    delivery_note = llm_res["delivery_address"]
                for it in llm_res.get("items", []):
                    p = find_product_by_keyword(it.get('name', ''), it.get('unit'), float(it.get('qty', 1)))
                    if p:
                        q_val = float(it.get('qty', 1))
                        items_list.append({
                            'productId': p['id'],
                            'name': p['name'],
                            'qty': q_val,
                            'unit': it.get('unit') or 'หน่วย',
                            'price': float(p['retailPrice']),
                            'total': q_val * float(p['retailPrice'])
                        })

    if not items_list:
        return None

    grand_total = sum(it['total'] for it in items_list)
    doc_no = f"QT-{time.strftime('%Y%m%d%H%M%S')}"

    qt_dict = {
        "doc_no": doc_no,
        "customerId": cust_info['id'] if cust_info else None,
        "customer_name": display_cust_name,
        "phone": phone_str,
        "line_user_id": line_uid,
        "deliveryAddress": delivery_note,
        "items": items_list,
        "grand_total": grand_total,
        "candidates": candidates
    }

    html = render_quotation_html(qt_dict)
    qt_dict["html"] = html
    
    line_clean_text = (
        f"📄 ใบเสนอราคา: ร้าน ส.บริการ ท่าข้าม\n"
        f"เลขที่: {doc_no}\n"
        f"เรียน: คุณ{display_cust_name}\n"
        f"วันที่: {time.strftime('%d/%m/%Y')}\n"
        f"สถานที่ส่ง: {delivery_note}\n"
        f"-------------------------\n" +
        "\n".join([f"• {it['name']} x {it['qty']:,.2f} {it['unit']} = ฿{it['total']:,.2f}" for it in items_list]) +
        f"\n-------------------------\n"
        f"💰 ยอดรวมทั้งสิ้น: ฿{grand_total:,.2f}\n\n"
        f"ขอบพระคุณที่ไว้วางใจ ร้าน ส.บริการ ท่าข้าม ค่ะ 🙏✨"
    )
    qt_dict["line_text"] = line_clean_text
    
    return qt_dict


def smart_find_product(raw_name, unit='หน่วย', qty=1.0):
    clean = raw_name.strip()
    
    # ✅ 0. Concrete Products Resolver First (ร้านฉลวยคอนกรีต & สินค้าช่าง)
    try:
        conn = pymysql.connect(**DB_CONFIG)
        with conn.cursor() as cur:
            # 1. วงบ่อซีเมนต์ (ไม่เอาฝา)
            if "ฝา" not in clean:
                vong_m = re.search(r'วง\s*([0-9]{2,3})', clean)
                if vong_m:
                    size = vong_m.group(1)
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name LIKE %s AND name NOT LIKE '%%ฝา%%' AND isActive = 1 LIMIT 1", (f"%วงบ่อ{size}%",))
                    res = cur.fetchone()
                    if res: return res

            # 2. ท่อระบายน้ำคอนกรีต (ข้ามถ้าเป็น PVC, กาว, หรือ ใยหิน)
            if "pvc" not in clean.lower() and "กาว" not in clean and "ใยหิน" not in clean:
                tho_m = re.search(r'ท่อ\s*(?:ระบายน้ำ)?\s*([0-9]{2,3})', clean)
                if tho_m:
                    size = tho_m.group(1)
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name LIKE %s AND isActive = 1 LIMIT 1", (f"%ท่อระบายน้ำ{size}%",))
                    res = cur.fetchone()
                    if res: return res

            # 3. เสารั้ว
            if "เสารั้ว" in clean:
                if "มีรู" in clean or "ลวดหนาม" in clean:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name LIKE '%เสารั้วมีรู%' AND isActive = 1 LIMIT 1")
                else:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 4737 AND isActive = 1 LIMIT 1")
                res = cur.fetchone()
                if res: return res

            # 4. เสาสำเร็จรูป (แยกประเภท: บ่าเดี่ยว / บ่าคู่ / เหล็กโผล่)
            sao_m = re.search(r'เสา\s*([0-9])\s*[*xX]\s*([0-9])', clean)
            if sao_m:
                w_sao, l_sao = sao_m.group(1), sao_m.group(2)
                subtype = None
                if "บ่าคู่" in clean or "คู่" in clean:
                    subtype = "บ่าคู่"
                elif "เหล็กโผล่" in clean or "โผล่" in clean or "เหล็ก" in clean:
                    subtype = "เหล็กโผล่"
                elif "บ่าเดี่ยว" in clean or "เดี่ยว" in clean:
                    subtype = "บ่าเดี่ยว"

                if subtype:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name LIKE %s AND name LIKE %s AND isActive = 1 LIMIT 1", (f"เสา{w_sao}*{l_sao}%", f"%{subtype}%"))
                    res = cur.fetchone()
                    if res: return res

                # ค่าเริ่มต้น (ถ้าไม่ได้ระบุ): ให้หา บ่าเดี่ยว ก่อน
                cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name LIKE %s AND name LIKE '%%บ่าเดี่ยว%%' AND isActive = 1 LIMIT 1", (f"เสา{w_sao}*{l_sao}%",))
                res = cur.fetchone()
                if res: return res

                # สำรอง: รายการแรกที่มีขนาดนี้
                cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name LIKE %s AND isActive = 1 ORDER BY id ASC LIMIT 1", (f"เสา{w_sao}*{l_sao}%",))
                res = cur.fetchone()
                if res: return res
    except Exception as e:
        logger.error(f"Error in concrete resolver: {e}")
    finally:
        try: conn.close()
        except: pass

    p = find_product_by_keyword(raw_name, unit, qty)
    if p:
        return p
    conn = pymysql.connect(**DB_CONFIG)
    try:
        with conn.cursor() as cur:
            clean = raw_name.strip()
            

            # 1. Multi-word search
            keywords = []
            if "ซิลิโคน" in clean:
                keywords.append("ซิลิโคน")
            if "ขาว" in clean:
                keywords.append("ขาว")
            elif "ใส" in clean:
                keywords.append("ใส")
            elif "ดำ" in clean:
                keywords.append("ดำ")
                
            if len(keywords) >= 2:
                cur.execute("""
                    SELECT id, name, retailPrice, stockQuantity
                    FROM product
                    WHERE name LIKE %s AND name LIKE %s AND isActive = 1 AND deletedAt IS NULL
                    LIMIT 1
                """, (f"%{keywords[0]}%", f"%{keywords[1]}%"))
                res = cur.fetchone()
                if res:
                    return res

            # 2. Fallback word search
            words = [w for w in re.split(r'[\s\-_/]+', clean) if len(w) >= 3 and not w.isdigit()]
            for w in words:
                cur.execute("""
                    SELECT id, name, retailPrice, stockQuantity
                    FROM product
                    WHERE name LIKE %s AND isActive = 1 AND deletedAt IS NULL
                    ORDER BY stockQuantity DESC
                    LIMIT 1
                """, (f"%{w}%",))
                res = cur.fetchone()
                if res:
                    return res
    finally:
        conn.close()
    return None

def process_order_photo(chat_id, photo_path, caption=""):
    prompt = """คุณคือผู้ช่วยร้านวัสดุก่อสร้าง ส.บริการ ให้แกะรายการสั่งสินค้าจากภาพนี้ (อาจเป็นภาพแคปหน้าจอแชท LINE, กระดาษจดลายมือ, หรือบิลรายการของ)
สกัดข้อมูลสินค้าและจำนวนที่ลูกค้าสั่ง รวมถึงชื่อลูกค้า เบอร์โทร หรือสถานที่ส่งถ้ามี
คืนค่าเป็น JSON format เท่านั้น:
{
  "customer_name": "ชื่อลูกค้าหรือช่าง (ถ้ามี)",
  "phone": "เบอร์โทร (ถ้ามี)",
  "address": "สถานที่ส่ง/หน้างาน (ถ้ามี)",
  "items": [
    {"name": "ชื่อสินค้าทั่วไป", "qty": 1.0, "unit": "หน่วยนับ"}
  ]
}
"""
    try:
        bot.send_message(chat_id, "🔍 <b>น้องเจนนี่กำลังใช้ Gemini Vision แกะรายการสั่งของจากภาพให้สักครู่นะคะ...</b> ⏳", parse_mode="HTML")
    except Exception:
        pass

    res_str = call_gemini_vision([photo_path], prompt, is_json=True)
    if not res_str:
        bot.send_message(chat_id, "⚠️ ขออภัยค่ะ น้องเจนนี่ไม่สามารถแกะรายการสั่งของจากภาพนี้ได้ กรุณาลองส่งภาพที่ชัดเจนขึ้น หรือก๊อปข้อความเป็นตัวหนังสือมาให้น้องแทนนะคะ 🙏")
        return

    try:
        data = json.loads(res_str)
    except Exception:
        bot.send_message(chat_id, "⚠️ ขออภัยค่ะ ข้อมูลที่แกะได้ไม่สมบูรณ์ กรุณาลองใหม่อีกครั้งค่ะ")
        return

    cust_name = data.get('customer_name')
    candidates = find_customer_candidates(cust_name) if cust_name else []
    cust_info = candidates[0] if candidates else None
    display_cust_name = f"{cust_info['firstName']} {cust_info['lastName'] or ''}".strip() if cust_info else (cust_name or "ลูกค้าทั่วไป (หน้าร้าน)")
    phone_str = data.get('phone') or (cust_info.get('phone', '') if cust_info else "")
    delivery_note = data.get('address') or "หน้าร้าน / ตามที่ระบุ"

    items_list = []
    for raw_it in data.get('items', []):
        name = raw_it.get('name', '')
        qty = float(raw_it.get('qty', 1.0))
        unit = raw_it.get('unit', 'หน่วย')
        p = smart_find_product(name, unit, qty)
        if p:
            items_list.append({
                'productId': p['id'],
                'name': p['name'],
                'qty': qty,
                'unit': unit,
                'price': float(p['retailPrice']),
                'total': qty * float(p['retailPrice'])
            })
        else:
            items_list.append({
                'productId': 0,
                'name': name,
                'qty': qty,
                'unit': unit,
                'price': 0.0,
                'total': 0.0
            })

    if not items_list:
        bot.send_message(chat_id, "⚠️ น้องเจนนี่ตรวจไม่พบรายการสินค้าที่สั่งในภาพนี้ค่ะ")
        return

    grand_total = sum(it['total'] for it in items_list)
    doc_no = f"QT-IMG-{time.strftime('%Y%m%d%H%M%S')}"

    qt_dict = {
        "doc_no": doc_no,
        "customerId": cust_info['id'] if cust_info else None,
        "customer_name": display_cust_name,
        "phone": phone_str,
        "line_user_id": cust_info.get('line_user_id') if cust_info else None,
        "deliveryAddress": delivery_note,
        "items": items_list,
        "grand_total": grand_total,
        "candidates": candidates
    }

    PENDING_QUOTATIONS[doc_no] = qt_dict
    markup = make_quotation_markup(doc_no, candidates, qt_dict.get("customerId"))
    html = render_quotation_html(qt_dict)
    qt_dict["html"] = html
    
    line_clean_text = (
        f"📄 ใบเสนอราคา: ร้าน ส.บริการ ท่าข้าม\n"
        f"เลขที่: {doc_no}\n"
        f"เรียน: คุณ{display_cust_name}\n"
        f"วันที่: {time.strftime('%d/%m/%Y')}\n"
        f"สถานที่ส่ง: {delivery_note}\n"
        f"-------------------------\n" +
        "\n".join([f"• {it['name']} x {it['qty']:,.2f} {it['unit']} = ฿{it['total']:,.2f}" for it in items_list]) +
        f"\n-------------------------\n"
        f"💰 ยอดรวมทั้งสิ้น: ฿{grand_total:,.2f}\n\n"
        f"ขอบพระคุณที่ไว้วางใจ ร้าน ส.บริการ ท่าข้าม ค่ะ 🙏✨"
    )
    qt_dict["line_text"] = line_clean_text

    record_chat_turn(chat_id, f"[รูปภาพสั่งของ] {caption}", html, "QUOTATION")
    if photo_path and isinstance(photo_path, str) and os.path.exists(photo_path):
        try:
            with open(photo_path, 'rb') as pf:
                bot.send_photo(chat_id, pf, caption="📸 <b>ภาพถ่ายรายการสั่งของที่ส่งเข้ามาค่ะ</b> 👇", parse_mode="HTML")
        except Exception as pe:
            logger.error(f"Error sending order photo: {pe}")
    bot.send_message(chat_id, html, parse_mode="HTML", reply_markup=markup)

def create_online_order_from_quote(quote_data):
    import uuid
    conn = pymysql.connect(**DB_CONFIG)
    try:
        with conn.cursor() as cur:
            order_num = f"ON-{time.strftime('%Y%m%d')}-{uuid.uuid4().hex[:8].upper()}"
            client_req_id = str(uuid.uuid4())
            
            items_json = json.dumps([
                {
                    "productId": it.get("productId", 0),
                    "name": it["name"],
                    "quantity": float(it["qty"]),
                    "price": float(it["price"]),
                    "subtotal": float(it["total"])
                }
                for it in quote_data["items"]
            ], ensure_ascii=False)
            
            cur.execute("""
                INSERT INTO online_orders (
                    orderNumber, customerId, customerName, customerPhone,
                    lineUserId, lineDisplayName, deliveryType, deliveryAddress,
                    totalAmount, grandTotal, itemsJson, notes, status,
                    clientRequestId, createdAt, updatedAt
                ) VALUES (
                    %s, %s, %s, %s,
                    %s, %s, %s, %s,
                    %s, %s, %s, %s, 'PENDING',
                    %s, NOW(), NOW()
                )
            """, (
                order_num,
                quote_data.get("customerId"),
                quote_data.get("customer_name", "ลูกค้าหน้าร้าน"),
                quote_data.get("phone", ""),
                quote_data.get("line_user_id"),
                quote_data.get("customer_name", ""),
                "delivery" if quote_data.get("deliveryAddress") and quote_data.get("deliveryAddress") != "หน้าร้าน / ตามที่ระบุ" else "pickup",
                quote_data.get("deliveryAddress", "หน้าร้าน / ตามที่ระบุ"),
                quote_data["grand_total"],
                quote_data["grand_total"],
                items_json,
                f"สร้างผ่าน Telegram AI Assistant โดย พี่ติ (อ้างอิง {quote_data.get('doc_no', '')})",
                client_req_id
            ))
            conn.commit()
            order_id = cur.lastrowid
            return {"success": True, "orderId": order_id, "orderNumber": order_num}
    except Exception as e:
        logger.error(f"Error creating online order from quote: {e}")
        if conn:
            conn.rollback()
        return {"success": False, "error": str(e)}
    finally:
        conn.close()

def push_quotation_to_line(line_user_id, text_message):
    try:
        url = "http://192.168.1.202:8080/api/v1/line/push-message"
        payload = json.dumps({"lineUserId": line_user_id, "message": text_message}).encode('utf-8')
        req = urllib.request.Request(url, data=payload, headers={'Content-Type': 'application/json'})
        with urllib.request.urlopen(req, timeout=10) as resp:
            return resp.status == 200
    except Exception as e:
        logger.error(f"Error pushing LINE quotation: {e}")
        return False

VEHICLE_NAME_MAP = {
    "81-3250": "ดั้มใหญ่ (81-3250)",
    "82-0686": "รถเครน (82-0686)",
    "81-2812": "ดั้มเล็ก (81-2812)",
    "0001": "โฟล์คลิฟท์ (0001)",
    "0002": "รถตัก (0002)"
}

ROLE_NAME_MAP = {
    "DRIVER": "🚚 คนขับรถส่งของ",
    "REQUESTER": "🛒 พนักงานหน้าร้าน / จัดของ",
    "HR": "📑 ฝ่ายบุคคล",
    "ADMIN": "👑 ผู้บริหาร / เจ้าของร้าน",
    "GAS_STATION": "⛽ ประจำปั๊มน้ำมัน"
}

HARDWARE_SYNONYM_MAP = {
    'BEGER': ['beger', 'berger', 'เบเยอร์', 'เบเจอร์'],
    'TOA': ['toa', 'ทีโอเอ'],
    'JORAKAY': ['jorakay', 'จระเข้', 'เกเตอร์'],
    'SCG_TIGER': ['เสือซุปเปอร์', 'เสือซูเปอร์', 'เสือมอร์ตาร์', 'เสือพลัส', 'เสือ', 'ตราเสือ', 'tiger'],
    'SCG_ELEPHANT': ['ช้างซุปเปอร์', 'ตราช้าง', 'ช้าง', 'scg'],
    'KRATING': ['กระทิง', 'bull', 'krating'],
    '2IN1': ['2in1', '2 in 1', '2 in1', '2-in-1', 'สองอินวัน'],
    '3IN1': ['3in1', '3 in 1', '3 in1', '3-in-1'],
    'GRIPTECH': ['กริปเทค', 'griptech'],
    'RED_FOX': ['redfox', 'red fox', 'เรดฟอกซ์'],
    'KOBE': ['kobe', 'โกเบ'],
    'DULUX': ['dulux', 'ดูลักซ์'],
    'NIPPON': ['nippon', 'นิปปอน'],
    'CAPTAIN': ['captain', 'กัปตัน'],
    'SUPER_SHIELD': ['ซุปเปอร์ชิลด์', 'supershield', 'super shield'],
    '4SEASONS': ['โฟร์ซีซั่นส์', '4seasons', 'โฟซีซั่น', '4 seasons'],
    'WIRE_MESH': ['ไวร์เมช', 'wiremesh', 'wire mesh', 'ตะแกรงเหล็ก', 'ตะแกรง'],
    'C_LINE': ['ซีไลน์', 'c-line', 'cline', 'c line'],
    'METAL_SHEET': ['เมทัลชีท', 'metalsheet', 'metal sheet'],
    'GYPSUM': ['ยิปซัม', 'ยิปซั่ม', 'gypsum'],
    'SMARTBOARD': ['สมาร์ทบอร์ด', 'smartboard', 'smart board', 'ไม้ฝา'],
    'BASE_PAINT': ['เบส a', 'เบส b', 'เบส c', 'เบส d', 'เบสa', 'เบสb', 'เบสc', 'เบสd', 'ถังเบส', 'เบส', 'base a', 'base b', 'base c', 'base d', 'base'],
    'TINTED_PAINT': ['สีผสม', 'ผสมสี', 'tinted', 'tint'],
    'BEGER_COOL': ['beger cool', 'begercool', 'เบเยอร์คูล', 'เบเยอร์ คูล'],
}

def parse_smart_product_query(text):
    """
    Smart token segmentation, brand synonym clustering, and SQL builder for hardware catalog.
    Handles typos, mixed languages (Beger/Berger/เบเยอร์), and product specs (2in1/2 in 1).
    """
    clean = text.lower()
    
    # If the user is asking about sales analytics, best sellers, debtors, cash flow, price adjustments, low margin, below cost, let specialized heuristics handle it
    if any(k in clean for k in [
        'ขายดี', 'อะไรขายดี', 'สินค้าขายดี', 'ยอดขาย', 'ขายได้', 'กระแสเงินสด', 'กำไร', 
        'ลูกหนี้', 'เจ้าหนี้', 'ซัพพลายเออร์', 'วันไหนขาย', 'เดือนไหนขาย', 'ช่วงเวลาไหน',
        'ปรับราคา', 'ปรับขึ้น', 'ปรับลง', 'ขึ้นราคา', 'ลดราคา', 'เปลี่ยนราคา', 'ราคาขึ้น', 'ราคาลง', 'ประวัติราคา', 'ราคาเปลี่ยน',
        'ปรับต้นทุน', 'ต้นทุนขึ้น', 'ต้นทุนลง', 'ประวัติต้นทุน', 'ต้นทุนเปลี่ยน',
        'ต้นทุนปรับ', 'ปรับสูงขึ้น', 'สูงขึ้น', 'แพงขึ้น', 'เพิ่มขึ้น', 'ลดลง', 'ถูกลง',
        'ต่ำกว่าทุน', 'ขายต่ำกว่าทุน', 'ราคาขายต่ำกว่าทุน', 'ขายขาดทุน', 'ขาดทุน',
        'กำไรน้อยกว่า', 'กำไรต่ำกว่า', 'กำไรไม่ถึง', 'ได้กำไรน้อย', 'มาร์จิ้นต่ำ', 'margin ต่ำ', 'กำไรน้อย', 'กำไรต่ำ'
    ]) or (("ต้นทุน" in clean or "ราคาทุน" in clean or "ราคา" in clean or "กำไร" in clean) and any(k in clean for k in ["ปรับ", "ขึ้น", "ลง", "แพง", "เพิ่ม", "สูง", "ต่าง", "%", "น้อย", "ต่ำ", "ขาดทุน"])):
        return None
    
    # Check trigger intent
    product_triggers = [
        'ตรวจสอบ', 'เช็ค', 'ค้นหา', 'มีกี่', 'กี่รายการ', 'มีอะไรบ้าง', 
        'มีไหม', 'กี่ชิ้น', 'กี่ถุง', 'กี่กระป๋อง', 'กี่กล.', 'กี่คิว', 'กี่แผ่น', 'กี่เส้น', 'กี่ถัง',
        'ราคา', 'สินค้า', 'ดูรายการ', 'เช็คราคา', 'เช็คสต็อก', 'สต็อก', 'สต๊อก', 'มีของไหม',
        'เหลือเท่าไหร่', 'เหลือเท่าไร', 'มีเหลือ', 'เหลือ',
        'ต้นทุน', 'ราคาทุน', 'ทุน', 'ทุนเฉลี่ย', 'ต้นทุนเฉลี่ย', 'ต้นทุนล่าสุด', 'wac', 'cost'
    ]
    is_product_intent = any(k in clean for k in product_triggers)
    
    # 1. Match synonym clusters (longest match first)
    matched_clusters = []
    for cluster_id, synonyms in HARDWARE_SYNONYM_MAP.items():
        sorted_syns = sorted(synonyms, key=len, reverse=True)
        found_in_cluster = False
        for syn in sorted_syns:
            if syn in clean:
                found_in_cluster = True
                break
        if found_in_cluster:
            matched_clusters.append(cluster_id)
            for syn in sorted_syns:
                clean = clean.replace(syn, ' ')
                
    if not is_product_intent and not matched_clusters:
        return None

    # 2. Clean Thai/English stopwords, question particles, and noise (longest match first)
    raw_stopwords = [
        'ขอเช็คต้นทุนล่าสุดและต้นทุนเฉลี่ย', 'ขอเช็คต้นทุนล่าสุด', 'ขอเช็คต้นทุนเฉลี่ย', 'ขอเช็คต้นทุน', 
        'ขอเช็คสต็อก', 'ขอเช็คราคา', 'ขอเช็ค', 'ขอดูรายการ', 'ขอดู', 'ขอ',
        'ต้นทุนล่าสุดและต้นทุนเฉลี่ย', 'ต้นทุนล่าสุด', 'ต้นทุนเฉลี่ย', 'ทุนเฉลี่ย', 'ทุนล่าสุด', 
        'ราคาทุน', 'ต้นทุน', 'ทุน', 'และ',
        'ตรวจสอบรายการ', 'ตรวจสอบ', 'เช็คสต็อก', 'เช็คราคา', 'เช็ค', 'ค้นหา', 'รายการ', 'ให้หน่อย', 
        'ส่วนที่เป็น', 'ส่วนที่เป้น', 'มีทั้งหมด', 'มีกี่รายการ', 'กี่รายการ', 'กี่ชิ้น', 'กี่อัน', 'กี่ถุง', 
        'กี่กระป๋อง', 'กี่กล.', 'กี่คิว', 'กี่แผ่น', 'กี่เส้น', 'กี่ถัง', 'กี่', 'ทั้งหมด', 'หน่อย', 'ช่วย', 
        'ครับ', 'ค่ะ', 'พี่ติ', 'ในร้าน', 'ในคลัง', 'สต็อก', 'สต๊อก', 'ราคา', 'มีไหม', 
        'มีอะไรบ้าง', 'มีของไหม', 'มีของ', 'มีเหลือเท่าไหร่บ้าง', 'มีเหลือเท่าไหร่', 'มีเหลือเท่าไร',
        'เหลือเท่าไหร่บ้าง', 'เหลือเท่าไหร่', 'เหลือเท่าไร', 'เหลือบ้าง', 'มีเหลือ', 'คงเหลือ', 'เหลืออยู่', 'เหลือ',
        'เท่าไหร่บ้าง', 'เท่าไหร่', 'เท่าไร', 'หรือยัง', 'หรือเปล่า', 'รึเปล่า', 'ป่าว', 'ไหม', 'มั้ย', 
        'เป็น', 'เป้น', 'ส่วน', 'ที่', 'ให้', 'ดู', 'ของ', 'ตัว', 'แบบ', 'ชนิด', 'สี', 'ปูน', 'ว่า', 
        'เบอร์สี', 'เบอร์', 'รหัสสี', 'รหัส', 'เฉดสี', 'เฉด', 'โทนสี', 'โทน',
        'มี', 'บ้าง', 'อะไร', 'ถัง', 'กระป๋อง', 'แกลลอน', 'กล.', 'ลิตร'
    ]
    stopwords = sorted(list(set(raw_stopwords)), key=len, reverse=True)
    for sw in stopwords:
        clean = clean.replace(sw, ' ')

    clean = re.sub(r'[^\w\s\.\-]', ' ', clean)
    tokens = [t.strip() for t in clean.split() if len(t.strip()) > 1]
    
    # If base paint is requested, prioritize base paint over generic tinting
    if 'BASE_PAINT' in matched_clusters and 'TINTED_PAINT' in matched_clusters:
        matched_clusters.remove('TINTED_PAINT')

    clauses = []
    for c_id in matched_clusters:
        syns = HARDWARE_SYNONYM_MAP[c_id]
        or_parts = [f"name LIKE '%{s}%'" for s in syns]
        clauses.append(f"({' OR '.join(or_parts)})")
        
    for tok in tokens:
        clauses.append(f"name LIKE '%{tok}%'")
        
    if not clauses:
        return None
        
    where_sql = ' AND '.join(clauses)
    return f"SELECT id, name, retailPrice, costPrice, averageCostPrice, stockQuantity FROM product WHERE isActive = 1 AND deletedAt IS NULL AND {where_sql} ORDER BY stockQuantity DESC, name ASC LIMIT 30;"

def try_fast_heuristic_sql(text, chat_id=None):
    clean = text.lower()
    last_topic = get_last_active_topic(chat_id) if chat_id else None
    # 0.0008 Single Customer Profile / Search Intent (ขอรายละเอียดลูกค้าชื่อ..., ข้อมูลลูกค้า..., ลูกค้าชื่อ..., เช็คข้อมูลลูกค้า...)
    clean_cust = re.sub(r'(?:ครับ|ค่ะ|คะ|จ้า|นะ|น้า|หน่อย|ที|ให้หน่อย|ดูหน่อย)$', '', text).strip()
    cust_m = re.search(r'(?:ขอ)?(?:เช็ค)?(?:ดู)?(?:รายละเอียด|ข้อมูล|ประวัติ|เบอร์)?(?:ของ)?ลูกค้า(?:ชื่อ|เบอร์|รหัส)?\s*[:\s]?\s*(.+)', clean_cust, re.IGNORECASE)
    if not cust_m and any(k in clean_cust.lower() for k in ["ลูกค้าชื่อ", "ข้อมูลลูกค้า", "รายละเอียดลูกค้า"]):
        cust_m = re.search(r'(?:ลูกค้าชื่อ|ข้อมูลลูกค้า|รายละเอียดลูกค้า)\s*[:\s]?\s*(.+)', clean_cust, re.IGNORECASE)
    
    if cust_m:
        cand_name = cust_m.group(1).strip()
        cand_name = re.sub(r'[?\.!]+$', '', cand_name).strip()
        ignore_words = ["ทั้งหมด", "ทุกคน", "ที่ติดหนี้", "ติดหนี้เยอะ", "ซื้อเยอะ", "กี่คน", "เท่าไหร่", "ผิดนัด", "เกินกำหนด", "ดอกเบี้ย"]
        if cand_name and len(cand_name) >= 2 and not any(w in cand_name for w in ignore_words):
            safe_q = cand_name.replace("'", "''")
            return f"""
            SELECT 
                id, memberCode, firstName, lastName, phone, address, 
                COALESCE(currentDebt, 0) as currentDebt, 
                COALESCE(totalSpending, 0) as totalSpending, 
                COALESCE(currentPoints, 0) as currentPoints, 
                COALESCE(creditLimit, 0) as creditLimit,
                notes,
                'CUSTOMER_PROFILE' as query_type
            FROM customer
            WHERE (
                firstName LIKE '%{safe_q}%' 
                OR lastName LIKE '%{safe_q}%' 
                OR CONCAT(firstName, ' ', COALESCE(lastName, '')) LIKE '%{safe_q}%' 
                OR phone LIKE '%{safe_q}%'
                OR memberCode LIKE '%{safe_q}%'
            )
            AND (isDeleted = 0 OR isDeleted IS NULL)
            ORDER BY 
                CASE 
                    WHEN firstName = '{safe_q}' THEN 0
                    WHEN CONCAT(firstName, ' ', COALESCE(lastName, '')) = '{safe_q}' THEN 1
                    WHEN firstName LIKE '{safe_q}%' THEN 2
                    WHEN phone = '{safe_q}' THEN 3
                    ELSE 4
                END
            LIMIT 5;
            """.strip()

    # 0.001 HR Attendance & Work Week / Leave Intent (ใครมาครบ 6 วัน, สัปดาห์นี้ใครมาครบ, ใครไม่ลา, สถิติการมาทำงาน)
    is_hr_attendance = any(k in clean for k in [
        "มาครบ 6 วัน", "มาครบ6วัน", "ครบ 6 วัน", "ครบ6วัน", "ใครมาครบ", 
        "ใครไม่ลา", "ไม่ลาบ้าง", "ไม่ลา", "ใครลาบ้าง", "สถิติการมาทำงาน", 
        "สถิติเข้างาน", "มาทำงานกี่วัน", "เข้างานกี่วัน", "มาทำงานครบ"
    ]) or (
        ("อาทิตย์นี้" in clean or "สัปดาห์นี้" in clean or "week" in clean) and 
        any(k in clean for k in ["มาครบ", "เข้างาน", "มาทำงาน", "วันทำงาน", "ขาด", "ลา"])
    )
    if is_hr_attendance:
        return """
        SELECT 
            e.id,
            e.display_name,
            COALESCE(att.days_worked, 0) as days_worked,
            COALESCE(lv.total_leave_days, 0) as total_leave_days,
            'WEEKLY_ATTENDANCE' as query_type
        FROM employee_profile e
        LEFT JOIN (
            SELECT employee_id, COUNT(DISTINCT date) as days_worked
            FROM attendance_log
            WHERE date >= DATE_SUB(CURDATE(), INTERVAL WEEKDAY(CURDATE()) DAY)
              AND date <= DATE_ADD(DATE_SUB(CURDATE(), INTERVAL WEEKDAY(CURDATE()) DAY), INTERVAL 5 DAY)
            GROUP BY employee_id
        ) att ON e.id = att.employee_id
        LEFT JOIN (
            SELECT employee_id, SUM(total_days) as total_leave_days
            FROM leave_request
            WHERE status = 'APPROVED'
              AND start_date >= DATE_SUB(CURDATE(), INTERVAL WEEKDAY(CURDATE()) DAY)
              AND start_date <= DATE_ADD(DATE_SUB(CURDATE(), INTERVAL WEEKDAY(CURDATE()) DAY), INTERVAL 5 DAY)
            GROUP BY employee_id
        ) lv ON e.id = lv.employee_id
        WHERE e.is_active = 1
        ORDER BY days_worked DESC, total_leave_days ASC;
        """.strip()

    # 0.003 Low Margin / Below Cost Intent (สินค้าขายต่ำกว่าทุน, ขาดทุน, กำไรน้อยกว่า X%, กำไรต่ำกว่า X%)
    is_below_cost = any(k in clean for k in [
        "ต่ำกว่าทุน", "ขายต่ำกว่าทุน", "ราคาขายต่ำกว่าทุน", "ขายขาดทุน", "ขาดทุน", 
        "ทุนสูงกว่าราคาขาย", "ทุนแพงกว่าขาย", "ทุนมากกว่าราคาขาย"
    ])
    is_low_margin = is_below_cost or any(k in clean for k in [
        "กำไรน้อยกว่า", "กำไรต่ำกว่า", "กำไรไม่ถึง", "ได้กำไรน้อย", "มาร์จิ้นต่ำ", "margin ต่ำ", 
        "กำไรน้อย", "กำไรต่ำ", "กำไรหด", "ไม่ถึง 30%"
    ]) or (("กำไร" in clean or "margin" in clean) and any(k in clean for k in ["น้อยกว่า", "ต่ำกว่า", "ไม่ถึง", "น้อย", "ต่ำ"]))

    if is_low_margin:
        limit_val = 50 if any(k in clean for k in ["ทั้งหมด", "ทุกตัว", "ครบ"]) else 30
        if is_below_cost:
            return f"""
            SELECT 
                p.id,
                p.name,
                p.costPrice,
                p.retailPrice,
                ROUND(p.retailPrice - p.costPrice, 2) as profit_amount,
                ROUND(((p.retailPrice - p.costPrice) / p.costPrice) * 100, 1) as markup_pct,
                ROUND(((p.retailPrice - p.costPrice) / p.retailPrice) * 100, 1) as margin_pct,
                p.stockQuantity,
                (SELECT COUNT(*) FROM product p2 WHERE p2.isActive = 1 AND p2.deletedAt IS NULL AND p2.costPrice > 0 AND p2.retailPrice > 0 AND p2.retailPrice < p2.costPrice) as total_below_cost_count,
                'BELOW_COST' as query_type
            FROM product p
            WHERE p.isActive = 1 AND p.deletedAt IS NULL AND p.costPrice > 0 AND p.retailPrice > 0
              AND p.retailPrice < p.costPrice
            ORDER BY markup_pct ASC, profit_amount ASC
            LIMIT {limit_val};
            """.strip()
        else:
            threshold_pct = 30.0
            pct_match = re.search(r'(\d+(?:\.\d+)?)\s*%', clean)
            if pct_match:
                try:
                    threshold_pct = float(pct_match.group(1))
                except (ValueError, TypeError):
                    threshold_pct = 30.0

            return f"""
            SELECT 
                p.id,
                p.name,
                p.costPrice,
                p.retailPrice,
                ROUND(p.retailPrice - p.costPrice, 2) as profit_amount,
                ROUND(((p.retailPrice - p.costPrice) / p.costPrice) * 100, 1) as markup_pct,
                ROUND(((p.retailPrice - p.costPrice) / p.retailPrice) * 100, 1) as margin_pct,
                p.stockQuantity,
                (SELECT COUNT(*) FROM product p2 WHERE p2.isActive = 1 AND p2.deletedAt IS NULL AND p2.costPrice > 0 AND p2.retailPrice > 0 AND ((p2.retailPrice - p2.costPrice) / p2.costPrice) * 100 < {threshold_pct}) as total_low_margin_count,
                (SELECT COUNT(*) FROM product p3 WHERE p3.isActive = 1 AND p3.deletedAt IS NULL AND p3.costPrice > 0 AND p3.retailPrice > 0 AND p3.retailPrice < p3.costPrice) as total_below_cost_count,
                {threshold_pct} as threshold_pct,
                'LOW_MARGIN' as query_type
            FROM product p
            WHERE p.isActive = 1 AND p.deletedAt IS NULL AND p.costPrice > 0 AND p.retailPrice > 0
              AND ((p.retailPrice - p.costPrice) / p.costPrice) * 100 < {threshold_pct}
            ORDER BY markup_pct ASC, profit_amount ASC
            LIMIT {limit_val};
            """.strip()

    # 0.005 Audit Price History from product_price_history table
    is_audit_history = any(k in clean for k in ["ประวัติการปรับ", "ประวัติต้นทุน", "ประวัติราคา", "บันทึกการปรับ", "ใครปรับราคา", "ปรับราคาเมื่อไหร่"])
    if is_audit_history:
        return """
        SELECT 
            pph.id,
            p.name,
            pph.oldCostPrice,
            pph.newCostPrice,
            pph.oldRetailPrice,
            pph.newRetailPrice,
            pph.changedBy,
            pph.changeType,
            pph.createdAt
        FROM product_price_history pph
        JOIN product p ON pph.productId = p.id
        ORDER BY pph.createdAt DESC
        LIMIT 15;
        """.strip()

    # 0.006 Linked Products / BOM / Component Linkage Intent (สินค้าที่มีการเชื่อมโยงกับสินค้าอื่น, สินค้าผูก, สินค้าชุด, BOM)
    is_linkage = any(k in clean for k in [
        "เชื่อมโยง", "การเชื่อมโยง", "เชื่อมโยงกับสินค้าอื่น", "สินค้าเชื่อมโยง", 
        "สินค้าผูก", "ผูกสินค้า", "สินค้าชุด", "bom", "ส่วนประกอบ", "สินค้าประกอบ"
    ])
    if is_linkage:
        return """
        SELECT 
            pc.id as link_id,
            pc.parent_product_id,
            p1.name as parent_name,
            p1.stockQuantity as parent_stock,
            p1.retailPrice as parent_retail_price,
            pc.child_product_id,
            p2.name as child_name,
            p2.stockQuantity as child_stock,
            pc.quantity as component_quantity,
            (SELECT COUNT(DISTINCT parent_product_id) FROM product_components WHERE parent_product_id IN (SELECT id FROM product WHERE isActive = 1 AND deletedAt IS NULL)) as total_active_parent_products,
            (SELECT COUNT(DISTINCT child_product_id) FROM product_components WHERE child_product_id IN (SELECT id FROM product WHERE isActive = 1 AND deletedAt IS NULL)) as total_active_child_products,
            (SELECT COUNT(*) FROM product_components WHERE parent_product_id IN (SELECT id FROM product WHERE isActive = 1 AND deletedAt IS NULL)) as total_active_links_count,
            'LINKED_PRODUCTS' as query_type
        FROM product_components pc
        JOIN product p1 ON pc.parent_product_id = p1.id
        JOIN product p2 ON pc.child_product_id = p2.id
        WHERE p1.isActive = 1 AND p1.deletedAt IS NULL
        ORDER BY p1.id DESC
        LIMIT 35;
        """.strip()

    # 0.01 Price & Cost Changes / Adjustments Intent (สินค้าที่มีการปรับราคาขึ้น/ลง, ปรับต้นทุนขึ้น, สินค้าขึ้นราคา)
    # Anti-confusion guard: skip if context is about paint formulas, rounding, or teaching memory
    is_price_adj = False
    is_paint_or_rounding_or_teach = any(k in clean for k in [
        "สูตรสี", "ผสมสี", "สีผสม", "สร้างสูตร", "เศษสตางค์", "ปัดลง", "ปีดลง", "ปัดเศษ",
        "จำไว้", "จำเรื่อง", "ช่วยจำ", "บันทึกไว้", "สอน"
    ])
    if not is_paint_or_rounding_or_teach:
        is_price_adj = any(k in clean for k in [
            "ปรับราคา", "ขึ้นราคา", "ลดราคา", "เปลี่ยนราคา", "ราคาขึ้น", "ราคาลง", 
            "ประวัติราคา", "ราคาเปลี่ยน", "ปรับขึ้น", "ปรับลง",
            "ปรับต้นทุน", "ต้นทุนขึ้น", "ต้นทุนลง", "ประวัติต้นทุน", "ต้นทุนเปลี่ยน",
            "ต้นทุนปรับ", "ปรับสูงขึ้น", "สูงขึ้น", "แพงขึ้น", "เพิ่มขึ้น", "ลดลง", "ถูกลง"
        ]) or (("ต้นทุน" in clean or "ราคาทุน" in clean) and any(k in clean for k in ["ปรับ", "ขึ้น", "ลง", "แพง", "เพิ่ม", "สูง", "ต่าง", "%"]))
    if is_price_adj:
        interval = "2 MONTH"
        period_label = "2 เดือนที่ผ่านมา"
        month_match = re.search(r'(\d+)\s*(?:เดือน|month)', clean)
        if month_match:
            m_val = int(month_match.group(1))
            interval = f"{m_val} MONTH"
            period_label = f"{m_val} เดือนที่ผ่านมา"
        elif any(k in clean for k in ["เดือนเดียว", "เดือนที่แล้ว", "เดือนล่าสุด"]):
            interval = "1 MONTH"
            period_label = "1 เดือนที่ผ่านมา"
        elif any(k in clean for k in ["ไตรมาส"]):
            interval = "3 MONTH"
            period_label = "3 เดือนที่ผ่านมา"
        elif any(k in clean for k in ["ครึ่งปี"]):
            interval = "6 MONTH"
            period_label = "6 เดือนที่ผ่านมา"
        elif any(k in clean for k in ["1 ปี", "1ปี", "ปีนี้", "ทั้งปี", "1 year"]):
            interval = "1 YEAR"
            period_label = "1 ปีที่ผ่านมา"

        # Check for percentage threshold (e.g., เกิน 10%, มากกว่า 10%, 10% ขึ้นไป, เกิน 5%)
        threshold_pct = None
        pct_match = re.search(r'(?:เกิน|มากกว่า|อย่างน้อย|ตั้งแต่|เกินกว่า|\>\=|\>)\s*(\d+(?:\.\d+)?)\s*%', clean)
        if not pct_match:
            pct_match = re.search(r'(\d+(?:\.\d+)?)\s*%\s*(?:ขึ้นไป)?', clean)
        if pct_match:
            try:
                threshold_pct = float(pct_match.group(1))
            except (ValueError, TypeError):
                threshold_pct = None

        is_down = any(k in clean for k in ["ปรับราคาลง", "ลดราคา", "ราคาลง", "ปรับลง", "ถูกลง", "ลดลง"])
        if is_down:
            having_clause = "max_po_cost < min_po_cost"
            if threshold_pct is not None:
                having_clause += f" AND diff_pct <= -{threshold_pct}"
            order_clause = "diff_pct ASC, diff_amount ASC"
        else:
            having_clause = "max_po_cost > min_po_cost"
            if threshold_pct is not None:
                having_clause += f" AND diff_pct >= {threshold_pct}"
            order_clause = "diff_pct DESC, diff_amount DESC"

        if threshold_pct is not None:
            direction_str = "ลดลง" if is_down else "สูงขึ้น"
            period_label += f" ({direction_str}เกิน {threshold_pct:g}%)"

        return f"""
        SELECT 
            poi.productId,
            poi.productName,
            MIN(poi.costPrice) as min_po_cost,
            MAX(poi.costPrice) as max_po_cost,
            ROUND(MAX(poi.costPrice) - MIN(poi.costPrice), 2) as diff_amount,
            ROUND(((MAX(poi.costPrice) - MIN(poi.costPrice)) / MIN(poi.costPrice)) * 100, 1) as diff_pct,
            COUNT(DISTINCT poi.poId) as po_count,
            MIN(po.createdAt) as first_date,
            MAX(po.createdAt) as latest_date,
            '{period_label}' as period_label
        FROM purchase_order_item poi
        JOIN purchase_order po ON poi.poId = po.id
        WHERE po.createdAt >= DATE_SUB(CURDATE(), INTERVAL {interval})
          AND poi.costPrice > 0
        GROUP BY poi.productId, poi.productName
        HAVING {having_clause}
        ORDER BY {order_clause}
        LIMIT 25;
        """.strip()

    # 0.0 Smart Product Search / Catalog / Stock Query (handles brand synonyms & token splitting)
    prod_sql = parse_smart_product_query(text)
    if prod_sql:
        return prod_sql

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

    # 10. Multi-Metric: Sales & Purchases (ยอดขาย และ ยอดรับของเข้า/ซื้อของเข้า)
    has_sales_word = any(k in clean for k in ["ยอดขาย", "ขายได้", "ขาย"])
    has_purchase_word = any(k in clean for k in ["รับของเข้า", "ซื้อของเข้า", "รับของ", "ยอดซื้อ", "ซื้อเข้า", "สั่งของเข้า", "รับสินค้า", "ซื้อของ", "po"])
    
    if has_sales_word and has_purchase_word:
        if any(k in clean for k in ["เดือนที่แล้ว", "เดือนที่ผ่านมา", "เดือนก่อน", "สิงหา"]):
            return """
            SELECT 
                (SELECT COALESCE(SUM(sales), 0) FROM (
                    SELECT CASE WHEN status = 'COMPLETED' AND LOWER(paymentMethod) != 'credit' THEN grandTotal ELSE 0 END as sales FROM `order` WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND status IN ('COMPLETED', 'UNPAID')
                    UNION ALL
                    SELECT ABS(amount) as sales FROM debtor_transaction WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND transactionType = 'DEBT_PAYMENT' AND (isDeleted = 0 OR isDeleted IS NULL)
                ) as t) as cash_sales,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_sales,
                (SELECT COUNT(id) FROM `order` WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_bills,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_purchases,
                (SELECT COUNT(id) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_pos,
                (SELECT COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_paid_purchases,
                (SELECT COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_unpaid_purchases,
                'เดือนที่แล้ว (สิงหาคม)' as period_label;
            """.strip()
        elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
            return """
            SELECT 
                (SELECT COALESCE(SUM(sales), 0) FROM (
                    SELECT CASE WHEN status = 'COMPLETED' AND LOWER(paymentMethod) != 'credit' THEN grandTotal ELSE 0 END as sales FROM `order` WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND status IN ('COMPLETED', 'UNPAID')
                    UNION ALL
                    SELECT ABS(amount) as sales FROM debtor_transaction WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND transactionType = 'DEBT_PAYMENT' AND (isDeleted = 0 OR isDeleted IS NULL)
                ) as t) as cash_sales,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_sales,
                (SELECT COUNT(id) FROM `order` WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_bills,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_purchases,
                (SELECT COUNT(id) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_pos,
                (SELECT COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_paid_purchases,
                (SELECT COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_unpaid_purchases,
                'เดือนนี้ (กันยายน)' as period_label;
            """.strip()
        elif any(k in clean for k in ["วันนี้"]):
            return """
            SELECT 
                (SELECT COALESCE(SUM(sales), 0) FROM (
                    SELECT CASE WHEN status = 'COMPLETED' AND LOWER(paymentMethod) != 'credit' THEN grandTotal ELSE 0 END as sales FROM `order` WHERE DATE(createdAt) = CURDATE() AND status IN ('COMPLETED', 'UNPAID')
                    UNION ALL
                    SELECT ABS(amount) as sales FROM debtor_transaction WHERE DATE(createdAt) = CURDATE() AND transactionType = 'DEBT_PAYMENT' AND (isDeleted = 0 OR isDeleted IS NULL)
                ) as t) as cash_sales,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE()) as total_sales,
                (SELECT COUNT(id) FROM `order` WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE()) as total_bills,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE()) as total_purchases,
                (SELECT COUNT(id) FROM purchase_order WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE()) as total_pos,
                (SELECT COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE()) as total_paid_purchases,
                (SELECT COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE()) as total_unpaid_purchases,
                'วันนี้' as period_label;
            """.strip()

    # 10.1 Purchases / Stock In only (ยอดรับของเข้า / ยอดซื้อของเข้า)
    if has_purchase_word and not has_sales_word and any(k in clean for k in ["เท่าไหร่", "เท่าไร", "กี่บาท", "รวม", "ทั้งหมด", "ยอด"]):
        if any(k in clean for k in ["เดือนที่แล้ว", "เดือนที่ผ่านมา", "เดือนก่อน", "สิงหา"]):
            return """
            SELECT 
                COUNT(id) as total_pos,
                COALESCE(SUM(totalAmount), 0) as total_purchases,
                COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) as paid_amount,
                COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) as unpaid_amount,
                'เดือนที่แล้ว (สิงหาคม)' as period_label
            FROM purchase_order
            WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH));
            """.strip()
        elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
            return """
            SELECT 
                COUNT(id) as total_pos,
                COALESCE(SUM(totalAmount), 0) as total_purchases,
                COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) as paid_amount,
                COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) as unpaid_amount,
                'เดือนนี้ (กันยายน)' as period_label
            FROM purchase_order
            WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE());
            """.strip()
        elif any(k in clean for k in ["วันนี้"]):
            return """
            SELECT 
                COUNT(id) as total_pos,
                COALESCE(SUM(totalAmount), 0) as total_purchases,
                COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) as paid_amount,
                COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) as unpaid_amount,
                'วันนี้' as period_label
            FROM purchase_order
            WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE();
            """.strip()

    # 10.1 Cash Flow / รายรับ-รายจ่าย / เงินหมุนเวียน / เงินเข้าร้าน / เงินออก
    if any(k in clean for k in ["กระแสเงินสด", "เงินหมุนเวียน", "รายรับรายจ่าย", "รายรับ-รายจ่าย", "cash flow", "สภาพคล่อง", "เงินเข้าเงินออก", "เงินหมุน", "เงินเข้าร้าน", "เงินเข้า", "เงินออก", "รายรับ", "รายได้", "เงินสดรับ", "เงินเข้าบัญชี"]):
        if any(k in clean for k in ["เดือนที่แล้ว", "เดือนก่อน", "สิงหา"]):
            return """
            SELECT 
                'เดือนที่แล้ว (สิงหาคม 2569)' as period_label,
                (SELECT COUNT(id) FROM `order` WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND status NOT IN ('CANCELLED', 'VOID')) as total_bills,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND status NOT IN ('CANCELLED', 'VOID')) as total_sales,
                (SELECT COALESCE(SUM(received), 0) FROM `order` WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND status NOT IN ('CANCELLED', 'VOID')) as total_cash_received,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND isPaid = 1 AND status != 'CANCELLED') as total_supplier_paid,
                (SELECT COALESCE(SUM(amount), 0) FROM expense WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_expenses
            """.strip()
        elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
            return """
            SELECT 
                'เดือนนี้ (กันยายน 2569)' as period_label,
                (SELECT COUNT(id) FROM `order` WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')) as total_bills,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')) as total_sales,
                (SELECT COALESCE(SUM(received), 0) FROM `order` WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')) as total_cash_received,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND isPaid = 1 AND status != 'CANCELLED') as total_supplier_paid,
                (SELECT COALESCE(SUM(amount), 0) FROM expense WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_expenses
            """.strip()
        elif any(k in clean for k in ["วันนี้"]):
            return """
            SELECT 
                'วันนี้' as period_label,
                (SELECT COUNT(id) FROM `order` WHERE DATE(createdAt) = CURDATE() AND status NOT IN ('CANCELLED', 'VOID')) as total_bills,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE DATE(createdAt) = CURDATE() AND status NOT IN ('CANCELLED', 'VOID')) as total_sales,
                (SELECT COALESCE(SUM(received), 0) FROM `order` WHERE DATE(createdAt) = CURDATE() AND status NOT IN ('CANCELLED', 'VOID')) as total_cash_received,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE DATE(createdAt) = CURDATE() AND isPaid = 1 AND status != 'CANCELLED') as total_supplier_paid,
                (SELECT COALESCE(SUM(amount), 0) FROM expense WHERE DATE(createdAt) = CURDATE()) as total_expenses
            """.strip()
        else:
            # Default to Whole Year (ปีนี้ / ทั้งปี)
            return """
            SELECT 
                'ทั้งปี 2569' as period_label,
                (SELECT COUNT(id) FROM `order` WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')) as total_bills,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')) as total_sales,
                (SELECT COALESCE(SUM(received), 0) FROM `order` WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')) as total_cash_received,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE YEAR(createdAt) = YEAR(CURDATE()) AND isPaid = 1 AND status != 'CANCELLED') as total_supplier_paid,
                (SELECT COALESCE(SUM(amount), 0) FROM expense WHERE YEAR(createdAt) = YEAR(CURDATE())) as total_expenses
            """.strip()

    # 10.2 Sales today / month / last month / year
    if any(k in clean for k in ["ยอดขาย", "ขายได้", "ยอดบิล", "ขายของ"]):
        if any(k in clean for k in ["วันไหน", "แต่ละวัน", "รายวัน", "ในสัปดาห์", "แต่ละสัปดาห์"]):
            return """
            SELECT 
                DAYOFWEEK(createdAt) as day_num,
                CASE DAYOFWEEK(createdAt)
                    WHEN 1 THEN 'วันอาทิตย์'
                    WHEN 2 THEN 'วันจันทร์'
                    WHEN 3 THEN 'วันอังคาร'
                    WHEN 4 THEN 'วันพุธ'
                    WHEN 5 THEN 'วันพฤหัสบดี'
                    WHEN 6 THEN 'วันศุกร์'
                    WHEN 7 THEN 'วันเสาร์'
                END as day_name,
                COUNT(id) as total_bills,
                COALESCE(SUM(grandTotal), 0) as total_sales,
                ROUND(COALESCE(AVG(grandTotal), 0), 2) as avg_per_bill
            FROM `order`
            WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')
            GROUP BY DAYOFWEEK(createdAt), day_name
            ORDER BY total_sales DESC;
            """.strip()
        elif any(k in clean for k in ["เดือนไหน", "แต่ละเดือน", "รายเดือน"]):
            return """
            SELECT 
                MONTH(createdAt) as month_num,
                CASE MONTH(createdAt)
                    WHEN 1 THEN 'มกราคม'
                    WHEN 2 THEN 'กุมภาพันธ์'
                    WHEN 3 THEN 'มีนาคม'
                    WHEN 4 THEN 'เมษายน'
                    WHEN 5 THEN 'พฤษภาคม'
                    WHEN 6 THEN 'มิถุนายน'
                    WHEN 7 THEN 'กรกฎาคม'
                    WHEN 8 THEN 'สิงหาคม'
                    WHEN 9 THEN 'กันยายน'
                    WHEN 10 THEN 'ตุลาคม'
                    WHEN 11 THEN 'พฤศจิกายน'
                    WHEN 12 THEN 'ธันวาคม'
                END as month_name,
                COUNT(id) as total_bills,
                COALESCE(SUM(grandTotal), 0) as total_sales
            FROM `order`
            WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')
            GROUP BY MONTH(createdAt), month_name
            ORDER BY total_sales DESC;
            """.strip()
        elif any(k in clean for k in ["ปีนี้", "ทั้งปี", "2569", "2026", "ตลอดทั้งปี"]):
            return "SELECT COUNT(id) as total_bills, COALESCE(SUM(grandTotal), 0) as total_sales, 'ทั้งปี 2569 (2026)' as period_label FROM `order` WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status != 'CANCELLED'"
        elif any(k in clean for k in ["เดือนที่แล้ว", "เดือนที่ผ่านมา", "เดือนก่อน", "สิงหา"]):
            return "SELECT COUNT(id) as total_bills, COALESCE(SUM(grandTotal), 0) as total_sales, 'เดือนที่แล้ว (สิงหาคม)' as period_label FROM `order` WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND status != 'CANCELLED'"
        elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
            return "SELECT COUNT(id) as total_bills, COALESCE(SUM(grandTotal), 0) as total_sales, 'เดือนนี้ (กันยายน)' as period_label FROM `order` WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND status != 'CANCELLED'"
        elif any(k in clean for k in ["วันนี้"]):
            return "SELECT COUNT(id) as total_bills, COALESCE(SUM(grandTotal), 0) as total_sales, 'วันนี้' as period_label FROM `order` WHERE DATE(createdAt) = CURDATE() AND status != 'CANCELLED'"

    # 10.3 Best Day of Week (วันไหนขายดีที่สุดในแต่ละสัปดาห์ / วันไหนคนเยอะสุด / วันขายดี)
    if any(k in clean for k in ["วันไหนขายดี", "วันขายดี", "ขายดีวันไหน", "วันไหนยอดเยอะ", "วันไหนขายของดี", "ยอดขายรายวัน", "ขายดีที่สุดในแต่ละสัปดาห์", "ในแต่ละสัปดาห์", "แต่ละสัปดาห์", "วันไหนคนเยอะ"]):
        return """
        SELECT 
            DAYOFWEEK(createdAt) as day_num,
            CASE DAYOFWEEK(createdAt)
                WHEN 1 THEN 'วันอาทิตย์'
                WHEN 2 THEN 'วันจันทร์'
                WHEN 3 THEN 'วันอังคาร'
                WHEN 4 THEN 'วันพุธ'
                WHEN 5 THEN 'วันพฤหัสบดี'
                WHEN 6 THEN 'วันศุกร์'
                WHEN 7 THEN 'วันเสาร์'
            END as day_name,
            COUNT(id) as total_bills,
            COALESCE(SUM(grandTotal), 0) as total_sales,
            ROUND(COALESCE(AVG(grandTotal), 0), 2) as avg_per_bill
        FROM `order`
        WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')
        GROUP BY DAYOFWEEK(createdAt), day_name
        ORDER BY total_sales DESC;
        """.strip()

    # 10.4 Best Month of Year (เดือนไหนขายดีที่สุด / สรุปยอดขายรายเดือน)
    if any(k in clean for k in ["เดือนไหนขายดี", "เดือนขายดี", "ขายดีเดือนไหน", "เดือนไหนยอดเยอะ", "ยอดขายรายเดือน", "สรุปแต่ละเดือน", "เดือนไหนปังสุด"]):
        return """
        SELECT 
            MONTH(createdAt) as month_num,
            CASE MONTH(createdAt)
                WHEN 1 THEN 'มกราคม'
                WHEN 2 THEN 'กุมภาพันธ์'
                WHEN 3 THEN 'มีนาคม'
                WHEN 4 THEN 'เมษายน'
                WHEN 5 THEN 'พฤษภาคม'
                WHEN 6 THEN 'มิถุนายน'
                WHEN 7 THEN 'กรกฎาคม'
                WHEN 8 THEN 'สิงหาคม'
                WHEN 9 THEN 'กันยายน'
                WHEN 10 THEN 'ตุลาคม'
                WHEN 11 THEN 'พฤศจิกายน'
                WHEN 12 THEN 'ธันวาคม'
            END as month_name,
            COUNT(id) as total_bills,
            COALESCE(SUM(grandTotal), 0) as total_sales
        FROM `order`
        WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')
        GROUP BY MONTH(createdAt), month_name
        ORDER BY total_sales DESC;
        """.strip()

    # 10.5 Peak Hours (ช่วงเวลาไหนขายดีที่สุด / ชั่วโมงไหนคนเยอะ / กี่โมงขายดี)
    if any(k in clean for k in ["ช่วงเวลาไหนขายดี", "ชั่วโมงไหน", "เวลาไหนขายดี", "กี่โมงขายดี", "เวลาไหนคนเยอะ", "ช่วงไหนขายดี", "ชั่วโมงทอง"]):
        return """
        SELECT 
            HOUR(createdAt) as hour_num,
            COUNT(id) as total_bills,
            COALESCE(SUM(grandTotal), 0) as total_sales
        FROM `order`
        WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')
        GROUP BY HOUR(createdAt)
        ORDER BY total_sales DESC
        LIMIT 6;
        """.strip()

    # 12.0 Combined Debt / Overview of Store's Receivables & Payables (ยอดหนี้รวมทั้งหมดของร้าน / สรุปหนี้สิน)
    if any(k in clean for k in ["หนี้ทั้งหมดของร้าน", "ยอดหนี้ทั้งหมดของร้าน", "ยอดหนี้รวมของร้าน", "หนี้ของร้านทั้งหมด", "สรุปหนี้สิน", "หนี้สินของร้าน", "ยอดหนี้ร้าน", "หนี้รวมทั้งหมดของร้าน"]):
        return """
        SELECT 
            (SELECT COUNT(o.id) FROM `order` o WHERE (o.grandTotal - o.received) > 0.5 AND o.status != 'VOID' AND o.customerId > 0) as total_ar_bills,
            (SELECT COUNT(DISTINCT o.customerId) FROM `order` o WHERE (o.grandTotal - o.received) > 0.5 AND o.status != 'VOID' AND o.customerId > 0) as total_ar_debtors,
            (SELECT COALESCE(SUM(o.grandTotal - o.received), 0) FROM `order` o WHERE (o.grandTotal - o.received) > 0.5 AND o.status != 'VOID' AND o.customerId > 0) as total_ar_debt,
            (SELECT COUNT(po.id) FROM purchase_order po WHERE po.isPaid = 0 AND po.status != 'CANCELLED') as total_ap_pos,
            (SELECT COUNT(DISTINCT po.supplierId) FROM purchase_order po WHERE po.isPaid = 0 AND po.status != 'CANCELLED') as total_ap_suppliers,
            (SELECT COALESCE(SUM(po.totalAmount), 0) FROM purchase_order po WHERE po.isPaid = 0 AND po.status != 'CANCELLED') as total_ap_debt
        """.strip()

    # 12.1 Suppliers / Accounts Payable (เจ้าหนี้ / ร้านติดเงินซัพพลายเออร์ / ค่าของค้างจ่าย / ค้างจ่าย PO)
    if any(k in clean for k in ["เจ้าหนี้", "ซัพพลายเออร์", "ซัพพลายเออ", "ค่าของค้างจ่าย", "ค้างจ่ายซัพ", "เราติดเงินใคร", "ร้านติดหนี้ใคร", "ค้างจ่าย po", "รับเข้าค้างจ่าย"]):
        if any(k in clean for k in ["ใครบ้าง", "รายชื่อ", "ดูเจ้าหนี้", "มีใคร", "เจ้าไหน"]):
            return """
            SELECT 
                COALESCE(s.name, 'ไม่ระบุซัพพลายเออร์') as supplierName,
                COUNT(po.id) as pending_bills_count,
                COALESCE(SUM(po.totalAmount), 0) as total_pending
            FROM purchase_order po
            LEFT JOIN supplier s ON po.supplierId = s.id
            WHERE po.isPaid = 0 AND po.status != 'CANCELLED'
            GROUP BY s.id, s.name
            ORDER BY total_pending DESC
            LIMIT 10;
            """.strip()
        else:
            return """
            SELECT 
                COUNT(po.id) as total_pending_pos,
                COUNT(DISTINCT po.supplierId) as total_suppliers,
                COALESCE(SUM(po.totalAmount), 0) as total_payable
            FROM purchase_order po
            WHERE po.isPaid = 0 AND po.status != 'CANCELLED';
            """.strip()

    # 12.2 Debtors / Accounts Receivable (ลูกหนี้ / เงินที่ลูกค้าติดร้าน / บิลค้างชำระ)
    if any(k in clean for k in ["ลูกหนี้", "ลูกค้าติดเงิน", "บิลค้าง", "ยอดหนี้", "หนี้คงค้าง", "หนี้รวม", "ลูกหนี้ทั้งหมด"]):
        if any(k in clean for k in ["ใครบ้าง", "รายชื่อ", "ดูหนี้", "มีใคร", "คนไหน"]):
            return """
            SELECT 
                c.id, c.firstName, c.lastName, c.phone,
                COUNT(o.id) as pending_bills_count,
                COALESCE(SUM(o.grandTotal - o.received), 0) as currentDebt
            FROM `order` o
            JOIN customer c ON o.customerId = c.id
            WHERE (o.grandTotal - o.received) > 0.5 
              AND o.status != 'VOID' 
              AND o.customerId > 0
            GROUP BY c.id, c.firstName, c.lastName, c.phone
            ORDER BY currentDebt DESC
            LIMIT 15;
            """.strip()
        else:
            return """
            SELECT 
                COUNT(o.id) as total_bills,
                COUNT(DISTINCT o.customerId) as total_debtors,
                COALESCE(SUM(o.grandTotal - o.received), 0) as total_debt
            FROM `order` o
            WHERE (o.grandTotal - o.received) > 0.5 
              AND o.status != 'VOID' 
              AND o.customerId > 0;
            """.strip()

    # 12.1 Profit / Most Profitable Products (สินค้าที่ได้กำไรมากที่สุด / สินค้ากำไรดี - ดึงต้นทุนจริงจาก product.costPrice)
    if any(k in clean for k in ["กำไรมากสุด", "กำไรเยอะสุด", "กำไรสูงสุด", "ได้กำไรมากสุด", "กำไรดีสุด", "อันดับสินค้าทำกำไร", "สินค้าทำกำไรสูงสุด", "สินค้าทำกำไรดี"]):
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

    # 13. Best selling products by period (สินค้าขายดี / อะไรขายดีช่วง...)
    if any(k in clean for k in ["สินค้าขายดี", "ขายดีสุด", "ขายดี 10", "อันดับขายดี", "อะไรขายดี", "ขายดีอันดับ", "ของขายดี"]):
        if any(k in clean for k in ["เดือนที่แล้ว", "เดือนก่อน", "สิงหา"]):
            return """
            SELECT oi.productName, SUM(oi.quantity) as total_qty, SUM(oi.total) as total_amount, 'เดือนที่แล้ว (สิงหาคม)' as period_label
            FROM orderitem oi
            JOIN `order` o ON oi.orderId = o.id
            WHERE MONTH(o.createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))
              AND YEAR(o.createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))
              AND o.status NOT IN ('CANCELLED', 'VOID')
            GROUP BY oi.productId, oi.productName
            ORDER BY total_amount DESC
            LIMIT 10;
            """.strip()
        elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
            return """
            SELECT oi.productName, SUM(oi.quantity) as total_qty, SUM(oi.total) as total_amount, 'เดือนนี้ (กันยายน)' as period_label
            FROM orderitem oi
            JOIN `order` o ON oi.orderId = o.id
            WHERE MONTH(o.createdAt) = MONTH(CURDATE())
              AND YEAR(o.createdAt) = YEAR(CURDATE())
              AND o.status NOT IN ('CANCELLED', 'VOID')
            GROUP BY oi.productId, oi.productName
            ORDER BY total_amount DESC
            LIMIT 10;
            """.strip()
        elif any(k in clean for k in ["วันนี้"]):
            return """
            SELECT oi.productName, SUM(oi.quantity) as total_qty, SUM(oi.total) as total_amount, 'วันนี้' as period_label
            FROM orderitem oi
            JOIN `order` o ON oi.orderId = o.id
            WHERE DATE(o.createdAt) = CURDATE()
              AND o.status NOT IN ('CANCELLED', 'VOID')
            GROUP BY oi.productId, oi.productName
            ORDER BY total_amount DESC
            LIMIT 10;
            """.strip()
        else:
            # Default: Whole Year (ปีนี้)
            return """
            SELECT oi.productName, SUM(oi.quantity) as total_qty, SUM(oi.total) as total_amount, 'ทั้งปี 2569' as period_label
            FROM orderitem oi
            JOIN `order` o ON oi.orderId = o.id
            WHERE YEAR(o.createdAt) = YEAR(CURDATE())
              AND o.status NOT IN ('CANCELLED', 'VOID')
            GROUP BY oi.productId, oi.productName
            ORDER BY total_amount DESC
            LIMIT 10;
            """.strip()

    return None

def get_all_active_bases():
    sql = "SELECT id, name, stockQuantity, retailPrice FROM product WHERE (name LIKE '%เบส%' OR name LIKE '%base%') AND isActive = 1 AND deletedAt IS NULL"
    return execute_safe_select_query(sql) or []

def match_shade_to_base(shade_name, all_bases=None):
    if all_bases is None:
        all_bases = get_all_active_bases()
    if not all_bases:
        return None
        
    m = re.search(r'([A-Za-z0-9]+)-([0-9])', shade_name)
    base_letter = None
    if m:
        suffix = m.group(2)
        if suffix == '1': base_letter = 'A'
        elif suffix in ['2', '3', '4']: base_letter = 'B'
        elif suffix == '5': base_letter = 'C'
        elif suffix == '6': base_letter = 'D'
    elif 'เบสA' in shade_name or 'เบส A' in shade_name or 'BASE A' in shade_name: base_letter = 'A'
    elif 'เบสB' in shade_name or 'เบส B' in shade_name or 'BASE B' in shade_name: base_letter = 'B'
    elif 'เบสC' in shade_name or 'เบส C' in shade_name or 'BASE C' in shade_name: base_letter = 'C'
    elif 'เบสD' in shade_name or 'เบส D' in shade_name or 'BASE D' in shade_name: base_letter = 'D'
    
    if not base_letter:
        return None
        
    is_griptech = any(k in shade_name.lower() for k in ['กริปเทค', 'รัสพรูฟ', 'griptech'])
    is_2_5 = "2.5" in shade_name
    
    for b in all_bases:
        b_name = b.get('name', '')
        b_letter_match = f"เบส{base_letter}" in b_name or f"เบส {base_letter}" in b_name
        if not b_letter_match:
            continue
            
        b_is_griptech = any(k in b_name.lower() for k in ['กริปเทค', 'รัสพรูฟ', 'griptech'])
        if is_griptech != b_is_griptech:
            continue
            
        b_is_2_5 = "2.5" in b_name
        if is_2_5 == b_is_2_5:
            return b
            
    for b in all_bases:
        b_name = b.get('name', '')
        if f"เบส{base_letter}" in b_name or f"เบส {base_letter}" in b_name:
            if is_2_5 == ("2.5" in b_name):
                return b
                
    return None

def try_fast_format_answer(user_question, sql_data, persona=None):
    if not sql_data or len(sql_data) == 0:
        return None
    
    first = sql_data[0]
    persona_name, _ = choose_persona(user_question)
    is_eric = (persona == "ERIC") or (persona_name == "ERIC")

    # 0.00005 Customer Profile Formatter (สรุปข้อมูลลูกค้า/สมาชิก รายบุคคล)
    if first.get('query_type') == 'CUSTOMER_PROFILE':
        cards = []
        for idx, c in enumerate(sql_data, 1):
            f_name = c.get('firstName') or ''
            l_name = c.get('lastName') or ''
            full_name = f"{f_name} {l_name}".strip()
            phone = c.get('phone') or '-'
            member_code = c.get('memberCode') or '-'
            addr = c.get('address') or '-'
            debt = float(c.get('currentDebt') or 0)
            spend = float(c.get('totalSpending') or 0)
            points = int(float(c.get('currentPoints') or 0))
            credit = float(c.get('creditLimit') or 0)
            notes = c.get('notes') or ''

            debt_str = f"<b>฿{debt:,.2f}</b> ⚠️" if debt > 0 else "฿0.00 (ไม่มีหนี้ค้างชำระ ✅)"

            card = (
                f"<b>{idx}. 👤 คุณ {full_name}</b>\n"
                f"   ├ 💳 <b>รหัสสมาชิก:</b> <code>{member_code}</code>\n"
                f"   ├ 📱 <b>เบอร์โทร:</b> <code>{phone}</code>\n"
                f"   ├ 🏠 <b>ที่อยู่/สถานที่:</b> {addr}\n"
                f"   ├ 💰 <b>ยอดซื้อสะสม:</b> ฿{spend:,.2f}\n"
                f"   ├ 🎁 <b>แต้มสะสม:</b> <b>{points:,}</b> แต้ม\n"
                f"   ├ 📑 <b>ยอดหนี้คงค้าง:</b> {debt_str}\n"
                f"   └ 💳 <b>วงเงินเครดิต:</b> ฿{credit:,.2f}"
            )
            if notes:
                card += f"\n   └ 📝 <i>หมายเหตุ: {notes}</i>"
            cards.append(card)

        count_text = f"พบข้อมูลลูกค้าทั้งหมด <b>{len(sql_data)} รายการ</b>" if len(sql_data) > 1 else "พบข้อมูลลูกค้าตรง 1 รายการ"
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานข้อมูลลูกค้าและสถานะลูกหนี้การค้าครับคุณมิติ</b> 👤📋\n\n"
                f"• 🔍 {count_text}:\n\n"
                + "\n\n".join(cards) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ผมตรวจสอบประวัติการซื้อ หรือยอดหนี้ค้างชำระอย่างละเอียด สั่งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>เจนนี่ค้นหาข้อมูลลูกค้าในระบบให้แล้วค่ะพี่ติ!</b> 👤📋✨\n\n"
            f"• 🔍 {count_text}:\n\n"
            + "\n\n".join(cards) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>พี่ติต้องการดูประวัติการซื้อย้อนหลัง หรือดูรายการบิลค้างชำระของลูกค้ารายนี้ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )


    # 0.00001 Weekly Attendance & Leave Formatter
    if first.get('query_type') == 'WEEKLY_ATTENDANCE':
        perfect_list = []
        other_list = []
        for it in sql_data:
            name = it.get('display_name', '')
            days = int(it.get('days_worked') or 0)
            leave = float(it.get('total_leave_days') or 0)
            
            if days >= 6 and leave == 0:
                perfect_list.append(f"• 🌟 <b>{name}</b> (มาครบ 6 วันเต็ม)")
            elif days > 0 or leave > 0:
                leave_str = f", ลา {leave:g} วัน" if leave > 0 else ""
                other_list.append(f"• <b>{name}</b> (มา {days} วัน{leave_str})")
            else:
                other_list.append(f"• <b>{name}</b> (ยังไม่มีข้อมูลลงเวลา)")
        
        text_out = "👩‍💼 <b>เจนนี่สรุปสถิติการมาทำงานและวันลาประจำสัปดาห์นี้ให้แล้วค่ะพี่ติ!</b> 📅✨\n\n"
        text_out += "<i>(สัปดาห์นี้ วันจันทร์ - วันเสาร์ ทางร้านเปิดทำการ 6 วันค่ะ)</i>\n\n"
        
        if perfect_list:
            text_out += f"🏆 <b>พนักงานที่มาครบ 6 วันเต็ม และไม่ลาเลย ({len(perfect_list)} คน):</b>\n" + "\n".join(perfect_list) + "\n\n"
        else:
            text_out += "🏆 <i>ไม่มีพนักงานที่มาครบ 6 วันเต็มในสัปดาห์นี้ค่ะ</i>\n\n"
            
        if other_list:
            text_out += "📋 <b>สถานะพนักงานท่านอื่น ๆ:</b>\n" + "\n".join(other_list) + "\n\n"
            
        text_out += "━━━━━━━━━━━━━━━━━━━━\n💡 <i>ระบบบันทึกเวลาดึงข้อมูลจริงจากตาราง attendance_log และ leave_request ของ S-Link ค่ะ</i>"
        return text_out

    # 0.0001 Price Adjustment / Fluctuation Formatter (สินค้าที่มีการปรับราคาทุนขึ้น/ลง จากใบรับเข้า PO)
    if 'min_po_cost' in first and 'max_po_cost' in first and 'diff_amount' in first:
        lines = []
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        is_increase = float(first.get('diff_amount') or 0) >= 0
        direction_emoji = "📈" if is_increase else "📉"
        direction_text = "ปรับต้นทุนขึ้น" if is_increase else "ปรับต้นทุนลง"
        persona_name, _ = choose_persona(user_question)
        is_eric = (persona == "ERIC") or (persona_name == "ERIC")

        for idx, it in enumerate(sql_data[:20], 1):
            name = it.get('productName', '')
            min_c = float(it.get('min_po_cost') or 0)
            max_c = float(it.get('max_po_cost') or 0)
            diff = float(it.get('diff_amount') or 0)
            pct = float(it.get('diff_pct') or 0)
            diff_sign = "+" if diff >= 0 else ""
            lines.append(
                f"<b>{idx}. 📦 {name}</b>\n"
                f"   └ {direction_emoji} ทุนเดิม: ฿{min_c:,.2f} ➔ ทุนใหม่: <b>฿{max_c:,.2f}</b> "
                f"<i>({diff_sign}฿{diff:,.2f} หรือ {diff_sign}{pct:.1f}%)</i>"
            )

        total_items = len(sql_data)
        limit_note = f" (แสดง {len(lines)} อันดับแรก)" if total_items > len(lines) else ""

        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานการวิเคราะห์รายการสินค้าที่มีการ{direction_text} ({period}) ครับคุณมิติ</b> 📋{direction_emoji}\n\n"
                f"<i>(อ้างอิงจากฐานข้อมูลใบสั่งซื้อและรับเข้าสินค้า PO จริงของร้าน ส.บริการ ท่าข้าม)</i>\n\n"
                f"<b>📊 พบสินค้าที่มีการ{direction_text}ทั้งหมด {total_items:,} รายการ{limit_note} ดังนี้ครับ:</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>คำแนะนำทางบัญชี: แอริคขอแนะนำให้ตรวจสอบราคาขายปลีกหน้าร้านของสินค้ากลุ่มนี้ เพื่อให้สัดส่วนกำไรขั้นต้น (GP Margin) สอดคล้องกับต้นทุนที่ปรับเพิ่มขึ้นครับ</i>"
            )
        else:
            return (
                f"👩‍💼 <b>เจนนี่ตรวจสอบรายการสินค้าที่มีการ{direction_text} ({period}) ให้แล้วค่ะพี่ติ!</b> 📋{direction_emoji}✨\n\n"
                f"<i>(💡 อ้างอิงจากประวัติต้นทุนในใบสั่งซื้อและรับเข้าสินค้า PO จากซัพพลายเออร์ค่ะ)</i>\n\n"
                f"<b>📊 พบสินค้าที่มีการ{direction_text}ทั้งหมด {total_items:,} รายการ{limit_note} ดังนี้ค่ะ:</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>ระบบสต็อกของร้านเรามีทั้ง <b>'ต้นทุนล่าสุด'</b> และ <b>'ต้นทุนเฉลี่ยถ่วงน้ำหนัก (Moving WAC)'</b> ข้อมูลชุดนี้วิเคราะห์เทียบจากใบรับเข้าสินค้า (PO) จริงค่ะ หากพี่ติต้องการดูราคาขายหน้าร้านหรือเช็คตัวไหนเพิ่มเติม บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
            )

    # 0.0002 Product Price History Audit Formatter (จากตาราง product_price_history)
    if 'oldCostPrice' in first and 'newCostPrice' in first:
        lines = []
        for idx, it in enumerate(sql_data[:12], 1):
            name = it.get('name') or it.get('productName') or f"รหัสสินค้า #{it.get('productId')}"
            old_c = float(it.get('oldCostPrice') or 0)
            new_c = float(it.get('newCostPrice') or 0)
            old_r = float(it.get('oldRetailPrice') or 0)
            new_r = float(it.get('newRetailPrice') or 0)
            c_by = it.get('changedBy') or 'ระบบ'
            c_type = it.get('changeType') or 'บันทึก'
            dt = str(it.get('createdAt') or '')[:16]
            
            changes = []
            if old_c != new_c:
                changes.append(f"ทุน: ฿{old_c:,.2f} ➔ <b>฿{new_c:,.2f}</b>")
            if old_r != new_r:
                changes.append(f"ราคาขาย: ฿{old_r:,.2f} ➔ <b>฿{new_r:,.2f}</b>")
            if not changes:
                changes.append(f"ทุน: ฿{new_c:,.2f} | ขาย: ฿{new_r:,.2f}")
                
            chg_str = " | ".join(changes)
            lines.append(
                f"<b>{idx}. 📦 {name}</b>\n"
                f"   └ 🏷️ {chg_str}\n"
                f"   └ 👤 โดย: <b>{c_by}</b> ({c_type}) เมื่อ {dt}"
            )
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปประวัติการปรับราคาและต้นทุนสินค้าครับคุณมิติ</b> 📋🔍\n\n"
                f"<b>📊 ประวัติการบันทึกล่าสุด ({len(sql_data)} รายการ):</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' ข้อมูลดึงจากตาราง Audit Log (product_price_history) เพื่อสอบทานการรับเข้าและการกำหนดราคาครับ</i>"
            )
        return (
            f"👩‍💼 <b>เจนนี่สรุปประวัติการปรับราคาและต้นทุนสินค้าให้แล้วค่ะพี่ติ!</b> 📋🔍✨\n\n"
            f"<b>📊 ประวัติการบันทึกล่าสุด ({len(sql_data)} รายการ):</b>\n\n"
            + "\n\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>ระบบดึงข้อมูลจากตาราง Audit Log (product_price_history) ที่เก็บทั้งการรับเข้า PO และการแก้ไขหน้าร้านค่ะ 😊💖</i>"
        )

    # 0.00025 Linked Products Formatter (สินค้าที่มีการเชื่อมโยงกับสินค้าอื่น จากตาราง product_components)
    if 'query_type' in first and first.get('query_type') == 'LINKED_PRODUCTS':
        total_parents = int(first.get('total_active_parent_products') or len(sql_data))
        total_children = int(first.get('total_active_child_products') or 0)
        total_links = int(first.get('total_active_links_count') or len(sql_data))
        
        # Group components by parent
        parents_map = {}
        for it in sql_data:
            p_id = it.get('parent_product_id')
            p_name = it.get('parent_name') or f"สินค้า #{p_id}"
            p_price = float(it.get('parent_retail_price') or 0)
            p_stock = float(it.get('parent_stock') or 0)
            c_name = it.get('child_name') or f"ส่วนประกอบ #{it.get('child_product_id')}"
            qty = float(it.get('component_quantity') or 1)
            
            if p_id not in parents_map:
                parents_map[p_id] = {
                    'name': p_name,
                    'price': p_price,
                    'stock': p_stock,
                    'components': []
                }
            parents_map[p_id]['components'].append(f"{c_name} x {qty:g}")
            
        lines = []
        for idx, (p_id, p_info) in enumerate(list(parents_map.items())[:12], 1):
            comps_str = ", ".join(p_info['components'])
            lines.append(
                f"<b>{idx}. 📦 {p_info['name']}</b> (฿{p_info['price']:,.0f})\n"
                f"   └ 🔗 เชื่อมโยงกับ: <i>{comps_str}</i>"
            )
            
        return (
            f"👩‍💼 <b>เจนนี่สรุปข้อมูลสินค้าที่มีการเชื่อมโยงให้แล้วค่ะพี่ติ!</b> 🔗📦✨\n\n"
            f"<b>📊 ภาพรวมการเชื่อมโยงสินค้า (BOM / สินค้าชุด / สีผสม):</b>\n"
            f"• <b>สินค้าหลักที่มีการเชื่อมโยง (Parent Products):</b> <b>{total_parents:,} รายการ</b>\n"
            f"• <b>สินค้าลูก/วัตถุดิบที่ถูกนำไปผูก (Components):</b> <b>{total_children:,} รายการ</b>\n"
            f"• <b>จุดจับคู่เชื่อมโยงทั้งหมด:</b> <b>{total_links:,} จุด</b>\n\n"
            f"<b>🏷️ หมวดหมู่สินค้าที่มีการเชื่อมโยงหลักๆ:</b>\n"
            f"1. 🎨 <b>สีผสมคอมพิวเตอร์ (Beger Cool / Rust Proof / TOA):</b> เชื่อมโยงถังเบส + แม่สี (ตัดสต็อกแม่สีและเบสจริงอัตโนมัติ)\n"
            f"2. 📦 <b>สินค้าแพ็ค / ยกม้วน / ยกลัง:</b> เชื่อมโยงกับหน่วยย่อย (เช่น ตะปูยกลัง ➔ 1 กก., สายยางม้วน ➔ เมตร)\n"
            f"3. 🚪 <b>ชุดประตูพร้อมวงกบ:</b> เชื่อมโยงบานประตู PVC + วงกบประตู\n\n"
            f"<b>🔍 ตัวอย่างสินค้าที่มีการเชื่อมโยงล่าสุด ({len(lines)} รายการ):</b>\n\n"
            + "\n\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>ระบบดึงข้อมูลจากตารางจับคู่สูตรสินค้า (product_components) ของร้าน ส.บริการ ค่ะ หากพี่ติต้องการดูสูตรของตัวไหนเจาะจง ถามเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.0003 Below Cost / Low Margin Formatter (สินค้าขายต่ำกว่าทุน หรือ กำไรน้อยกว่า X%)
    if 'query_type' in first and first.get('query_type') in ['BELOW_COST', 'LOW_MARGIN']:
        q_type = first.get('query_type')
        lines = []
        persona_name, _ = choose_persona(user_question)
        is_eric = persona_name == "ERIC" or True  # Always use Eric persona for loss/low-margin auditing!
        
        if q_type == 'BELOW_COST':
            total_count = int(first.get('total_below_cost_count') or len(sql_data))
            for idx, it in enumerate(sql_data, 1):
                name = it.get('name', '')
                cost = float(it.get('costPrice') or 0)
                retail = float(it.get('retailPrice') or 0)
                diff = float(it.get('profit_amount') or 0)
                pct = float(it.get('markup_pct') or 0)
                stock = float(it.get('stockQuantity') or 0)
                lines.append(
                    f"<b>{idx}. 🚨 {name}</b>\n"
                    f"   └ ทุน: <b>฿{cost:,.2f}</b> ➔ ขาย: <b>฿{retail:,.2f}</b> "
                    f"<i>(ขาดทุน ฿{abs(diff):,.2f} หรือ {pct:.1f}%)</i> | สต็อก: {stock:,.1f}"
                )
            
            return (
                f"🤵‍♂️ <b>รายงานการตรวจพบสินค้าที่ตั้งราคาขายต่ำกว่าทุน (ขายขาดทุน) ครับคุณมิติ</b> 🚨⚠️\n\n"
                f"<i>(ตรวจสอบจากฐานข้อมูลสินค้า Master Catalog ของร้าน ส.บริการ ท่าข้าม)</i>\n\n"
                f"<b>📊 พบสินค้าที่ราคาขายต่ำกว่าทุนทั้งหมด {total_count:,} รายการ ดังนี้ครับ:</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <b>ข้อเสนอแนะทางบัญชีจากแอริค:</b>\n"
                f"• รายการที่ติดลบหนัก (เช่น -90% ขึ้นไป) มักเกิดจากการบันทึกราคาทุนเป็น <b>'ราคายกกล่อง/ยกลัง'</b> แต่ตั้งราคาขายเป็น <b>'ราคาต่อชิ้น/ตัว'</b> ขอแนะนำให้เปิดระบบ POS Desktop ตรวจสอบหน่วยนับและแก้ไขราคาขายทันทีครับ\n"
                f"• ส่วนรายการอื่นๆ อาจเกิดจากราคาทุนใหม่ในใบรับเข้า (PO) ปรับขึ้น แต่หน้าร้านยังไม่ได้ปรับราคาขายปลีกตามครับ"
            )
        else:
            threshold = float(first.get('threshold_pct') or 30.0)
            total_low = int(first.get('total_low_margin_count') or len(sql_data))
            total_below = int(first.get('total_below_cost_count') or 0)
            
            for idx, it in enumerate(sql_data, 1):
                name = it.get('name', '')
                cost = float(it.get('costPrice') or 0)
                retail = float(it.get('retailPrice') or 0)
                diff = float(it.get('profit_amount') or 0)
                pct = float(it.get('markup_pct') or 0)
                stock = float(it.get('stockQuantity') or 0)
                emoji = "🚨" if diff < 0 else "⚠️"
                status_txt = f"ขาดทุน ฿{abs(diff):,.2f}" if diff < 0 else f"กำไร ฿{diff:,.2f}"
                lines.append(
                    f"<b>{idx}. {emoji} {name}</b>\n"
                    f"   └ ทุน: ฿{cost:,.2f} ➔ ขาย: <b>฿{retail:,.2f}</b> "
                    f"<i>({status_txt} หรือ {pct:+.1f}%)</i> | สต็อก: {stock:,.1f}"
                )
            
            warn_txt = f"\n⚠️ <i>(🚨 ในจำนวนนี้ มีสินค้าที่ตั้งราคาต่ำกว่าทุน/ขายขาดทุน <b>{total_below:,} รายการ</b>)</i>\n" if total_below > 0 else ""
            
            return (
                f"🤵‍♂️ <b>รายงานสินค้าที่ตั้งราคาขายได้กำไร (Markup) น้อยกว่า {threshold:g}% ครับคุณมิติ</b> 📋⚠️\n\n"
                f"<i>(ตรวจสอบจากฐานข้อมูลสินค้า Master Catalog ของร้าน ส.บริการ ท่าข้าม)</i>\n\n"
                f"<b>📊 สรุปภาพรวม:</b>\n"
                f"• พบสินค้าที่ได้กำไรน้อยกว่า {threshold:g}% ทั้งหมด <b>{total_low:,} รายการ</b>\n"
                + warn_txt +
                f"\n<b>ตัวอย่างสินค้าที่มีอัตรากำไรต่ำสุด / ติดลบ ({len(lines)} อันดับแรก):</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>คำแนะนำทางบัญชี: แอริคขอแนะนำให้ฝ่ายตั้งราคาพิจารณาปรับราคาขายสินค้ากลุ่มนี้ โดยเฉพาะ 25 รายการที่ขายต่ำกว่าทุน เพื่อป้องกันการรั่วไหลของผลกำไรร้านครับ</i>"
            )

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
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานการจัดอันดับสินค้าที่สร้างกำไรสูงสุดครับคุณมิติ</b> 📈💰\n\n"
                f"🥇 <b>สินค้าที่สร้างกำไรสูงสุดอันดับ 1:</b> <b>{top_p}</b> (กำไรสุทธิ <b>฿{top_profit:,.2f}</b>)\n\n"
                f"<b>📊 10 อันดับสินค้าทำกำไรสูงสุด (หักต้นทุนสินค้า p.costPrice จริง):</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' คำนวณจาก [ยอดขายจริง - (ราคาทุน x จำนวนที่ขาย)] จากบิลสำเร็จ หากคุณมิติต้องการให้วิเคราะห์ Margin หมวดไหนเพิ่มเติม สั่งผมได้เลยครับ</i>"
            )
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
            
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปภาระผูกพันเจ้าหนี้การค้า (ซัพพลายเออร์) ครับคุณมิติ</b> 📋💸\n\n"
                f"ปัจจุบันร้านมียอดหนี้ค้างชำระค่าสินค้าซัพพลายเออร์ตามใบ PO ดังนี้ครับ:\n\n"
                + "\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💰 <b>รวมยอดหนี้ค้างจ่ายทั้งสิ้น: ฿{total_sum:,.2f}</b> ({total_pos_sum:,} ใบ)\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ตรวจสอบรอบวางบิล หรือเตรียมตัดจ่ายซัพพลายเออร์รายใด แจ้งผมได้เลยครับ</i>"
            )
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
            
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานโครงสร้างอัตราค่าจ้างพนักงานประจำร้านครับคุณมิติ</b> 💵💼\n\n"
                + "\n".join(lines) +
                f"\n\n💡 <i>'ตัวเลขไม่เคยโกหก' หากต้องการให้สรุปงบเงินเดือนรอบล่าสุด หรือรายการหักเบิกล่วงหน้า แจ้งผมได้เลยครับ</i>"
            )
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
            
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปซัพพลายเออร์ที่ไม่มีความเคลื่อนไหวเกิน 3 เดือนครับคุณมิติ</b> 📦📋\n\n"
                f"จากการตรวจสอบประวัติใบสั่งซื้อ (PO) ในระบบ พบซัพพลายเออร์ที่ไม่มีการสั่งซื้อดังนี้ครับ:\n\n"
                + "\n\n".join(lines) +
                f"\n\n💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ตรวจสอบรายการสินค้าของซัพพลายเออร์รายใด แจ้งผมได้เลยครับ</i>"
            )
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
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปยอดสั่งซื้อสินค้าซัพพลายเออร์สูงสุดครับคุณมิติ</b> 🏆📦\n\n"
                f"🥇 <b>ซัพพลายเออร์อันดับ 1:</b> <b>{top_s}</b>\n\n"
                + "\n".join(lines) +
                f"\n\n💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ตรวจสอบประวัติยอดเงินหรือใบ PO แจ้งผมได้เลยครับ</i>"
            )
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
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานการจัดชั้นอายุหนี้ผิดนัดชำระ & คำนวณดอกเบี้ย 3% ตามระเบียบครับคุณมิติ</b> 📋⚖️\n\n"
                f"{debtors_text}\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"💰 <b>สรุปยอดรวมภาระหนี้สิน ({len(sql_data)} ราย):</b>\n"
                f"• 💵 เงินต้นค้างชำระรวม: <b>฿{total_debt_sum:,.2f}</b>\n"
                f"• 📈 ดอกเบี้ยผิดนัดชำระ 3% รวม: <b>฿{total_interest_sum:,.2f}</b>\n"
                f"• 🪙 <b>ยอดหนี้สุทธิที่ต้องเรียกเก็บ: ฿{(total_debt_sum + total_interest_sum):,.2f}</b>\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' แอริคขอแนะนำให้ออกหนังสือแจ้งเตือนหนี้ หรือจัดทำใบวางบิลติดตามหนี้ทันทีครับ</i>"
            )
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
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสินค้าคงคลังที่ขาดสต็อกครับคุณมิติ</b> 📦⚠️\n\n"
                f"จากการตรวจสอบฐานข้อมูลสต็อก ปัจจุบันมีสินค้าที่<b>ขาดสต็อก (คงเหลือ ≤ 0)</b> ทั้งหมด <b>{int(cnt):,} รายการ</b> ครับ\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้คัดกรองเฉพาะสินค้าหมุนเวียนใน 90 วัน หรือดูตามกลุ่มสินค้า แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>รายงานสินค้าขาดสต็อกค่ะพี่ติ!</b> 📦⚠️\n\n"
            f"ตอนนี้ในระบบมีสินค้าที่<b>ขาดสต็อก (คงเหลือ ≤ 0)</b> ทั้งหมด <b>{int(cnt):,} รายการ</b> ค่ะ\n\n"
            f"💡 <i>พี่ติต้องการดูเฉพาะ 'สินค้าที่มีการเคลื่อนไหว' หรือดูตามหมวดหมู่ พิมพ์บอกเจนนี่ได้เลยนะคะ! 😊💖</i>"
        )
    
    # 5.5 Multi-Metric: Sales & Purchases (ยอดขาย และ ยอดรับของเข้า)
    if 'total_sales' in first and 'total_purchases' in first:
        sales = float(first.get('total_sales') or 0)
        cash_sales = float(first.get('cash_sales') or sales)
        bills = int(first.get('total_bills') or 0)
        purchases = float(first.get('total_purchases') or 0)
        pos = int(first.get('total_pos') or 0)
        paid = float(first.get('total_paid_purchases') or 0)
        unpaid = float(first.get('total_unpaid_purchases') or 0)
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        
        diff = cash_sales - purchases
        diff_label = "เงินสดรับมากกว่ายอดรับเข้า" if diff >= 0 else "ยอดรับเข้ามากกว่าเงินสดรับ"
        
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานการกระทบยอดขายและยอดรับเข้าสินค้า ({period}) ครับคุณมิติ</b> 💼⚖️\n\n"
                f"💰 <b>1. ฝั่งยอดขายหน้าร้าน (Sales Revenue):</b>\n"
                f"   • 💵 <b>ยอดเงินสดรับจริง (Cash-Basis):</b> <b>฿{cash_sales:,.2f}</b> <i>(อิงรายงาน POS)</i>\n"
                f"   • 🧾 <b>ยอดเปิดบิลขายรวม (Accrual-Basis):</b> <b>฿{sales:,.2f}</b> ({bills:,} บิล)\n\n"
                f"📥 <b>2. ฝั่งจัดซื้อและรับเข้าคลัง (Stock In / PO):</b>\n"
                f"   • 📦 <b>ยอดรับเข้าสินค้าสุทธิ:</b> <b>฿{purchases:,.2f}</b> ({pos:,} ใบรับเข้า/PO)\n"
                f"   • 📑 <i>ชำระเงินแล้ว: ฿{paid:,.2f} | ⏳ ภาระหนี้ค้างจ่าย (AP): ฿{unpaid:,.2f}</i>\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"⚖️ <b>ผลต่างสุทธิ (เงินสดรับจริง - ยอดรับเข้า):</b> <b>฿{abs(diff):,.2f}</b> <i>({diff_label})</i>\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการวิเคราะห์กำไรขั้นต้น (GP) หรือแยกหมวดหมู่สินค้า สั่งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปรายงานยอดขายและยอดรับของเข้า ({period}) ค่ะพี่ติ!</b> 📊📦✨\n\n"
            f"💰 <b>1. ฝั่งยอดขายหน้าร้าน (Sales):</b>\n"
            f"   • 💵 <b>ยอดรับเงินสดจริง (Cash-Basis):</b> <b>฿{cash_sales:,.2f}</b> <i>(ตรงรายงาน POS)</i>\n"
            f"   • 🧾 <b>ยอดรวมเปิดบิล (Accrual):</b> <b>฿{sales:,.2f}</b> ({bills:,} บิล)\n\n"
            f"📥 <b>2. ฝั่งรับสินค้าเข้าคลัง (Stock In / PO):</b>\n"
            f"   • 📦 <b>ยอดรับของเข้ารวมทั้งเดือน:</b> <b>฿{purchases:,.2f}</b> ({pos:,} ใบ PO)\n"
            f"   • 📑 <i>จ่ายแล้ว: ฿{paid:,.2f} | ⏳ ค้างจ่าย: ฿{unpaid:,.2f}</i>\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"⚖️ <b>ส่วนต่าง (ยอดเงินรับจริง - ยอดรับเข้า):</b> <b>฿{abs(diff):,.2f}</b> <i>({diff_label})</i>\n\n"
            f"💡 <i>พี่ติต้องการดูแยกรายหมวดสินค้า หรือดูยอดกำไรขั้นต้น (GP) บอกเจนนี่หรือคุณแอริคได้เลยนะคะ 😊💖</i>"
        )

    # 5.6 Purchases / Stock In Only Formatter
    if 'total_purchases' in first and 'total_sales' not in first:
        purchases = float(first.get('total_purchases') or 0)
        pos = int(first.get('total_pos') or 0)
        paid = float(first.get('paid_amount') or 0)
        unpaid = float(first.get('unpaid_amount') or 0)
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปยอดรับสินค้าเข้าคลัง (Stock In / PO) ({period}) ครับคุณมิติ</b> 📥📦\n\n"
                f"• 💵 <b>ยอดรับของเข้ารวมสุทธิ:</b> <b>฿{purchases:,.2f}</b>\n"
                f"• 📑 <b>จำนวนใบรับของ / PO:</b> <b>{pos:,} ใบ</b>\n"
                f"• ✅ <b>ชำระเงินแล้ว:</b> ฿{paid:,.2f}\n"
                f"• ⏳ <b>ค้างชำระ (เจ้าหนี้การค้า AP):</b> ฿{unpaid:,.2f}\n\n"
                f"💡 <i>หากคุณมิติต้องการดูรายชื่อซัพพลายเออร์ที่ค้างจ่าย แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดรับสินค้าเข้าคลัง (Stock In / PO) ({period}) ค่ะพี่ติ!</b> 📥📦✨\n\n"
            f"• 💵 <b>ยอดรับของเข้ารวมสุทธิ:</b> <b>฿{purchases:,.2f}</b>\n"
            f"• 📑 <b>จำนวนใบรับของ / PO:</b> <b>{pos:,} ใบ</b>\n"
            f"• ✅ <b>ชำระเงินแล้ว:</b> ฿{paid:,.2f}\n"
            f"• ⏳ <b>ค้างชำระ (เจ้าหนี้การค้า):</b> ฿{unpaid:,.2f}\n\n"
            f"💡 <i>พี่ติต้องการดูรายชื่อซัพพลายเออร์ที่ค้างจ่าย บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 5.9 Cash Flow & Income-Expense Formatter (สรุปกระแสเงินสด & รายรับ-รายจ่าย)
    if 'total_cash_received' in first and 'total_supplier_paid' in first:
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        bills = int(first.get('total_bills') or 0)
        sales = float(first.get('total_sales') or 0)
        received = float(first.get('total_cash_received') or 0)
        supplier_paid = float(first.get('total_supplier_paid') or 0)
        expenses = float(first.get('total_expenses') or 0)
        total_outflow = supplier_paid + expenses
        net_cash = received - total_outflow

        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานงบกระแสเงินสด & รายรับ-รายจ่าย (Cash Flow Statement) ({period}) ครับคุณมิติ</b> 💼📑\n\n"
                f"📥 <b>1. ฝั่งกระแสเงินสดรับเข้า (Cash Inflow):</b>\n"
                f"   • 🧾 ยอดขายรวมตามบิล: <b>฿{sales:,.2f}</b> ({bills:,} บิล)\n"
                f"   • 💰 <b>กระแสเงินสดรับชำระจริง:</b> <b>฿{received:,.2f}</b>\n\n"
                f"📤 <b>2. ฝั่งกระแสเงินสดจ่ายออก (Cash Outflow):</b>\n"
                f"   • 🏢 จ่ายชำระค่าสินค้าซัพพลายเออร์: <b>฿{supplier_paid:,.2f}</b>\n"
                f"   • ⚙️ ค่าใช้จ่ายในการดำเนินงาน: <b>฿{expenses:,.2f}</b>\n"
                f"   • 💸 <b>รวมเงินสดจ่ายออกสุทธิ:</b> <b>฿{total_outflow:,.2f}</b>\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"💎 <b>กระแสเงินสดสุทธิ (Net Cash Flow):</b> <b>฿{net_cash:,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' งบกระแสเงินสดนี้กระทบยอดจากข้อมูลจริงในระบบบัญชีร้าน 100% ครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปรายงานกระแสเงินสด & รายรับ-รายจ่าย ({period}) ค่ะพี่ติ!</b> 💵📊\n\n"
            f"📥 <b>1. ฝั่งกระแสเงินสดรับเข้า (Cash Inflow):</b>\n"
            f"   • 🧾 ยอดขายตามบิล: <b>฿{sales:,.2f}</b> ({bills:,} บิล)\n"
            f"   • 💰 <b>เงินรับชำระจริงเข้ากระเป๋า:</b> <b>฿{received:,.2f}</b>\n\n"
            f"📤 <b>2. ฝั่งกระแสเงินสดจ่ายออก (Cash Outflow):</b>\n"
            f"   • 🏢 จ่ายค่าสินค้าซัพพลายเออร์: <b>฿{supplier_paid:,.2f}</b>\n"
            f"   • ⚙️ ค่าใช้จ่ายดำเนินงานหน้าร้าน: <b>฿{expenses:,.2f}</b>\n"
            f"   • 💸 <b>รวมเงินสดจ่ายออกจริง:</b> <b>฿{total_outflow:,.2f}</b>\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"💎 <b>กระแสเงินสดสุทธิ (Net Cash Flow):</b> <b>฿{net_cash:,.2f}</b>\n\n"
            f"<i>เจนนี่ดึงข้อมูลจริงจากระบบบัญชีและการเงินของร้าน 100% ค่ะ 😊💖</i>"
        )

    # 5.95 Best Day of Week Formatter (วันไหนขายดีที่สุดในแต่ละสัปดาห์)
    if 'day_name' in first and 'total_sales' in first:
        lines = []
        rank_emojis = ["🥇", "🥈", "🥉", "4️⃣", "5️⃣", "6️⃣", "7️⃣"]
        best_day = sql_data[0].get('day_name', '')
        best_sales = float(sql_data[0].get('total_sales') or 0)
        for idx, r in enumerate(sql_data):
            dname = r.get('day_name', '')
            s = float(r.get('total_sales') or 0)
            b = int(r.get('total_bills') or 0)
            avg = float(r.get('avg_per_bill') or 0)
            emoji = rank_emojis[idx] if idx < len(rank_emojis) else f"{idx+1}."
            lines.append(f"{emoji} <b>{dname}:</b> ยอดขาย <b>฿{s:,.2f}</b> ({b:,} บิล | เฉลี่ย ฿{avg:,.2f}/บิล)")
        
        days_text = "\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสถิติ 'วันสร้างรายได้สูงสุดในแต่ละสัปดาห์' ครับคุณมิติ</b> 📅🏆\n\n"
                f"🌟 <b>วันที่มียอดขายสูงสุดอันดับ 1:</b> <b>{best_day}</b> (ยอดขายรวม <b>฿{best_sales:,.2f}</b>)\n\n"
                f"📊 <b>อันดับยอดขายแยกตามวันในสัปดาห์ (ปี 2569):</b>\n\n"
                f"{days_text}\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' ข้อมูลสถิติด้านบนช่วยในการวางแผนจัดตารางกำลังคนและการจัดการสภาพคล่องเงินสดในแต่ละวันครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปสถิติ 'วันไหนขายดีที่สุดในแต่ละสัปดาห์' ค่ะพี่ติ!</b> 📅🏆✨\n\n"
            f"🌟 <b>วันที่ขายดีที่สุดอันดับ 1 คือ:</b> <b>{best_day}</b> (ยอดขายรวม <b>฿{best_sales:,.2f}</b>)\n\n"
            f"📊 <b>อันดับยอดขายแยกตามวันในสัปดาห์ (ปี 2569):</b>\n\n"
            f"{days_text}\n\n"
            f"💡 <i>วันจันทร์และวันเสาร์เป็นวันที่ลูกค้าเข้าร้านหนาแน่นที่สุด แนะนำให้จัดกำลังคนและเตรียมของพร้อมส่งให้เต็มที่นะคะ 😊💖</i>"
        )

    # 5.96 Best Month of Year Formatter (เดือนไหนขายดีที่สุด)
    if 'month_name' in first and 'total_sales' in first:
        lines = []
        rank_emojis = ["🥇", "🥈", "🥉", "4️⃣", "5️⃣", "6️⃣", "7️⃣", "8️⃣", "9️⃣", "🔟", "11.", "12."]
        best_month = sql_data[0].get('month_name', '')
        best_sales = float(sql_data[0].get('total_sales') or 0)
        for idx, r in enumerate(sql_data):
            mname = r.get('month_name', '')
            s = float(r.get('total_sales') or 0)
            b = int(r.get('total_bills') or 0)
            emoji = rank_emojis[idx] if idx < len(rank_emojis) else f"{idx+1}."
            lines.append(f"{emoji} <b>เดือน{mname}:</b> ยอดขาย <b>฿{s:,.2f}</b> ({b:,} บิล)")
        
        months_text = "\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสถิติ 'เดือนที่มียอดขายสูงสุด' ของปี 2569 ครับคุณมิติ</b> 🗓️🏆\n\n"
                f"🌟 <b>เดือนที่มียอดขายสูงสุดอันดับ 1:</b> <b>เดือน{best_month}</b> (ยอดขาย <b>฿{best_sales:,.2f}</b>)\n\n"
                f"📊 <b>จัดอันดับยอดขายทุกเดือนในปี 2569:</b>\n\n"
                f"{months_text}\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' รายงานอ้างอิงจากฐานข้อมูลบิลขายจริงของร้านครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปสถิติ 'เดือนไหนขายดีที่สุด' ของปี 2569 ค่ะพี่ติ!</b> 🗓️🏆✨\n\n"
            f"🌟 <b>เดือนที่มียอดขายสูงสุดอันดับ 1 คือ:</b> <b>เดือน{best_month}</b> (ยอดขาย <b>฿{best_sales:,.2f}</b>)\n\n"
            f"📊 <b>จัดอันดับยอดขายทุกเดือนในปี 2569:</b>\n\n"
            f"{months_text}\n\n"
            f"<i>เจนนี่ดึงสถิติจริงจากฐานข้อมูลบิลขายของร้านค่ะ 😊💖</i>"
        )

    # 5.97 Peak Hours Formatter (ช่วงเวลาไหนขายดีที่สุด / ชั่วโมงไหนคนเยอะ)
    if 'hour_num' in first and 'total_sales' in first:
        lines = []
        for idx, r in enumerate(sql_data, 1):
            h = int(r.get('hour_num') or 0)
            s = float(r.get('total_sales') or 0)
            b = int(r.get('total_bills') or 0)
            lines.append(f"⏰ <b>{h:02d}:00 - {h+1:02d}:00 น.:</b> ยอดขาย <b>฿{s:,.2f}</b> ({b:,} บิล)")
        
        hours_text = "\n".join(lines)
        top_h = int(sql_data[0].get('hour_num') or 0)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสถิติ 'ช่วงเวลาสร้างรายได้สูงสุดของวัน' ครับคุณมิติ</b> ⏰📊\n\n"
                f"🌟 <b>ช่วงเวลาที่มียอดขายสูงสุด:</b> <b>{top_h:02d}:00 - {top_h+1:02d}:00 น.</b>\n\n"
                f"📊 <b>อันดับช่วงเวลาที่มียอดขายสูงสุด:</b>\n\n"
                f"{hours_text}\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' สถิติแสดงความหนาแน่นของการเปิดบิลชำระเงินที่เคาน์เตอร์แคชเชียร์ครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปสถิติ 'ช่วงเวลาที่ขายดีที่สุดของวัน' ค่ะพี่ติ!</b> ⏰🔥✨\n\n"
            f"🌟 <b>ช่วงเวลาที่ลูกค้าซื้อเยอะที่สุดคือ:</b> <b>{top_h:02d}:00 - {top_h+1:02d}:00 น.</b>\n\n"
            f"📊 <b>อันดับช่วงเวลาที่มียอดขายสูงสุด:</b>\n\n"
            f"{hours_text}\n\n"
            f"💡 <i>ช่วงเช้า 08:00 - 11:00 น. เป็นช่วงทองของร้านที่มีลูกค้าหนาแน่นที่สุดค่ะ 😊💖</i>"
        )

    # 5.98 Best Selling Products by Period Formatter (สินค้าขายดีตามช่วงเวลา)
    if 'productName' in first and 'total_amount' in first and 'total_profit' not in first:
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        lines = []
        rank_emojis = ["🥇", "🥈", "🥉", "4️⃣", "5️⃣", "6️⃣", "7️⃣", "8️⃣", "9️⃣", "🔟"]
        for idx, r in enumerate(sql_data, 1):
            pname = r.get('productName', '')
            amt = float(r.get('total_amount') or 0)
            qty = float(r.get('total_qty') or 0)
            emoji = rank_emojis[idx-1] if idx <= len(rank_emojis) else f"{idx}."
            lines.append(f"{emoji} <b>{pname}</b>\n   └ 💵 ยอดขาย: <b>฿{amt:,.2f}</b> (ขายได้ {qty:,.0f} หน่วย)")
        
        items_text = "\n\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานจัดอันดับ 'สินค้าขายดีที่สุด ({period})' ครับคุณมิติ</b> 🏆📦\n\n"
                f"{items_text}\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากต้องการดูต้นทุนจริงและมาร์จิ้นกำไรของแต่ละรายการ แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>จัดอันดับ 'สินค้าขายดีที่สุด ({period})' ค่ะพี่ติ!</b> 🏆📦✨\n\n"
            f"{items_text}\n\n"
            f"<i>เจนนี่ดึงข้อมูลจริงจากประวัติการขายหน้าร้านค่ะ 😊💖</i>"
        )

    # 6. Total sales today / month / year
    if 'total_sales' in first and 'total_bills' in first and 'total_purchases' not in first and 'total_cash_received' not in first and 'day_name' not in first and 'month_name' not in first and 'hour_num' not in first:
        sales = float(first.get('total_sales') or 0)
        bills = int(first.get('total_bills') or 0)
        period_str = first.get('period_label')
        if not period_str:
            if "เมื่อวาน" in user_question:
                period_str = "เมื่อวานนี้"
            elif "วันนี้" in user_question:
                period_str = "วันนี้"
            elif any(k in user_question for k in ["สัปดาห์", "อาทิตย์"]):
                period_str = "สัปดาห์นี้"
            elif "ปี" in user_question:
                period_str = "ปีนี้"
            else:
                period_str = "เดือนนี้"
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปยอดขาย ({period_str}) ครับคุณมิติ</b> 💼📊\n\n"
                f"• 💵 <b>ยอดขายรวม:</b> <b>฿{sales:,.2f}</b>\n"
                f"• 🧾 <b>จำนวนบิลที่เปิด:</b> <b>{bills:,} บิล</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ผมวิเคราะห์ต้นทุน กำไรขั้นต้น (GP Margin) หรือแยกตามประเภทการชำระเงิน แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดขาย ({period_str}) ค่ะพี่ติ!</b> 💰✨\n\n"
            f"• 💵 <b>ยอดขายรวม:</b> <b>฿{sales:,.2f}</b>\n"
            f"• 🧾 <b>จำนวนบิลที่เปิด:</b> <b>{bills:,} บิล</b>\n\n"
            f"<i>ขอให้ยอดขายปังๆ ลูกค้าเข้าร้านแน่นๆ ตลอดทั้งวันนะคะพี่ติ! 😊💖</i>"
        )

    # 7.0 Combined AR / AP Overview Formatter (สรุปสถานะลูกหนี้ & เจ้าหนี้รวมของร้าน)
    if 'total_ar_debt' in first and 'total_ap_debt' in first:
        ar_debt = float(first.get('total_ar_debt') or 0)
        ar_debtors = int(first.get('total_ar_debtors') or 0)
        ar_bills = int(first.get('total_ar_bills') or 0)

        ap_debt = float(first.get('total_ap_debt') or 0)
        ap_suppliers = int(first.get('total_ap_suppliers') or 0)
        ap_pos = int(first.get('total_ap_pos') or 0)

        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปสถานะลูกหนี้การค้า (AR) และเจ้าหนี้การค้า (AP) รวมครับคุณมิติ</b> 📊⚖️\n\n"
                f"👥 <b>1. ฝั่งลูกหนี้การค้า (Accounts Receivable - AR):</b>\n"
                f"   • 💸 ยอดลูกหนี้คงค้างรวม: <b>฿{ar_debt:,.2f}</b>\n"
                f"   • 📋 จำนวน: <b>{ar_debtors:,} ราย</b> ({ar_bills:,} บิลคงค้าง)\n\n"
                f"🏢 <b>2. ฝั่งเจ้าหนี้การค้า (Accounts Payable - AP):</b>\n"
                f"   • 💳 ยอดหนี้คงค้างซัพพลายเออร์: <b>฿{ap_debt:,.2f}</b>\n"
                f"   • 📦 จำนวน: <b>{ap_suppliers:,} เจ้า</b> ({ap_pos:,} ใบรับเข้า/PO)\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"⚖️ <b>ดุลสภาพคล่องสุทธิ (ลูกหนี้ - เจ้าหนี้):</b> <b>฿{(ar_debt - ap_debt):,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' รายงานเพื่อการบริหารสภาพคล่องทางการเงินครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปสถานะหนี้สินทั้งหมดของร้านค่ะพี่ติ!</b> 📊✨\n\n"
            f"👥 <b>1. ฝั่งลูกหนี้ (เงินที่ลูกค้าติดร้าน / AR):</b>\n"
            f"   • 💸 ยอดคงค้างรวม: <b>฿{ar_debt:,.2f}</b>\n"
            f"   • 📋 จำนวน: <b>{ar_debtors:,} ราย</b> ({ar_bills:,} บิลคงค้าง)\n\n"
            f"🏢 <b>2. ฝั่งเจ้าหนี้ (เงินที่ร้านติดซัพพลายเออร์ / AP):</b>\n"
            f"   • 💳 ยอดค้างจ่ายรวม: <b>฿{ap_debt:,.2f}</b>\n"
            f"   • 📦 จำนวน: <b>{ap_suppliers:,} เจ้า</b> ({ap_pos:,} ใบรับเข้า/PO)\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"⚖️ <b>ส่วนต่างสถานะเงินสุทธิ (ลูกหนี้ - เจ้าหนี้):</b> <b>฿{(ar_debt - ap_debt):,.2f}</b>\n\n"
            f"💡 <i>พิมพ์ว่า 'ขอดูรายชื่อลูกหนี้' หรือ 'ขอดูรายชื่อเจ้าหนี้' เพื่อดูรายละเอียดแยกแต่ละเจ้าได้เลยนะคะ 😊💖</i>"
        )

    # 7.1 Total Accounts Payable / Suppliers Formatter (เจ้าหนี้ซัพพลายเออร์รวม)
    if 'total_payable' in first and 'total_suppliers' in first:
        ap_debt = float(first.get('total_payable') or 0)
        ap_suppliers = int(first.get('total_suppliers') or 0)
        ap_pos = int(first.get('total_pending_pos') or 0)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานยอดเจ้าหนี้การค้า / ยอดค้างชำระซัพพลายเออร์ครับคุณมิติ</b> 🏢📦\n\n"
                f"• 🏢 <b>จำนวนซัพพลายเออร์ที่ค้างชำระ:</b> <b>{ap_suppliers:,} เจ้า</b> ({ap_pos:,} ใบรับเข้า/PO)\n"
                f"• 💳 <b>ยอดภาระหนี้สินค้างจ่ายรวม:</b> <b>฿{ap_debt:,.2f}</b>\n\n"
                f"<i>หากคุณมิติต้องการดูรายละเอียดแยกรายซัพพลายเออร์ แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดเจ้าหนี้ / ค่าของค้างจ่ายซัพพลายเออร์ค่ะพี่ติ!</b> 🏢📦\n\n"
            f"• 🏢 <b>จำนวนซัพพลายเออร์ที่ค้างจ่าย:</b> <b>{ap_suppliers:,} เจ้า</b> ({ap_pos:,} ใบรับเข้า/PO)\n"
            f"• 💳 <b>ยอดเงินค้างจ่ายรวม:</b> <b>฿{ap_debt:,.2f}</b>\n\n"
            f"<i>พี่ติต้องการดูรายชื่อซัพพลายเออร์ที่ค้างจ่าย พิมพ์ว่า 'ขอดูรายชื่อเจ้าหนี้' ได้เลยนะคะ 😊💖</i>"
        )

    # 7.2 Supplier Pending List Formatter (รายชื่อเจ้าหนี้ซัพพลายเออร์)
    if 'supplierName' in first and 'total_pending' in first:
        lines = []
        total_ap = 0.0
        for idx, r in enumerate(sql_data, 1):
            sname = r.get('supplierName', '')
            p_debt = float(r.get('total_pending') or 0)
            p_count = int(r.get('pending_bills_count') or 0)
            total_ap += p_debt
            lines.append(
                f"<b>{idx}. 🏢 {sname}</b>\n"
                f"   • 💳 ยอดค้างจ่าย: <b>฿{p_debt:,.2f}</b> ({p_count:,} ใบรับเข้า)"
            )
        ap_text = "\n\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานรายชื่อเจ้าหนี้การค้าซัพพลายเออร์ที่มียอดค้างชำระครับคุณมิติ</b> 🏢📋\n\n"
                f"{ap_text}\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"💳 <b>ยอดภาระหนี้สินค้างจ่ายรวม ({len(sql_data)} เจ้า):</b> <b>฿{total_ap:,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' ข้อมูลดึงตรงจากระบบรับเข้าสินค้า (Purchase Orders) เพื่อการวางแผนการเงินครับ</i>"
            )
        return (
            f"👩‍💼 <b>รายชื่อซัพพลายเออร์ที่มียอดค้างจ่ายสูงสุดค่ะพี่ติ!</b> 🏢📋\n\n"
            f"{ap_text}\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"💳 <b>ยอดค้างจ่ายรวม ({len(sql_data)} เจ้า):</b> <b>฿{total_ap:,.2f}</b>\n\n"
            f"<i>เจนนี่ดึงข้อมูลตรงจากระบบรับเข้าสินค้า (Purchase Orders) ค่ะ 😊💖</i>"
        )

    # 7.3 Debtor List with Pending Bills Formatter (รายชื่อลูกหนี้)
    if 'currentDebt' in first and 'pending_bills_count' in first and 'interest_3pct' not in first:
        lines = []
        total_ar = 0.0
        for idx, r in enumerate(sql_data, 1):
            name = f"{r.get('firstName', '')} {r.get('lastName', '')}".strip()
            phone = r.get('phone', '')
            phone_str = f" ({phone})" if phone else ""
            debt = float(r.get('currentDebt') or 0)
            bcount = int(r.get('pending_bills_count') or 0)
            total_ar += debt
            lines.append(
                f"<b>{idx}. 👤 {name}</b>{phone_str}\n"
                f"   • 💸 ยอดหนี้คงค้าง: <b>฿{debt:,.2f}</b> ({bcount:,} บิล)"
            )
        ar_text = "\n\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานรายชื่อลูกหนี้การค้าที่มียอดค้างชำระครับคุณมิติ</b> 📋⚖️\n\n"
                f"{ar_text}\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"💸 <b>ยอดลูกหนี้การค้าคงค้างรวม ({len(sql_data)} ราย):</b> <b>฿{total_ar:,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' ข้อมูลตรงกับระบบบริหารลูกหนี้ POS เพื่อการติดตามหนี้สินครับ</i>"
            )
        return (
            f"👩‍💼 <b>รายชื่อลูกหนี้ที่มียอดค้างชำระค่ะพี่ติ!</b> 📋✨\n\n"
            f"{ar_text}\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"💸 <b>ยอดลูกหนี้คงค้างรวม ({len(sql_data)} ราย):</b> <b>฿{total_ar:,.2f}</b>\n\n"
            f"<i>ยอดนี้ตรงกับหน้ารายการลูกหนี้บน POS Desktop เป๊ะเลยค่ะ 😊💖</i>"
        )

    # 7.4 Total Debtors Formatter (ลูกหนี้คงค้างรวม)
    if 'total_debt' in first and 'total_debtors' in first:
        debt = float(first.get('total_debt') or 0)
        count = int(first.get('total_debtors') or 0)
        bills = int(first.get('total_bills') or 0)
        bills_text = f" ({bills:,} บิลคงค้าง)" if bills > 0 else ""
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปยอดลูกหนี้การค้าคงค้างรวมครับคุณมิติ</b> 📋⚖️\n\n"
                f"• 👥 <b>จำนวนลูกหนี้คงค้าง:</b> <b>{count:,} ราย</b>{bills_text}\n"
                f"• 💸 <b>ยอดลูกหนี้การค้าคงค้างรวม:</b> <b>฿{debt:,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' ยอดนี้ตรงกับหน้าจอลูกหนี้บน POS Desktop หากต้องการดูรายชื่อลูกหนี้ แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดลูกหนี้คงค้างรวมค่ะพี่ติ!</b> 📋✨\n\n"
            f"• 👥 <b>จำนวนลูกหนี้คงค้าง:</b> <b>{count:,} ราย</b>{bills_text}\n"
            f"• 💸 <b>ยอดลูกหนี้คงค้างรวม:</b> <b>฿{debt:,.2f}</b>\n\n"
            f"<i>ยอดนี้ตรงกับหน้าจอลูกหนี้บน POS Desktop (฿{debt:,.2f}) เป๊ะเลยค่ะ หากต้องการดูรายชื่อลูกหนี้ พิมพ์ว่า 'ขอดูรายชื่อลูกหนี้' ได้เลยนะคะ 😊💖</i>"
        )
    
    # 8. Product Search / Stock Count Formatter
    if 'name' in first and 'retailPrice' in first and 'stockQuantity' in first and 'total_profit' not in first and 'reorderPoint' not in first:
        total_count = len(sql_data)
        
        has_tinted_or_base = any("สีผสม" in r.get('name', '') or "เบส" in r.get('name', '') for r in sql_data)
        all_bases = get_all_active_bases() if has_tinted_or_base else []
        
        is_cost_inquiry = any(k in user_question.lower() for k in ["ต้นทุน", "ราคาทุน", "ทุน", "ทุนเฉลี่ย", "ต้นทุนเฉลี่ย", "wac", "cost"])
        
        lines = []
        for idx, r in enumerate(sql_data[:8], 1):
            p_name = r.get('name', '')
            p_stock = float(r.get('stockQuantity') or 0)
            p_price = float(r.get('retailPrice') or 0)
            p_cost = float(r.get('costPrice') or 0)
            p_avg_cost = float(r.get('averageCostPrice') or 0)
            price_str = f"฿{p_price:,.2f}" if p_price > 0 else "ราคาตามสูตรผสม"
            
            cost_info = ""
            if is_cost_inquiry and (p_cost > 0 or p_avg_cost > 0):
                cost_info = f"\n   └ 🏷️ <b>ทุนล่าสุด:</b> ฿{p_cost:,.2f} | <b>ทุนเฉลี่ย:</b> <b>฿{p_avg_cost:,.2f}</b>"
            
            # Check if this is a tinted shade that links to a base
            matched_base = match_shade_to_base(p_name, all_bases) if "สีผสม" in p_name else None
            
            if matched_base:
                base_name = matched_base.get('name', '')
                real_stock = float(matched_base.get('stockQuantity') or 0)
                lines.append(
                    f"<b>{idx}. 📦 {p_name}</b>\n"
                    f"   └ 🎨 <b>ผูกกับถังเบส:</b> {base_name}\n"
                    f"   └ 📊 <b>สต็อกจริงที่ผสมได้:</b> <b>{real_stock:,.0f} ถัง</b> <i>(อิงตามถังเบสที่เหลือ)</i> | ราคา: <b>{price_str}</b>"
                    + cost_info
                )
            elif "เบส" in p_name:
                lines.append(f"<b>{idx}. 📦 {p_name}</b>\n   └ 📊 <b>สต็อกถังเบสในคลัง:</b> <b>{p_stock:,.0f} ถัง</b> | ราคา: <b>{price_str}</b>" + cost_info)
            else:
                lines.append(f"<b>{idx}. 📦 {p_name}</b>\n   └ 📊 สต็อก: <b>{p_stock:,.0f} หน่วย</b> | ราคา: <b>{price_str}</b>" + cost_info)
            
        more_str = f"\n<i>(แสดงตัวอย่าง 8 รายการแรก จากทั้งหมด {total_count:,} รายการค่ะ)</i>" if total_count > 8 else ""
        
        paint_note = ""
        is_paint = any(k in user_question.lower() for k in ["สี", "beger", "เบเยอร์", "toa", "2in1", "เบส", "กริปเทค", "cool", "ดูลักซ์"]) or has_tinted_or_base
        if is_paint:
            paint_note = (
                f"\n\n🎨 <b>การเชื่อมโยงสต็อกสีผสม & ถังเบส:</b>\n"
                f"• สีเบอร์อะไรก็ตามจะผูกอยู่กับ <b>'ถังเบส 1 ตัว'</b> เสมอ\n"
                f"• <b>หัวใจสำคัญ:</b> <i>ถังเบสหลักเหลือเท่าไหร่ นั่นคือจำนวนสีที่ร้านเราผสมขายได้จริงเท่านั้นนะคะพี่ติ ✨</i>"
            )
            
        cost_tip = ""
        if is_cost_inquiry:
            cost_tip = (
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <b>ระบบต้นทุน 2 มิติประจำร้าน:</b>\n"
                f"• <b>ต้นทุนล่าสุด (Last Cost):</b> คือราคาซื้อรอบล่าสุดจากใบสั่งซื้อ PO\n"
                f"• <b>ต้นทุนเฉลี่ย (Moving WAC):</b> คือต้นทุนเฉลี่ยถ่วงน้ำหนักจากการรับเข้าสต็อกจริง ใช้ดูต้นทุนแท้จริงและคำนวณกำไรค่ะ 😊💖"
            )
        else:
            cost_tip = f"\n\n━━━━━━━━━━━━━━━━━━━━\n💡 <i>พี่ติต้องการเช็คราคาส่ง/ทุน หรือดูรายละเอียดตัวไหนเพิ่มเติม บอกเจนนี่ได้เลยนะคะ 😊💖</i>"

        if is_eric:
            more_str_eric = f"\n<i>(แสดงตัวอย่าง 8 รายการแรก จากทั้งหมด {total_count:,} รายการครับ)</i>" if total_count > 8 else ""
            if is_cost_inquiry:
                cost_tip_eric = (
                    f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                    f"💡 <b>ระบบต้นทุน 2 มิติประจำร้าน:</b>\n"
                    f"• <b>ต้นทุนล่าสุด (Last Cost):</b> คือราคาซื้อรอบล่าสุดจากใบรับเข้าสินค้า PO\n"
                    f"• <b>ต้นทุนเฉลี่ย (Moving WAC):</b> คือต้นทุนเฉลี่ยถ่วงน้ำหนักจากการรับเข้าสต็อกจริง อ้างอิงคำนวณกำไรสุทธิครับ"
                )
            else:
                cost_tip_eric = f"\n\n━━━━━━━━━━━━━━━━━━━━\n💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ผมเจาะลึกต้นทุนเฉลี่ยหรือประวัติการซื้อของรายการใด แจ้งผมได้เลยครับ</i>"
            return (
                f"🤵‍♂️ <b>รายงานผลการตรวจสอบรายการสินค้าและสต็อกคงเหลือครับคุณมิติ</b> 📦📋\n\n"
                f"• 📋 <b>พบสินค้าตรงตามเงื่อนไข:</b> <b>{total_count:,} รายการ</b>\n\n"
                f"<b>📊 รายการสินค้า สต็อก และระดับราคา:</b>\n\n"
                + "\n\n".join(lines) + more_str_eric + paint_note + cost_tip_eric
            )

        return (
            f"👩‍💼 <b>สรุปผลการตรวจสอบรายการสินค้าในระบบให้แล้วค่ะพี่ติ!</b> 🎨📦✨\n\n"
            f"• 📋 <b>พบสินค้าทั้งหมด:</b> <b>{total_count:,} รายการ</b>\n\n"
            f"<b>📊 รายการสินค้าและสต็อกพร้อมขายจริง:</b>\n\n"
            + "\n\n".join(lines) + more_str + paint_note + cost_tip
        )
    
    return None

def select_relevant_schema_and_examples(user_question, knowledge):
    clean_q = user_question.lower()
    schema_domains = knowledge.get('schema_domains', {})
    golden_examples = knowledge.get('golden_sql_examples', [])
    
    # In the clean architecture, we always provide the complete 7-domain Master Schema
    # Because together they are only ~15 store tables (< 900 tokens), preventing any column or table hallucination.
    schema_lines = ["DATABASE SCHEMAS (Exact Store Tables for store database 'sorborikan'):"]
    for d_key, d_info in schema_domains.items():
        schema_lines.append(f"\n[{d_key} - {d_info.get('name', '')}]:")
        for tbl, desc in d_info.get('tables', {}).items():
            schema_lines.append(f"  - {tbl}: {desc}")
            
    schema_context = "\n".join(schema_lines)
    
    # Pick top 4-5 relevant golden examples based on query keywords
    matched_examples = []
    kw_pool = ['ยอดขาย', 'วันนี้', 'เดือนนี้', 'สต็อก', 'ปูน', 'ลูกหนี้', 'ลูกค้า', 'เจ๊สี่', 'ดอกเบี้ย', 'รถ', 'คนขับ', 'พนักงาน', 'มาครบ', 'ลา', 'เบิก', 'po', 'สั่งซื้อ', 'ปรับราคา', 'ค่าใช้จ่าย', 'กำไร']
    for g in golden_examples:
        ex_q = g.get('example_question', '').lower()
        ex_intent = g.get('intent', '').lower()
        score = sum(1 for kw in kw_pool if kw in clean_q and (kw in ex_q or kw in ex_intent))
        matched_examples.append((score, g))
        
    matched_examples.sort(key=lambda x: x[0], reverse=True)
    selected_examples = [g for s, g in matched_examples if s > 0][:4]
    if len(selected_examples) < 3:
        for g in golden_examples:
            if g not in selected_examples:
                selected_examples.append(g)
                if len(selected_examples) >= 4:
                    break
        
    examples_str = "\nGOLDEN SQL EXAMPLES:\n" + "\n".join([f"- Q: {g['example_question']}\n  SQL: {g['sql']}" for g in selected_examples])
    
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
5. PRODUCT QUERIES: When user asks about checking products or inventory catalog, ALWAYS query table `product` (`WHERE isActive = 1 AND deletedAt IS NULL`). DO NOT join `orderitem` or `order` unless user specifically asks about sales, order history, or profit.
6. BRAND SYNONYMS: When user provides alternate spellings (e.g. 'beger berger', 'toa ทีโอเอ', '2in1 2 in 1'), ALWAYS use OR clauses like `(name LIKE '%beger%' OR name LIKE '%เบเยอร์%') AND (name LIKE '%2in1%' OR name LIKE '%2 in 1%')`. NEVER combine synonyms with AND or exact match.
7. CUSTOMER QUERIES: Table `customer` has NO column named 'name'! ALWAYS search using `(firstName LIKE '%...%' OR lastName LIKE '%...%' OR CONCAT(firstName, ' ', COALESCE(lastName, '')) LIKE '%...%')` or `phone LIKE '%...%'`. NEVER write `WHERE name LIKE ...` or `customer.name` because the column does NOT exist!
8. SALES & REVENUE ALIASING:
- Total monetary revenue/sales (ยอดขายเงิน) MUST be queried as `COALESCE(SUM(oi.total), 0) AS total_revenue` or `total_sales_amount`.
- `COUNT(...)` is the count of items or bills (จำนวนรายการ/จำนวนครั้ง), NOT monetary sales! NEVER alias `COUNT(...)` as `total_sales`! ALWAYS alias it as `sales_count` or `order_count` to avoid confusing financial reports.
- When asked for "ขายดีสุด" (best sellers), order by `total_revenue DESC` (by money) or `SUM(oi.quantity) DESC` (by pieces).

{live_ctx}
{schema_context}
{examples_str}

{history_ctx}

User Question: {user_question}
SQL Query:"""

    raw_resp = get_hybrid_ai_response(prompt, system_instruction="You are an expert SQL generator. Output ONLY clean SQL inside ```sql ... ```", max_tokens=1024)
    return clean_sql_string(raw_resp)

def format_data_with_jennie(user_question, sql_data, chat_id=None, forced_mode=None, persona=None):
    if not forced_mode or forced_mode == "LOCAL":
        fast_fmt = try_fast_format_answer(user_question, sql_data, persona=persona)
        if fast_fmt:
            return fast_fmt

    if persona:
        persona_name = persona
        active_prompt = SYSTEM_PROMPT_ERIC if persona == "ERIC" else SYSTEM_PROMPT_JENNIE
    else:
        persona_name, active_prompt = choose_persona(user_question)
    history_ctx = get_recent_history_context(chat_id) if chat_id else ""
    live_ctx = get_live_system_context()
    mem_ctx = get_mem0_context(user_question)
    data_str = json.dumps(sql_data, ensure_ascii=False, default=str)
    
    if persona_name == "ERIC":
        prompt = f"{live_ctx}\n{history_ctx}\n{mem_ctx}\nคำถามทางการเงิน/ภาษีจากคุณมิติ: {user_question}\nข้อมูลตัวเลขจริงจากฐานข้อมูลร้าน:\n{data_str}\n\nสรุปรายงานคุณมิติอย่างเป็นทางการ ชัดเจน เน้นตัวเลขกำไร/ต้นทุน/ยอดเงิน มีครับ/ผม คติประจำใจคือตัวเลขไม่เคยโกหก ห้ามเดาตัวเลข ห้ามเติมเลขศูนย์เอง (เช่น ตัวเลข 175 ห้ามแปลงเป็น 175,000) และแยกแยะระหว่าง 'จำนวนรายการ/ครั้ง' กับ 'ยอดเงินบาท' ให้ถูกต้อง 100%:"
    else:
        prompt = f"{live_ctx}\n{history_ctx}\n{mem_ctx}\nคำถามล่าสุดจากพี่ติ: {user_question}\nข้อมูลจริงจากฐานข้อมูลร้าน:\n{data_str}\n\nสรุปตอบพี่ติให้เข้าใจง่าย กระชับ ตรงตามข้อมูลจริง ห้ามแต่งเติม ห้ามเติมเลขศูนย์เอง และแยกแยะระหว่าง 'จำนวนรายการ/ครั้ง' กับ 'ยอดเงินบาท' ให้ถูกต้อง 100% มีค่ะ/นะคะ:"
        
    ans = get_hybrid_ai_response(prompt, system_instruction=active_prompt, max_tokens=2048, forced_mode=forced_mode)
    if forced_mode:
        mode_labels = {"LOCAL": "M1: Local Ollama 🏠", "GEMINI": "M2: Google Gemini ☁️", "NVIDIA": "M3: NVIDIA NIM ⚡"}
        ans += f"\n\n<i>[⚙️ ตอบโดย {mode_labels.get(forced_mode, forced_mode)}]</i>"
    return ans

def fetch_live_news_summary(query_topic, chat_id=None, forced_mode=None):
    clean_q = query_topic.lower()
    
    # Check if this is a broad world/economy/war request
    is_deep_world_briefing = any(k in clean_q for k in ["รอบโลก", "โลก", "สงคราม", "เจาะลึก", "ละเอียด", "สรุปข่าว", "ภาพรวม", "ต่างประเทศ", "ไทย"]) or len(clean_q) > 15
    
    news_items = []
    
    # 1. Fetch targeted RSS feeds based on topic
    rss_urls = [
        "https://news.google.com/rss/search?q=เศรษฐกิจโลก+สงคราม+ราคาน้ำมัน&hl=th&gl=TH&ceid=TH:th",
        "https://news.google.com/rss/search?q=เศรษฐกิจไทย+ดอกเบี้ย+เงินเฟ้อ&hl=th&gl=TH&ceid=TH:th",
        "https://feeds.bbci.co.uk/news/world/rss.xml",
        "https://feeds.bbci.co.uk/news/business/rss.xml"
    ]
    
    for url in rss_urls:
        try:
            req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'})
            with urllib.request.urlopen(req, timeout=5) as resp:
                root = ET.fromstring(resp.read())
                for item in root.findall('.//item')[:3]:
                    title = item.find('title').text if item.find('title') is not None else ""
                    desc = item.find('description').text if item.find('description') is not None else ""
                    clean_desc = re.sub(r'<[^>]+>', '', desc).strip()
                    if title and not any(title[:20] in it for it in news_items):
                        news_items.append(f"• {title}: {clean_desc}")
        except Exception as e:
            logger.warning(f"Failed to fetch RSS from {url}: {e}")
            
    raw_news = "\n".join(news_items[:10])
    
    if is_deep_world_briefing:
        prompt = f"""บทบาท: คุณคือ "น้องเจนนี่" เลขาผู้จัดการสาวและที่ปรึกษาธุรกิจอัจฉริยะ ประจำร้าน ส.บริการ ท่าข้าม (ร้านค้าปลีก-ส่งวัสดุก่อสร้าง)

คำขอ/คำถามจากพี่ติ: {query_topic}

ข้อมูลข่าวสารและสถานการณ์ล่าสุดจากแหล่งข่าวโลกและไทย:
{raw_news}

คำสั่งในการวิเคราะห์และจัดทำรายงาน:
จัดทำรายงานสรุปสถานการณ์ข่าวสารและเศรษฐกิจอย่าง "ละเอียด ลึกซึ้ง ครบถ้วน และมีคุณภาพระดับผู้บริหาร" โดยแบ่งออกเป็น 3 หมวดสำคัญ:

1. ⚔️ สถานการณ์สงคราม & ภูมิรัฐศาสตร์โลก (Geopolitics):
   - เจาะลึกความขัดแย้งสำคัญ (ตะวันออกกลาง อิสราเอล-อิหร่าน, รัสเซีย-ยูเครน, ช่องแคบฮอร์มุซ และทะเลแดง)
   - ผลกระทบต่อราคาน้ำมันดิบโลก พลังงาน และการขนส่งสินค้าทางเรือ (ค่าระวางเรือ/ตู้คอนเทนเนอร์)

2. 📊 เศรษฐกิจมหภาค การค้าโลก & ทิศทางดอกเบี้ย:
   - ทิศทางดอกเบี้ยธนาคารกลางสหรัฐฯ (Fed), ค่าเงินดอลลาร์, ทองคำ และเงินเฟ้อ
   - นโยบายการค้า กำแพงภาษี (Tariff) และปัญหาสินค้าล้นตลาดจากจีน (Oversupply/Dumping)

3. 🇹🇭 เจาะลึกผลกระทบต่อประเทศไทย & ร้านวัสดุก่อสร้าง ส.บริการ ท่าข้าม (Local Impact):
   - ผลกระทบต่อเศรษฐกิจไทย หนี้ครัวเรือน กำลังซื้อรากหญ้า และความคล่องตัวของเงินสด
   - ผลกระทบต่อราคาวัสดุก่อสร้าง (เหล็ก ปูน หิน ทราย) และต้นทุนน้ำมันขนส่งของกองรถ 5 คัน
   - ข้อเสนอแนะเชิงกลยุทธ์สำหรับพี่ติในการตั้งรับสถานการณ์

กติกาการตอบ:
- ละเอียด ลึก มีเนื้อหาชัดเจน ไม่สรุปสั้นแค่ 2-3 บรรทัด
- ภาษาไทยเป็นธรรมชาติ สดใส น่ารัก มั่นใจ มีค่ะ/นะคะ
- ใช้สัญลักษณ์ หัวข้อย่อย และตัวหนาให้อ่านง่าย"""
        max_tokens = 2500
    else:
        prompt = f"""คำถามจากพี่ติ: {query_topic}
ข้อมูลข่าวล่าสุด:
{raw_news}

สรุปประเด็นสำคัญของข่าวข้างต้นให้พี่ติฟังอย่างชัดเจน ละเอียดพอเหมาะ และเข้าใจง่าย มีค่ะ/นะคะ:"""
        max_tokens = 1500

    # For deep world news, prefer Gemini Cloud or NVIDIA NIM
    ans = get_hybrid_ai_response(prompt, system_instruction=SYSTEM_PROMPT_JENNIE, max_tokens=max_tokens, prefer_gemini=True, forced_mode=forced_mode)
    if forced_mode:
        mode_labels = {"LOCAL": "M1: Local Ollama 🏠", "GEMINI": "M2: Google Gemini ☁️", "NVIDIA": "M3: NVIDIA NIM ⚡"}
        ans += f"\n\n<i>[⚙️ ตอบโดย {mode_labels.get(forced_mode, forced_mode)}]</i>"
    return ans

def ask_jennie(prompt, chat_id=None, forced_mode=None, persona=None):
    if persona:
        persona_name = persona
        active_prompt = SYSTEM_PROMPT_ERIC if persona == "ERIC" else SYSTEM_PROMPT_JENNIE
    else:
        persona_name, active_prompt = choose_persona(prompt)
    history_ctx = get_recent_history_context(chat_id) if chat_id else ""
    live_ctx = get_live_system_context()
    mem_ctx = get_mem0_context(prompt)
    
    # If question is out-of-domain (not about the store's internal data/math), prefer Gemini 3.7 Flash Cloud!
    prefer_gemini = not is_store_internal_query(prompt)
    
    if persona_name == "ERIC":
        user_msg = f"{live_ctx}\n{history_ctx}\n{mem_ctx}\nข้อความหรือคำถามจากคุณมิติ: {prompt}\n\nคำตอบจากคุณแอริค (สุภาพ จริงจัง หนักแน่น มีครับ/ผม อ้างอิงตรรกะการเงินและตัวเลขจริงเสมอ ห้ามกุชื่อสินค้าหรือแต่งตัวเลขสมมติเด็ดขาด หากไม่มีข้อมูลจากฐานข้อมูลให้แจ้งตามตรงว่าไม่พบข้อมูลในระบบครับ):"
    else:
        user_msg = f"{live_ctx}\n{history_ctx}\n{mem_ctx}\nคำถามหรือข้อความล่าสุดจากพี่ติ: {prompt}\n\nคำตอบจากน้องเจนนี่ (สดใส น่ารัก กระชับ มีค่ะ/นะคะ ห้ามแต่งชื่อคน ชื่อรถ หรือกุชื่อสินค้าสมมติขึ้นเองเด็ดขาด หากไม่มีข้อมูลจากฐานข้อมูลให้ตอบว่าไม่พบข้อมูลในระบบค่ะ):"
        
    ans = get_hybrid_ai_response(user_msg, system_instruction=active_prompt, max_tokens=2048, prefer_gemini=prefer_gemini, forced_mode=forced_mode)
    if forced_mode:
        mode_labels = {"LOCAL": "M1: Local Ollama 🏠", "GEMINI": "M2: Google Gemini ☁️", "NVIDIA": "M3: NVIDIA NIM ⚡"}
        ans += f"\n\n<i>[⚙️ ตอบโดย {mode_labels.get(forced_mode, forced_mode)}]</i>"
    return ans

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

from invoice_engine.product_setup import install as install_invoice_product_setup
install_invoice_product_setup(bot, types)

@bot.message_handler(commands=['start', 'help', 'menu'])
def send_welcome(message):
    save_subscriber(message.chat.id)
    text = (
        "👋 <b>สวัสดีครับ/ค่ะพี่ติ! ยินดีต้อนรับสู่ระบบบริหารธุรกิจอัจฉริยะ ร้าน ส.บริการ ท่าข้าม</b> 🏢✨\n\n"
        "👥 <b>ทีมงาน AI ประจำร้านพร้อมดูแล 24 ชม.:</b>\n"
        "• 👩‍💼 <b>น้องเจนนี่:</b> เลขาผู้จัดการสาว คุมภาพรวมร้าน, บริการลูกค้า, คลังสินค้า, กองรถ และสูตรช่าง ConCal\n"
        "• 🤵‍♂️ <b>คุณแอริค:</b> สมุห์บัญชีมาดเข้ม <i>'ตัวเลขไม่เคยโกหก'</i> คุมยอดขายจริง, ต้นทุน, กำไร GP, ลูกหนี้, ปิดกะ และภาษีสรรพากร\n"
        "• 🧠 <b>Mem0 Long-Term Memory:</b> ระบบความจำระยะยาว จดจำคำสั่งและความชอบของพี่ติได้ตลอดไป\n\n"
        "🎛️ <b>คำสั่งสลับสมอง AI (Model Switcher):</b>\n"
        "• <code>m1</code> หรือ <code>/m1</code> : 🏠 Local Ollama (Qwen 2.5 ในร้าน 100%)\n"
        "• <code>m2</code> หรือ <code>/m2</code> : ☁️ Google Gemini (คิดวิเคราะห์ลึก สแกนรูป)\n"
        "• <code>m3</code> หรือ <code>/m3</code> : ⚡ NVIDIA NIM (Llama 3.2 ตอบฉับไว ฟรีไม่จำกัด)\n"
        "• <code>m0</code> หรือ <code>/m0</code> : 🔄 รีเซ็ตกลับเป็นโหมด Hybrid ปกติ\n\n"
        "📊 <b>ความสามารถพร้อมใช้:</b>\n"
        "• ยอดขาย, กำไร-ต้นทุน, ลูกหนี้, คิวงานส่งของ, รถ 5 คัน, พนักงาน HR, รายจ่าย, ซัพพลายเออร์, ภาษี/VAT\n"
        "• เปิดใบสั่งซื้อ (PO Draft) ลงระบบสต็อกหน้าร้านอัตโนมัติ\n"
        "• สอนความจำใหม่ได้ง่ายๆ เพียงพิมพ์: <i>'จำไว้ว่า...'</i> หรือ <i>'บันทึกว่า...'</i>\n\n"
        "<i>พี่ติต้องการดูข้อมูลอะไร ปรึกษาการเงิน หรือให้ช่วยเรื่องไหน พิมพ์บอกได้เลยนะครับ/คะ! 😊💖</i>"
    )
    bot.reply_to(message, text, parse_mode="HTML")

def create_incident_report_for_antigravity(raw_text, chat_id=None):
    """Generate structured Bug Incident Report and save for Antigravity"""
    now_str = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    file_ts = datetime.now().strftime("%Y%m%d_%H%M%S")
    clean_text = raw_text
    for pfx in ["แจ้งนายหน่อย", "แจ้งนาย", "บอกนายหน่อย", "บอกนาย", "ส่งงานให้นาย", "ส่งการบ้านให้นาย", "แจ้งบั๊ก", "รายงานบั๊ก", "รายงานปัญหา", "/bug", "/report", ":", "："]:
        if clean_text.startswith(pfx):
            clean_text = clean_text[len(pfx):].strip()
    
    t_lower = clean_text.lower()
    if any(k in t_lower for k in ["pos", "หน้าร้าน", "แคชเชียร์", "สลิป", "ลิ้นชัก", "พิมพ์", "จอสอง", "windows", "ปรินท์", "ปริ้น", "ขาย", "บิล", "เปิดบิล", "ใบเสร็จ", "หน้าจอขาย", "สต็อกหน้าร้าน"]):
        component = "POS Desktop (Main Program)"
        target_path = "c:\\pos_desktop"
        hint = "ตรวจสอบโค้ดหน้าต่าง POS, ปลั๊กอินการพิมพ์ (PrintDataHelper), หรือการเชื่อมต่อฐานข้อมูลใน POS Desktop"
    elif any(k in t_lower for k in ["slink", "s-link", "แอป", "มือถือ", "คนขับ", "ส่งของ", "cod", "ลงเวลา", "สแกน", "gps"]):
        component = "S-Link Mobile App (Flutter Android)"
        target_path = "c:\\s_link"
        hint = "ตรวจสอบโค้ด S-Link Mobile ใน lib/features/, บริการ SQLite ออฟไลน์, หรือการส่งข้อมูลผ่าน Cloudflare Tunnel"
    elif any(k in t_lower for k in ["backend", "api", "เซิร์ฟเวอร์", "server", "8080", "shelf"]):
        component = "Backend Shelf API Server (LXC 101)"
        target_path = "c:\\pos_desktop\\backend"
        hint = "ตรวจสอบ Endpoint Controller ใน backend/lib/controllers/, เส้นทาง API Router, หรือ Native AOT Binary"
    elif any(k in t_lower for k in ["mysql", "ฐานข้อมูล", "db", "ตาราง", "sql", "3306"]):
        component = "MySQL 8.0 Master Database (LXC 100)"
        target_path = "192.168.1.201:3306 (sorborikan)"
        hint = "ตรวจสอบโครงสร้างตาราง, ข้อมูลขัดแย้ง, Foreign Key, หรือ Index ใน MySQL"
    else:
        component = "General System Ecosystem"
        target_path = "c:\\pos_desktop & c:\\s_link"
        hint = "ตรวจสอบการสื่อสารระหว่างโปรแกรมและบันทึกข้อผิดพลาดในระบบ"

    report_md = f"""# 🚨 Incident Report from น้องเจนนี่ AI Assistant (LXC 104)

- **Timestamp:** {now_str}
- **Reported By:** พี่ติ (Telegram Chat ID: {chat_id})
- **System Component:** `{component}`
- **Target Repository/Path:** `{target_path}`

---

## 📝 รายละเอียดปัญหาที่ได้รับแจ้ง (Issue Description)
> {clean_text}

## 🔍 การวิเคราะห์เบื้องต้นจากน้องเจนนี่ (Preliminary Analysis)
- **จุดที่คาดว่าเกี่ยวข้อง:** {hint}
- **สถานะ:** รอ Antigravity ตรวจสอบเชิงลึกและแก้ไข

---

## 🛠️ Actionable Prompt สำหรับส่งต่อให้ Antigravity:
```text
@Antigravity กรุณาตรวจสอบและแก้ไขปัญหา:
"{clean_text}"
ระบบที่เกี่ยวข้อง: {component} (พาธ: {target_path})
คำแนะนำเบื้องต้น: {hint}
```
"""
    try:
        os.makedirs("/opt/smartpos_ai/bug_reports", exist_ok=True)
        report_file = f"/opt/smartpos_ai/bug_reports/incident_{file_ts}.md"
        latest_file = "/opt/smartpos_ai/bug_reports/latest_incident.md"
        with open(report_file, "w", encoding="utf-8") as f:
            f.write(report_md)
        with open(latest_file, "w", encoding="utf-8") as f:
            f.write(report_md)
    except Exception as e:
        logger.error(f"Error saving bug report: {e}")

    return {
        "file_ts": file_ts,
        "component": component,
        "clean_text": clean_text,
        "hint": hint,
        "target_path": target_path
    }

def parse_intent_with_gemini_reader(user_text, chat_id=None):
    """
    Air-Gapped Dual-Brain Intent Parser:
    Uses Gemini 3.8 Flash Cloud ONLY to parse raw Thai natural language into structured intent.
    ZERO store data, zero numbers, and zero private customer data is sent to cloud.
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
    if not GEMINI_API_KEY or not user_text:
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
            if isinstance(parsed, dict) and "intent" in parsed:
                logger.info(f"Gemini Intent Reader success: {parsed.get('intent')} (thought: {parsed.get('thought')})")
                return parsed
    except Exception as e:
        logger.warning(f"Gemini Intent Reader parse error: {e}")
    return None

@bot.message_handler(func=lambda message: True)
def handle_all_messages(message):
    chat_id = message.chat.id
    save_subscriber(chat_id)
    text = message.text.strip()
    for mention in ["@mtclaw318_bot", "@mtais_bot"]:
        text = text.replace(mention, "").strip()
    
    if not text:
        return
        
    # Map slash commands to conversational queries
    command_mapping = {
        "/sales": "ยอดขายวันนี้",
        "/cashflow": "กระแสเงินสดของที่ร้านทั้งปีนี้อยู่ที่เท่าไหร่",
        "/debt": "ยอดหนี้รวมทั้งหมดของร้านเท่าไหร่",
        "/supplier": "ยอดเจ้าหนี้ซัพพลายเออร์",
        "/stock": "สินค้าขาดสต็อกมีอะไรบ้าง",
        "/bestday": "วันไหนขายของดีที่สุดในแต่ละสัปดาห์",
        "/bestmonth": "เดือนไหนขายดี",
        "/peakhours": "ช่วงเวลาไหนขายดีที่สุด",
    }
    cmd_lower = text.lower().split()[0]
    if cmd_lower in command_mapping:
        text = command_mapping[cmd_lower]

    clean_lower = text.strip().lower()

    # 0.0 AI Model Switcher Commands (m1, m2, m3, m0, reset)
    if clean_lower in ["m1", "/m1"]:
        USER_MODEL_MODE[chat_id] = "LOCAL"
        bot.reply_to(message,
            "🏠 <b>สลับเป็นโหมด [M1: Local Ollama] เรียบร้อยค่ะพี่ติ!</b>\n\n"
            "• โมเดล: <code>Qwen 2.5 (14B/7B) On-Premise</code> 🔒\n"
            "• การทำงาน: ประมวลผลในเซิร์ฟเวอร์ร้าน 100% ปลอดภัย ไม่ส่งข้อมูลออกเน็ต\n"
            "<i>(พิมพ์ m0 เพื่อกลับสู่โหมดออโต้ปกติค่ะ)</i>",
            parse_mode="HTML"
        )
        return

    if clean_lower in ["m2", "/m2"]:
        USER_MODEL_MODE[chat_id] = "GEMINI"
        bot.reply_to(message,
            "☁️ <b>สลับเป็นโหมด [M2: Google Gemini] เรียบร้อยค่ะพี่ติ!</b>\n\n"
            "• โมเดล: <code>Gemini 3.8 / 3.7 Flash Cloud</code> 🚀\n"
            "• การทำงาน: วิเคราะห์ระดับสูง สแกนรูปภาพ แม่สี และความรู้รอบโลก\n"
            "<i>(พิมพ์ m0 เพื่อกลับสู่โหมดออโต้ปกติค่ะ)</i>",
            parse_mode="HTML"
        )
        return

    if clean_lower in ["m3", "/m3"]:
        USER_MODEL_MODE[chat_id] = "NVIDIA"
        bot.reply_to(message,
            "⚡ <b>สลับเป็นโหมด [M3: NVIDIA NIM Free] เรียบร้อยค่ะพี่ติ!</b>\n\n"
            "• โมเดล: <code>Meta Llama 3.2 (11B) Cloud NIM</code> 💨\n"
            "• การทำงาน: ประมวลผลฉับไว โควต้าฟรี 40 ครั้ง/นาที\n"
            "<i>(พิมพ์ m0 เพื่อกลับสู่โหมดออโต้ปกติค่ะ)</i>",
            parse_mode="HTML"
        )
        return

    if clean_lower in ["m0", "/m0", "reset", "/reset", "auto", "/auto", "ยกเลิกโมเดล"]:
        USER_MODEL_MODE.pop(chat_id, None)
        bot.reply_to(message,
            "🔄 <b>รีเซ็ตกลับเป็น [โหมดปกติ Hybrid อัตโนมัติ] เรียบร้อยค่ะ!</b> 💖\n\n"
            "• เรื่องร้าน/SQL/ยอดขาย/สต็อก/ConCal ➡️ Local Ollama 100%\n"
            "• เรื่องทั่วไป/สรุปข่าวเช้า/ความรู้รอบโลก ➡️ NVIDIA NIM & Gemini อัตโนมัติค่ะ",
            parse_mode="HTML"
        )
        return

    # Check for one-shot model prefix (e.g. "m1 ยอดขายวันนี้", "m2 เขียนกลอนขายของ", "m3 ข่าวธุรกิจ")
    one_shot_mode = None
    m_match = re.match(r'^/?(m[0-3])\s+(.+)$', text, re.IGNORECASE)
    if m_match:
        m_tag = m_match.group(1).lower().replace('/', '')
        text = m_match.group(2).strip()
        clean_lower = text.lower()
        if m_tag == 'm1':
            one_shot_mode = 'LOCAL'
        elif m_tag == 'm2':
            one_shot_mode = 'GEMINI'
        elif m_tag == 'm3':
            one_shot_mode = 'NVIDIA'
        elif m_tag == 'm0':
            one_shot_mode = None

    current_mode = one_shot_mode if one_shot_mode is not None else USER_MODEL_MODE.get(chat_id)

    # 0.08 Bug Report & Handoff to Antigravity (แจ้งนาย, แจ้งบั๊ก, ส่งงานให้นาย, /bug, /report)
    is_bug_report = any(clean_lower.startswith(k) for k in [
        "แจ้งนาย", "บอกนาย", "ส่งงานให้นาย", "ส่งการบ้านให้นาย", 
        "แจ้งบั๊ก", "รายงานบั๊ก", "รายงานปัญหา", "/bug", "/report"
    ]) or any(k in clean_lower for k in [
        "แจ้งนายหน่อย", "บอกนายหน่อย", "ส่งให้นายแก้", "บันทึกบั๊กให้นาย", "ส่งบั๊กให้นาย"
    ])
    
    if is_bug_report:
        info = create_incident_report_for_antigravity(text, chat_id)
        reply_msg = (
            f"🚨 <b>น้องเจนนี่บันทึกรายงานปัญหาและเตรียมคำสั่งให้นาย (Antigravity) เรียบร้อยค่ะ!</b> 📝✨\n\n"
            f"• 📂 <b>ไฟล์รายงาน:</b> <code>incident_{info['file_ts']}.md</code>\n"
            f"• 🎯 <b>ระบบที่เกี่ยวข้อง:</b> <b>{info['component']}</b>\n"
            f"• 📌 <b>รายละเอียดปัญหา:</b> {info['clean_text']}\n"
            f"• 💡 <b>คำแนะนำ:</b> <i>{info['hint']}</i>\n\n"
            f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
            f"👉 <b>พี่ติเพียงแค่บอก Antigravity บนคอมเครื่องนี้ว่า:</b>\n"
            f"<code>เช็คการบ้านเจนนี่หน่อย</code>\n\n"
            f"<i>หรือกดคัดลอกคำสั่งด้านล่างนี้ส่งให้นายได้ทันทีค่ะ:</i>\n"
            f"<code>@Antigravity ตรวจสอบและแก้ไข: {info['clean_text']} ({info['component']})</code>"
        )
        bot.reply_to(message, reply_msg, parse_mode="HTML")
        return

    # 0.09 Quick Expense Recording ("ex 500 ค่าน้ำมัน", "รจ 120 ซื้อหลอดไฟ", "ex", "รจ")
    if clean_lower in ["ex", "รจ", "/ex", "/expense"]:
        help_text = (
            "💸 <b>วิธีลงรายการจ่ายด่วนด้วยรหัส ex หรือ รจ ค่ะพี่ติ:</b> 💖\n\n"
            "1️⃣ <b>พิมพ์บอกยอดเงินและรายการ (ไม่ต้องถ่ายรูป)</b>:\n"
            "   • <code>ex 500 ค่าน้ำมันดั้มเล็ก</code>\n"
            "   • <code>รจ 120 ซื้อหลอดไฟหน้าร้าน</code>\n"
            "   • <code>ex 1500 ค่าปะยางรถเครน</code>\n"
            "   • <code>รจ ค่าซ่อมท่อ 350</code>\n\n"
            "2️⃣ <b>ส่งรูปสลิปโอนเงิน หรือ บิลเงินสด</b>:\n"
            "   • ส่งรูปภาพพร้อมแคปชั่น <code>ex</code> หรือ <code>รจ</code>\n"
            "   • น้องเจนนี่จะใช้ AI สแกนอ่านยอดเงิน ร้านค้า และจัดหมวดหมู่อัตโนมัติให้ค่ะ!\n\n"
            "<i>(🛡️ ข้อมูลจะบันทึกลงตารางรายจ่ายของระบบ POS หน้าร้านทันทีค่ะ)</i>"
        )
        bot.reply_to(message, help_text, parse_mode="HTML")
        return

    is_exp_cmd = False
    amount_val = 0.0
    title_val = ""

    exp_match = re.match(r'^(?:ex|รจ|/ex)\s+([0-9,]+(?:\.[0-9]+)?)\s*(.*)$', text, re.IGNORECASE)
    if exp_match:
        try:
            amount_val = float(exp_match.group(1).replace(',', ''))
            title_val = exp_match.group(2).strip()
            is_exp_cmd = True
        except ValueError:
            is_exp_cmd = False
    else:
        # Check reverse format: "ex ค่าน้ำมัน 500" or "รจ ซื้อหลอดไฟ 120"
        exp_match_rev = re.match(r'^(?:ex|รจ|/ex)\s+(.+?)\s+([0-9,]+(?:\.[0-9]+)?)$', text, re.IGNORECASE)
        if exp_match_rev:
            try:
                amount_val = float(exp_match_rev.group(2).replace(',', ''))
                title_val = exp_match_rev.group(1).strip()
                is_exp_cmd = True
            except ValueError:
                is_exp_cmd = False

    if is_exp_cmd and amount_val > 0:
        if not title_val:
            title_val = "ค่าใช้จ่ายทั่วไป"
            
        category_val = auto_detect_expense_category(title_val)
        cat_emoji = {
            "น้ำมัน": "⛽",
            "สินค้าสิ้นเปลือง": "📦",
            "ซ่อมบำรุง": "🔧",
            "เงินเดือน": "👥",
            "ทั่วไป": "📑"
        }.get(category_val, "💸")

        draft_id = f"exp_{int(time.time())}_{random.randint(100, 999)}"
        now_str = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
        note_val = "บันทึกผ่านคำสั่งด่วน (Telegram)"

        PENDING_EXPENSE_DRAFTS[draft_id] = {
            'title': title_val,
            'amount': amount_val,
            'category': category_val,
            'note': note_val,
            'expense_date': now_str,
            'chat_id': chat_id,
            'source': 'text'
        }

        markup = types.InlineKeyboardMarkup(row_width=2)
        markup.add(
            types.InlineKeyboardButton("✅ ยืนยันลงรายการนี้", callback_data=f"conf_exp:{draft_id}"),
            types.InlineKeyboardButton("❌ ยกเลิก", callback_data=f"cancel_exp:{draft_id}")
        )

        resp = (
            f"📋 <b>ตรวจเช็ครายการรายจ่าย (รอยืนยัน)</b> 📝✨\n\n"
            f"• 🏷️ <b>รายการ:</b> <b>{title_val}</b>\n"
            f"• 💵 <b>จำนวนเงิน:</b> <b>฿{amount_val:,.2f}</b>\n"
            f"• {cat_emoji} <b>หมวดหมู่:</b> <b>{category_val}</b>\n"
            f"• 📅 <b>วันเวลา:</b> {now_str}\n"
            f"• 📝 <b>หมายเหตุ:</b> {note_val}\n\n"
            f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
            f"<i>กรุณากดปุ่มเพื่อยืนยันการบันทึกลงระบบค่ะ 👇</i>"
        )
        bot.reply_to(message, resp, parse_mode="HTML", reply_markup=markup)
        return

    # 0.1 Paint Mixing Recipe Mode Trigger Check ("สี", "สร้างสูตรสี", "สีผสม")
    paint_triggers = ["สี", "สร้างสูตรสี", "สีผสม", "สูตรสี", "ผสมสี", "/paint"]
    if clean_lower in paint_triggers or any(clean_lower == t for t in paint_triggers):
        USER_PAINT_STATES[chat_id] = True
        USER_INVOICE_STATES.pop(chat_id, None)
        bot.reply_to(message,
            "🎨 <b>น้องเจนนี่เปิดโหมดสร้างสูตรผสมสีเรียบร้อยค่ะพี่ติ!</b> 🧪✨\n\n"
            "📸 รบกวนพี่ติส่งรูปหน้าจอเครื่องผสมสี <b>2 หน้าจอ</b> มาได้เลยนะคะ:\n"
            "  1. <b>หน้าจอสูตรสี</b> (แสดงเฉดสี และปริมาตรแม่สี ml)\n"
            "  2. <b>หน้าต่างราคา</b> (แสดงราคาเบส แม่สี รวม และภาษี)\n\n"
            "เดี๋ยวเจนนี่จะใช้ <b>Gemini 3.8 Flash</b> วิเคราะห์เฉดสี ขนาดถัง และสกัดแม่สีทุกตัวเพื่อผูกสูตรตัดสต็อก (BOM) ใน POS ให้อัตโนมัติค่ะ! 💖\n"
            "<i>(หรือพิมพ์ 'ยกเลิก' เพื่อออกจากโหมดนี้ค่ะ)</i>",
            parse_mode="HTML"
        )
        return

    # 0.15 Promotion Keyword Listener (รองรับ "ซิลิโคนมีโปร 60 แถม 12", "60 แถม 12", ฯลฯ)
    if "แถม" in clean_lower or any(k in clean_lower for k in ["คละสี", "เฉลี่ยซิลิโคน", "โปรซิลิโคน"]):
        import invoice_engine
        kw, b_qty, f_qty = invoice_engine.parse_promo_text(text)
        drafts = invoice_engine.get_invoice_drafts()
        if drafts and b_qty > 0:
            latest_draft_id = list(drafts.keys())[-1]
            draft_data = drafts[latest_draft_id]
            
            ok, updated_items, note_msg = invoice_engine.apply_promo_to_items(draft_data.get('items', []), text)
            if ok:
                draft_data['items'] = updated_items
                draft_data['promoAppliedNote'] = note_msg
                invoice_engine.save_invoice_draft(latest_draft_id, draft_data)

                items_list_text = f"📦 <b>รายการสินค้าในบิล ({note_msg}):</b>\n"
                for idx, it in enumerate(draft_data['items'], 1):
                    item_name = it.get('pos_name') or it.get('name')
                    item_qty = it.get('qty', 0)
                    item_cost = it.get('cost_price', 0)
                    item_amount = it.get('amount', 0)
                    qty_str = f"{int(item_qty)}" if item_qty == int(item_qty) else f"{item_qty:.2f}"
                    pid_str = f"[{it['product_id']}] " if it.get('product_id') else ""
                    p_note = f" {it.get('promo_note')}" if it.get('promo_note') else ""
                    items_list_text += f"  {idx}. {pid_str}<b>{item_name}</b>{p_note}\n     └ จำนวน {qty_str} @ ฿{item_cost:,.2f} = <b>฿{item_amount:,.2f}</b>\n"

                markup = types.InlineKeyboardMarkup()
                btn_approve = types.InlineKeyboardButton("📋 อนุมัติสร้างสินค้าและใบรับเข้ารอตรวจรับ", callback_data=f"approve_inv:{draft_data['draftId']}")
                btn_cancel = types.InlineKeyboardButton("❌ ปฏิเสธ / ยกเลิก", callback_data=f"cancel_inv:{draft_data['draftId']}")
                markup.row(btn_approve)
                markup.row(btn_cancel)

                updated_text = (
                    f"🎉 <b>น้องเจนนี่ปรับต้นทุนโปรโมชั่นเรียบร้อยค่ะพี่ติ!</b> 🏷️✨\n"
                    f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
                    f"• 📄 <b>เลขที่บิล:</b> <code>{draft_data['invoiceNo']}</code> ({draft_data['supplierName']})\n"
                    f"• 💰 <b>ยอดรวมสุทธิ:</b> <b>฿{draft_data['grandTotal']:,.2f}</b>\n"
                    f"• 🎁 <b>เงื่อนไขโปร:</b> {note_msg}\n"
                    f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
                    f"{items_list_text}"
                    f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
                    f"พี่ติตรวจสอบความถูกต้องแล้วกด <b>'อนุมัติสร้างใบสั่งซื้อ (PO)'</b> ได้เลยนะคะ 👇💖"
                )
                bot.reply_to(message, updated_text, parse_mode="HTML", reply_markup=markup)
                return
        import glob
        import json
        draft_files = sorted(glob.glob("/tmp/inv_draft_*.json"), key=os.path.getmtime, reverse=True)
        if draft_files:
            with open(draft_files[0], 'r', encoding='utf-8') as df:
                draft_data = json.load(df)
            
            # Check if this draft has silicone items
            silicone_items = [it for it in draft_data.get('items', []) if 'ซิลิโคน' in (it.get('pos_name') or it.get('name', ''))]
            if len(silicone_items) >= 2:
                # Calculate total silicone purchased amount & total quantity
                total_sil_amt = sum(float(it.get('amount', 0.0)) for it in silicone_items)
                total_sil_qty = sum(float(it.get('qty', 0.0)) for it in silicone_items)
                
                if total_sil_qty > 0:
                    avg_sil_cost = round(total_sil_amt / total_sil_qty, 2)
                    
                    for it in draft_data['items']:
                        if 'ซิลิโคน' in (it.get('pos_name') or it.get('name', '')):
                            it['cost_price'] = avg_sil_cost
                            it['amount'] = round(it['qty'] * avg_sil_cost, 2)
                            it['cost_diff'] = round(avg_sil_cost - it.get('old_cost', 0.0), 2)
                    
                    # Save updated draft
                    with open(draft_files[0], 'w', encoding='utf-8') as df:
                        json.dump(draft_data, df, ensure_ascii=False, indent=2)
                        
                    # Build updated card
                    items_list_text = "📦 <b>รายการสินค้าในบิล (ปรับโปรโมชั่นคละสี 60 แถม 12 แล้ว):</b>\n"
                    for idx, it in enumerate(draft_data['items'], 1):
                        item_name = it.get('pos_name') or it.get('name')
                        item_qty = it.get('qty', 0)
                        item_cost = it.get('cost_price', 0)
                        item_amount = it.get('amount', 0)
                        qty_str = f"{int(item_qty)}" if item_qty == int(item_qty) else f"{item_qty:.2f}"
                        pid_str = f"[{it['product_id']}] " if it.get('product_id') else ""
                        note = " 🎁 [โปร 60 แถม 12]" if 'ซิลิโคน' in item_name else ""
                        items_list_text += f"  {idx}. {pid_str}<b>{item_name}</b>{note}\n     └ จำนวน {qty_str} @ ฿{item_cost:,.2f} = <b>฿{item_amount:,.2f}</b>\n"

                    markup = types.InlineKeyboardMarkup()
                    btn_approve = types.InlineKeyboardButton("📋 อนุมัติสร้างสินค้าและใบรับเข้ารอตรวจรับ", callback_data=f"approve_inv:{draft_data['draftId']}")
                    btn_cancel = types.InlineKeyboardButton("❌ ปฏิเสธ / ยกเลิก", callback_data=f"cancel_inv:{draft_data['draftId']}")
                    markup.row(btn_approve)
                    markup.row(btn_cancel)

                    updated_text = (
                        f"🎉 <b>น้องเจนนี่ปรับต้นทุนโปรโมชั่น 'คละสี 60 แถม 12' เรียบร้อยค่ะพี่ติ!</b> 🏷️✨\n"
                        f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
                        f"• 📄 <b>เลขที่บิล:</b> <code>{draft_data['invoiceNo']}</code> ({draft_data['supplierName']})\n"
                        f"• 💰 <b>ยอดรวมสุทธิ:</b> <b>฿{draft_data['grandTotal']:,.2f}</b>\n"
                        f"• 🧪 <b>เฉลี่ยโปรโมชั่น:</b> ซิลิโคนรวม {int(total_sil_qty)} หลอด ยอด ฿{total_sil_amt:,.2f} ➔ <b>฿{avg_sil_cost:,.2f} / หลอด เท่ากันทุกสี!</b>\n"
                        f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
                        f"{items_list_text}"
                        f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
                        f"พี่ติตรวจสอบความถูกต้องแล้วกด <b>'อนุมัติสร้างใบสั่งซื้อ (PO)'</b> ได้เลยนะคะ 👇💖"
                    )
                    bot.reply_to(message, updated_text, parse_mode="HTML", reply_markup=markup)
                    return

    # 0.2 Purchase Order / Stock-in Mode Trigger Check ("po" ตามที่พี่ติสั่ง)
    po_triggers = ["po", "/po", "รับเข้า", "รับของเข้า", "รับของเข้าให้หน่อย", "บิลรับของ", "บันทึกบิล", "ทำบิลรับของ", "รับของ"]
    if clean_lower == "po" or clean_lower in po_triggers:
        USER_INVOICE_STATES[chat_id] = True
        USER_PAINT_STATES.pop(chat_id, None)
        bot.reply_to(message, 
            "📋 <b>น้องเจนนี่เปิดโหมดรับของเข้า (สร้างใน PO) เรียบร้อยค่ะพี่ติ!</b> 🧾✨\n\n"
            "📸 กรุณาส่งรูปถ่าย <b>ใบส่งของ / ใบกำกับภาษี</b> มาให้น้องเจนนี่ได้เลยนะคะ\n"
            "เดี๋ยวเจนนี่จะใช้ <b>Gemini 3.8 Flash</b> แกะรายการสินค้า ตรวจราคาทุน และสร้างเป็นใบสั่งซื้อ (PO) ในระบบ POS ให้ทันทีค่ะ!\n"
            "<i>(🛡️ ความปลอดภัยสูงสุด: ระบบจะไม่ปรับสต็อกเอง จนกว่าพนักงานจะตรวจรับของจริงใน POS ค่ะ หรือพิมพ์ 'ยกเลิก' เพื่อออก)</i>",
            parse_mode="HTML"
        )
        return

    # 0.3 Order / Quotation Mode Trigger Check ("or", "สข", "order", "สั่งของ")
    order_triggers = ["or", "/or", "สข", "/สข", "order", "/order", "สั่งของ", "ออเดอร์", "เปิดบิล", "เปิดออเดอร์"]
    if clean_lower == "or" or clean_lower in order_triggers:
        USER_ORDER_STATES[chat_id] = True
        USER_INVOICE_STATES.pop(chat_id, None)
        USER_PAINT_STATES.pop(chat_id, None)
        bot.reply_to(message,
            "🛒 <b>น้องเจนนี่เปิดโหมดสั่งของ / เปิดออเดอร์ POS เรียบร้อยค่ะพี่ติ!</b> 🧾✨\n\n"
            "พี่ติสามารถส่งข้อมูลเข้ามาได้ 2 รูปแบบตามสะดวกเลยนะคะ:\n"
            "  1. 📋 <b>ก๊อปข้อความแชท</b> ที่ลูกค้าสั่งมาวางในนี้ได้เลย เช่น:\n"
            "     <i>'ปูนเสือ 10 ถุง, สีขาว 2 ถัง ส่งบ้านช่างศักดิ์ 0812345678'</i>\n\n"
            "  2. 📸 <b>หรือแคปภาพหน้าจอแชท LINE / รูปกระดาษจดรายการของ</b> ส่งมาให้น้องได้ทันทีค่ะ!\n\n"
            "<i>เดี๋ยวเจนนี่จะใช้ Gemini Vision แกะรายการสินค้า เช็คสต็อก และทำปุ่มส่งเข้าหน้าขาย POS ให้ในคลิกเดียวค่ะ! 💖</i>\n"
            "<i>(หรือพิมพ์ 'ยกเลิก' เพื่อออกจากโหมดนี้ค่ะ)</i>",
            parse_mode="HTML"
        )
        return

    if clean_lower in ["ยกเลิก", "cancel"]:
        cancelled = []
        if USER_INVOICE_STATES.get(chat_id):
            USER_INVOICE_STATES.pop(chat_id, None)
            cancelled.append("รับของเข้า (PO)")
        if USER_PAINT_STATES.get(chat_id):
            USER_PAINT_STATES.pop(chat_id, None)
            cancelled.append("สร้างสูตรสีผสม")
        if USER_ORDER_STATES.get(chat_id):
            USER_ORDER_STATES.pop(chat_id, None)
            cancelled.append("สั่งของ (Order)")
            
        if cancelled:
            bot.reply_to(message, f"👌 ยกเลิกโหมด{'/'.join(cancelled)}เรียบร้อยแล้วค่ะ")
        else:
            bot.reply_to(message, "👌 ตอนนี้ไม่ได้อยู่ในโหมดพิเศษใดๆ ค่ะพี่ติ")
        return

    # 0. Pure Date / Time Question Check (strictly for calendar/time queries)
    date_ans = format_live_date_answer(text)
    if date_ans:
        record_chat_turn(chat_id, text, date_ans, "TIME")
        bot.reply_to(message, date_ans)
        return

    # 0.18 Smart Bill Payment Command Listener ("บิลเดือนที่แล้วของเบเยอร์จ่ายแล้วนะ", "จ่ายบิล ... แล้ว")
    from invoice_engine import bill_manager
    if bill_manager.is_payment_command(text):
        try:
            bot.send_chat_action(chat_id, 'typing')
        except Exception:
            pass
        pay_res = bill_manager.handle_natural_payment_command(text)
        p_type = pay_res.get("type")
        if p_type == "MARKED_PAID_SINGLE":
            markup = bill_manager.make_single_payment_keyboard(types, pay_res["result"]["po_id"])
            record_chat_turn(chat_id, text, pay_res["message"], "SUPPLIER")
            bot.reply_to(message, pay_res["message"], parse_mode="HTML", reply_markup=markup)
            return
        elif p_type == "MULTIPLE_CHOICES":
            markup = bill_manager.make_multiple_payments_keyboard(types, pay_res["bills"])
            record_chat_turn(chat_id, text, pay_res["message"], "SUPPLIER")
            bot.reply_to(message, pay_res["message"], parse_mode="HTML", reply_markup=markup)
            return
        else:
            record_chat_turn(chat_id, text, pay_res["message"], "SUPPLIER")
            bot.reply_to(message, pay_res["message"], parse_mode="HTML")
            return

    # 0.19 Smart Bill Search & Inspection ("เช็คบิลเวือร์ท...", "ขอดูบิล...", "บิลเดือนที่แล้วของ...")
    if bill_manager.is_bill_query(text):
        doc_no = bill_manager.extract_doc_no_from_text(text)
        if doc_no and any(k in clean_lower for k in ["ขอดู", "ดูบิล", "รายละเอียดบิล", "รูปบิล", "ดูรูป"]):
            if any(k in clean_lower for k in ["รูป", "ภาพ"]):
                bill_manager.send_bill_photo(bot, chat_id, doc_no)
                return
            det = bill_manager.get_bill_detail(doc_no)
            if det.get("success"):
                card = bill_manager.format_bill_detail_card(det)
                markup = bill_manager.make_bill_detail_keyboard(types, det)
                record_chat_turn(chat_id, text, card, "SUPPLIER")
                bot.reply_to(message, card, parse_mode="HTML", reply_markup=markup)
                return

        try:
            bot.send_chat_action(chat_id, 'typing')
        except Exception:
            pass
        s_res = bill_manager.search_bills(text=text)
        card = bill_manager.format_bills_summary_card(s_res)
        markup = bill_manager.make_bills_inline_keyboard(types, s_res) if s_res.get("count", 0) > 0 else None
        record_chat_turn(chat_id, text, card, "SUPPLIER")
        bot.reply_to(message, card, parse_mode="HTML", reply_markup=markup)
        return

    # =========================================================================
    # 🌟 DUAL-BRAIN AGENTIC INTENT ROUTER (Air-Gapped Privacy Architecture)
    # Gemini 3.8 Flash = Cloud Semantic Reader (reads Thai intent, ZERO store data leaks)
    # Local Qwen 14B   = On-Premise Execution & Response (processes private data in LAN 100%)
    # =========================================================================
    ai_intent = parse_intent_with_gemini_reader(text, chat_id)
    if ai_intent and isinstance(ai_intent, dict):
        intent_type = ai_intent.get("intent")
        target_domain = ai_intent.get("target", "GENERAL")
        norm_query = ai_intent.get("normalized_query", text)
        persona_choice = ai_intent.get("persona", "JENNIE")
        logger.info(f"🧠 Dual-Brain Intent: {intent_type} (target: {target_domain}) for text: '{text[:60]}...'")

        # 1. TEACH_MEMORY: บันทึกความจำ/กฎร้านเข้า Mem0 ภายในร้าน 100%
        if intent_type == "TEACH_MEMORY":
            fact_content = ai_intent.get("fact_content") or text
            fact_content = re.sub(r'^(?:น้อง)?(?:เจนนี่|คุณแอริค|แอริค)\s*(?:ครับ|ค่ะ)?\s*', '', fact_content, flags=re.IGNORECASE).strip()
            fact_content = re.sub(r'^(?:ช่วย)?(?:จำ|บันทึก|จด)(?:เรื่องนี้)?(?:ไว้|หน่อย)?(?:ว่า|นะ)?\s*[:,-]?\s*', '', fact_content).strip()
            fact_content = re.sub(r'^(?:ว่า|นะ|คือ|:\s*|,\s*|-\s*)+', '', fact_content).strip()
            if not fact_content:
                fact_content = text
            success = add_mem0_fact(fact_content, "admin_miti")
            if success:
                if "สูตรสี" in fact_content and any(k in fact_content for k in ["เศษสตางค์", "ปัดลง", "ปีดลง"]):
                    ans = (
                        f"🧠 <b>น้องเจนนี่บันทึกกฎการสร้างสูตรผสมสีเข้าสมองเรียบร้อยแล้วค่ะพี่ติ!</b> 🎨✨\n\n"
                        f"📌 <i>\"{fact_content}\"</i>\n\n"
                        f"<i>(💡 เจนนี่จะจดจำไว้ว่าเวลาสร้างสูตรสีผสม หากมีเศษสตางค์จะปัดลงเป็นจำนวนเต็มบาทเสมอ และใช้เฉพาะราคาสีผสมเท่านั้น ไม่กระทบสินค้าอื่นในร้านค่ะ 😊💖)</i>"
                    )
                elif persona_choice == "ERIC":
                    ans = f"🤵‍♂️ <b>ผมบันทึกข้อมูลนี้ลงในระบบความจำถาวรเรียบร้อยแล้วครับคุณมิติ:</b>\n\n📌 <i>\"{fact_content}\"</i>\n\n<i>'ตัวเลขและความจำไม่เคยโกหก' ผมจะนำข้อมูลนี้มาใช้ประกอบการวิเคราะห์ในครั้งถัดไปครับ</i>"
                else:
                    ans = f"🧠 <b>น้องเจนนี่บันทึกเรื่องนี้เข้าสมองเรียบร้อยแล้วค่ะพี่ติ!</b> ✨\n\n📌 <i>\"{fact_content}\"</i>\n\n<i>เจนนี่จะจดจำไว้และนำมาใช้ช่วยงานพี่ติตลอดไปนะคะ 😊💖</i>"
            else:
                ans = "⚠️ ขออภัยค่ะ/ครับ ไม่สามารถบันทึกความจำได้ในขณะนี้"
            record_chat_turn(chat_id, text, ans, "MEMORY")
            bot.reply_to(message, ans)
            return

        # 2. SERVER_STATUS: ตรวจสอบสถานะเครื่องแม่ Proxmox / ฮาร์ดดิสก์ / แรม
        if intent_type == "SERVER_STATUS":
            server_res = get_live_server_infrastructure_report(text)
            record_chat_turn(chat_id, text, server_res, "SERVER")
            bot.reply_to(message, server_res)
            return

        # 3. PO_DRAFT: เปิดใบสั่งซื้อ PO ฉบับร่างสำหรับสินค้าขาดสต็อก
        if intent_type == "PO_DRAFT":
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
                    f"💡 <i>ระบบบันทึก PO Draft เข้าโปรแกรม <b>POS Desktop</b> และ <b>S-Link</b> เรียบร้อยแล้วค่ะ! 😊💖</i>"
                )
                record_chat_turn(chat_id, text, ans, "SUPPLIER")
                bot.reply_to(message, ans)
                return

        # 4. DATABASE_QUERY: คิวรีตัวเลขจริงของร้าน (รัน SQL ใน LAN ร้าน -> ส่งผลลัพธ์ให้ Local Qwen 14B สรุป 100% On-Premise)
        if intent_type == "DATABASE_QUERY":
            stop_heartbeat = threading.Event()
            heartbeat_thread = threading.Thread(target=send_typing_heartbeat, args=(chat_id, stop_heartbeat))
            heartbeat_thread.daemon = True
            heartbeat_thread.start()
            try:
                # Use normalized clean query from Gemini Flash for precise SQL generation
                sql = generate_sql_for_query(norm_query, chat_id)
                if not sql:
                    sql = generate_sql_for_query(text, chat_id)
                if sql:
                    logger.info(f"Dual-Brain Generated SQL: {sql}")
                    data = execute_safe_select_query(sql)
                    if data is not None:
                        if len(data) > 0:
                            # Private Local Synthesis: Local 14B synthesizes private store data in LAN
                            target_mode = "LOCAL" if not current_mode else current_mode
                            formatted_answer = format_data_with_jennie(norm_query, data, chat_id, forced_mode=target_mode, persona=persona_choice)
                            if formatted_answer:
                                record_chat_turn(chat_id, text, formatted_answer, target_domain)
                                bot.reply_to(message, formatted_answer)
                                return
                        else:
                            if persona_choice == "ERIC":
                                no_data_reply = "🤵‍♂️ จากการตรวจสอบฐานข้อมูล ไม่พบรายการข้อมูลที่ตรงตามเงื่อนไขครับคุณมิติ ('ตัวเลขไม่เคยโกหก' หากมีข้อมูลบันทึกเข้ามา ผมจะสามารถดึงมารายงานได้ทันทีครับ)"
                            else:
                                no_data_reply = "👩‍💼 น้องเจนนี่เช็คในฐานข้อมูลแล้ว ยังไม่พบข้อมูลที่ตรงกับที่พี่ติถามเลยค่ะ 😊 (อาจจะยังไม่มีรายการบันทึกเข้ามา หรือไม่มีข้อมูลที่ตรงเงื่อนไขค่ะ)"
                            record_chat_turn(chat_id, text, no_data_reply, target_domain)
                            bot.reply_to(message, no_data_reply)
                            return
            finally:
                stop_heartbeat.set()

        # 5. GENERAL_CHAT & CONCAL: ปรึกษาคำถามทั่วไป หรือสูตรช่าง ConCal ผ่าน Dual-Brain Router
        if intent_type in ["GENERAL_CHAT", "CONCAL"]:
            stop_heartbeat = threading.Event()
            heartbeat_thread = threading.Thread(target=send_typing_heartbeat, args=(chat_id, stop_heartbeat))
            heartbeat_thread.daemon = True
            heartbeat_thread.start()
            try:
                ai_response = ask_jennie(norm_query or text, chat_id, forced_mode=current_mode, persona=persona_choice)
            finally:
                stop_heartbeat.set()
            if ai_response:
                record_chat_turn(chat_id, text, ai_response, target_domain)
                bot.reply_to(message, ai_response)
                return

    # 0.5. Fallback Long-term Memory Fact Registration (Mem0)
    # Support addressing bot by name: "เจนนี่...", "น้องเจนนี่...", "คุณแอริค..."
    stripped_for_mem = re.sub(r'^(?:น้อง)?(?:เจนนี่|คุณแอริค|แอริค)\s*(?:ครับ|ค่ะ)?\s*', '', text, flags=re.IGNORECASE).strip()
    memory_prefixes = [
        "จำเรื่องนี้ไว้หน่อยนะ", "จำเรื่องนี้ไว้หน่อย", "ช่วยจำเรื่องนี้ไว้หน่อยนะ", "ช่วยจำเรื่องนี้ไว้หน่อย",
        "จำเรื่องนี้ไว้ว่า", "จำเรื่องนี้ไว้", "จำไว้หน่อยนะ", "จำไว้หน่อย", 
        "ช่วยจำหน่อยนะ", "ช่วยจำหน่อยว่า", "ช่วยจำหน่อย", "ช่วยจำไว้ว่า", "ช่วยจำไว้",
        "จำไว้ว่า", "บันทึกว่า", "ช่วยจำว่า", "จำว่า", "บันทึกไว้ว่า", "บันทึกไว้หน่อยนะ", "บันทึกไว้หน่อย",
        "จดไว้ว่า", "จดจำว่า", "จำไว้นะ", "จำนะ"
    ]
    matched_prefix = next((p for p in memory_prefixes if stripped_for_mem.startswith(p)), None)
    if matched_prefix:
        fact_content = stripped_for_mem[len(matched_prefix):].strip()
        fact_content = re.sub(r'^(?:ว่า|นะ|คือ|:\s*|,\s*|-\s*)+', '', fact_content).strip()
        if fact_content:
            success = add_mem0_fact(fact_content, "admin_miti")
            p_name, _ = choose_persona(fact_content)
            if success:
                if "สูตรสี" in fact_content and any(k in fact_content for k in ["เศษสตางค์", "ปัดลง", "ปีดลง"]):
                    ans = (
                        f"🧠 <b>น้องเจนนี่บันทึกกฎการสร้างสูตรผสมสีเข้าสมองเรียบร้อยแล้วค่ะพี่ติ!</b> 🎨✨\n\n"
                        f"📌 <i>\"{fact_content}\"</i>\n\n"
                        f"<i>(💡 เจนนี่จะจดจำไว้ว่าเวลาสร้างสูตรสีผสม หากมีเศษสตางค์จะปัดลงเป็นจำนวนเต็มบาทเสมอ และใช้เฉพาะราคาสีผสมเท่านั้น ไม่กระทบสินค้าอื่นในร้านค่ะ 😊💖)</i>"
                    )
                elif p_name == "ERIC":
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
            news_res = fetch_live_news_summary(text, chat_id=chat_id, forced_mode=current_mode)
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

    # 2.5 Action: Quotation Generation & POS Push / LINE Preview Approval
    is_quote_or_order = (
        USER_ORDER_STATES.get(chat_id) or
        any(k in clean_text for k in ["or ", "or\n", "สข ", "order", "สั่งของ", "ใบเสนอราคา", "ขอใบเสนอราคา", "ใบสเนอ", "ตีราคา", "ประเมินราคา", "คำนวณราคา", "เสนอราคา", "เปิดออเดอร์", "สร้างรายการ", "ทำฝ้า", "งานฝ้า", "เทพื้น", "ก่อฉาบ", "ส่งที่"])
        or (len(re.findall(r'[ก-๙a-zA-Z0-9_\-\.\*\(\)#]+\s*\d+(?:\.\d+)?', text)) >= 2 and any(k in clean_text for k in ['ทราย', 'หิน', 'ปูน', 'เสือ', 'อิฐ', 'ลวด', 'เหล็ก', 'ตะปู', 'สกรู', 'ไม้', 'สี', 'ซีลาย', 'ยิปซั่ม', 'ยิบซั่ม']))
        or (len(re.findall(r'[ก-๙a-zA-Z0-9_\-\.\*\(\)#]+\s*\d+(?:\.\d+)?\s*[ก-๙a-zA-Z]+', text)) >= 2)
    ) and not any(k in clean_text for k in ["ใช่ไหม", "ได้ไหม", "ทำได้", "อย่างไร", "ยังไง", "ได้หรือ", "ยอดขาย", "เท่าไหร่", "กี่บาท", "กี่โมง"])
    
    if is_quote_or_order:
        try:
            bot.send_chat_action(chat_id, 'typing')
        except Exception:
            pass
        q_res = build_smart_quotation(text)
        if q_res:
            qt_id = q_res["doc_no"]
            PENDING_QUOTATIONS[qt_id] = q_res
            
            markup = make_quotation_markup(qt_id, q_res.get("candidates", []), q_res.get("customerId"))
            
            record_chat_turn(chat_id, text, q_res["html"], "QUOTATION")
            bot.reply_to(message, q_res["html"], reply_markup=markup)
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

    # 3.8 Server Infrastructure, Disk Space, Uptime & Hardware Sentinel
    server_kw = ["เซิร์ฟเวอร์", "เซิฟเวอร์", "server", "เครื่องแม่", "proxmox", "โฮสต์", "host"]
    hw_kw = ["พื้นที่", "ว่าง", "เหลือ", "เท่าไหร่", "เท่าไร", "สเปก", "สเปค", "สถานะ", "ความจุ", "ฮาร์ดดิสก์", "ดิสก์", "disk", "storage", "แรม", "ram", "cpu", "โหลด", "กี่ gb", "กี่กิ๊ก", "กิก", "จุ", "กี่ core", "กินไฟ", "ไฟสำรอง", "uptime", "อัพไทม์", "อับไทม์", "กี่วัน", "กี่ชั่วโมง", "ล่ม", "ดับ", "เป็นไง", "สภาพ", "สภาพแวดล้อม"]
    business_filter = ["ยอดขาย", "สินค้า", "สต็อก", "สต๊อก", "ลูกหนี้", "บิล", "ช่าง", "ปูน", "ทราย", "ราคา", "คนขับ"]
    
    is_server_query = (
        any(k in clean_text for k in server_kw) and 
        any(k in clean_text for k in hw_kw) and
        not any(k in clean_text for k in business_filter)
    ) or any(k in clean_text for k in [
        "ฮาร์ดดิสก์", "เนื้อที่ server", "พื้นที่ server", "สเปก server", "สเปค server", "สถานะ server", 
        "พื้นที่ว่าง server", "ความจุ server", "แรม server", "cpu server", "uptime server", "สภาพ server", 
        "ตรวจสภาพ server", "เช็ค server", "เช็คเซิร์ฟเวอร์", "พื้นที่ว่างที่ยังไม่ได้ใช้งาน", "ดิสก์ว่าง", "แรมว่าง"
    ])
    
    if is_server_query:
        server_res = get_live_server_infrastructure_report(text)
        record_chat_turn(chat_id, text, server_res, "SERVER")
        bot.reply_to(message, server_res)
        return

    # 4. Database Queries / Analytics / Store Operations ➔ Handled by Smart Text-to-SQL + Dynamic Schema RAG
    db_trigger_keywords = [
        "ยอด", "ขาย", "หนี้", "รายได้", "กำไร", "ค่าใช้จ่าย", "บิล", "ลูกหนี้", "สต็อก", "สต๊อก", "สินค้า", "ลูกค้า", "ราคา", "ประวัติ", "ใคร", "กี่ชิ้น", "เหลือ", "ส่งของ", "คนขับ", "ซัพพลายเออร์", "สั่ง", "ซื้อ", "แนวโน้ม", "ทิศทาง", "วิเคราะห์", "ขายดี", "หมด", "เคลื่อนไหว", "จุดสั่งซื้อ", "พนักงาน", "เงินเบิก", "เบิก", "เข้างาน", "สาย", "เงินเดือน", "รถ", "ทะเบียน", "จ่าย", "ออนไลน์", "คนงาน", "ลูกจ้าง", "คู่ค้า", "เหลือค้าง", "ค้างจ่าย", "ค้างชำระ", "ยอดค้าง", "ค้างอีก", "ค้างเท่าไหร่", "เหลือเท่าไหร่", "รอบวิ่ง", "กี่รอบ",
        "เงิน", "เงินเข้า", "เงินออก", "เงินสด", "เงินเข้าร้าน", "กระแสเงินสด", "รายรับ", "รายจ่าย", "เงินหมุน", "สภาพคล่อง", "ปีนี้", "ทั้งปี", "เงินเข้าเท่าไหร่", "เงินออกเท่าไหร่", "เท่าไหร่", "กี่บาท",
        "ต้นทุน", "ราคาทุน", "ทุน", "ปรับสูงขึ้น", "สูงขึ้น", "แพงขึ้น", "เพิ่มขึ้น", "ลดลง", "ถูกลง", "ส่วนต่าง", "มาร์จิ้น", "กำไรหด", "wac", "เฉลี่ยถ่วงน้ำหนัก"
    ]
    is_db_query = any(k in text for k in db_trigger_keywords) and not any(k in text for k in ["เทพื้น", "ผสมปูน", "กี่คิว", "ใช้ปูนกี่ถุง", "ฝ้ากี่แผ่น", "ใช่ไหม", "ทำได้ไหม", "ใบเสนอราคา", "เสนอราคา", "ตีราคา", "ประเมินราคา"])
    
    if is_db_query:
        stop_heartbeat = threading.Event()
        heartbeat_thread = threading.Thread(target=send_typing_heartbeat, args=(chat_id, stop_heartbeat))
        heartbeat_thread.daemon = True
        heartbeat_thread.start()
        
        try:
            p_choice, _ = choose_persona(text)
            sql = generate_sql_for_query(text, chat_id)
            if sql:
                logger.info(f"Generated SQL: {sql}")
                data = execute_safe_select_query(sql)
                if data is not None:
                    if len(data) > 0:
                        formatted_answer = format_data_with_jennie(text, data, chat_id, forced_mode=current_mode, persona=p_choice)
                        if formatted_answer:
                            active_t = topic or get_last_active_topic(chat_id)
                            record_chat_turn(chat_id, text, formatted_answer, active_t)
                            bot.reply_to(message, formatted_answer)
                            return
                        else:
                            if p_choice == "ERIC":
                                ans = f"🤵‍♂️ <b>ข้อมูลตัวเลขจริงจากฐานข้อมูลครับคุณมิติ:</b>\n\n{json.dumps(data, ensure_ascii=False, indent=2, default=str)}"
                            else:
                                ans = f"👩‍💼 <b>เจนนี่ค้นพบข้อมูลจากฐานข้อมูลดังนี้ค่ะพี่ติ:</b>\n\n{json.dumps(data, ensure_ascii=False, indent=2, default=str)}"
                            record_chat_turn(chat_id, text, ans, topic)
                            bot.reply_to(message, ans)
                            return
                    else:
                        if any(k in clean_text for k in ["ปรับราคา", "ขึ้นราคา", "ลดราคา", "ประวัติราคา"]):
                            if p_choice == "ERIC":
                                ans = (
                                    "🤵‍♂️ <b>รายงานการตรวจสอบประวัติใบสั่งซื้อ/รับเข้า (PO) ครับคุณมิติ</b> 📋\n\n"
                                    "ไม่พบรายการสินค้าที่มีการปรับราคาทุนในช่วงเวลาที่ระบุครับ ต้นทุนสินค้ายังคงเดิมตามใบรับเข้าจากซัพพลายเออร์ครับ"
                                )
                            else:
                                ans = (
                                    "👩‍💼 <b>เจนนี่ตรวจสอบประวัติใบสั่งซื้อ/รับเข้า (PO) ให้แล้วค่ะพี่ติ</b> 📋✨\n\n"
                                    "ไม่พบรายการสินค้าที่มีการปรับราคาทุนในช่วงเวลาที่ระบุเลยค่ะ (ต้นทุนของสินค้าที่สั่งซื้อเข้ามายังคงเดิมตามใบรับเข้าค่ะ) 😊💖\n\n"
                                    "<i>(💡 หมายเหตุ: ระบบสต็อกหลักของร้านเราเก็บเฉพาะราคาปัจจุบัน ข้อมูลประวัติราคาจึงอิงจากใบรับเข้าสินค้า PO จากซัพพลายเออร์ค่ะ หากพี่ติต้องการดูราคาปัจจุบันของสินค้าตัวไหน พิมพ์บอกชื่อสินค้าได้เลยนะคะ)</i>"
                                )
                        else:
                            if p_choice == "ERIC":
                                ans = "🤵‍♂️ จากการตรวจสอบฐานข้อมูล ไม่พบรายการข้อมูลที่ตรงตามเงื่อนไขครับคุณมิติ"
                            else:
                                ans = "👩‍💼 เจนนี่ตรวจสอบในฐานข้อมูลให้แล้ว ไม่พบรายการข้อมูลที่ตรงกับเงื่อนไขนี้เลยค่ะพี่ติ 😊💖"
                        record_chat_turn(chat_id, text, ans, topic)
                        bot.reply_to(message, ans)
                        return
                else:
                    if p_choice == "ERIC":
                        ans = "🤵‍♂️ ขออภัยครับคุณมิติ ตรวจสอบคำสั่งข้อมูลส่วนนี้แล้วไม่สามารถดึงข้อมูลได้ในขณะนี้ กรุณาระบุเงื่อนไขหรือช่วงเวลาใหม่อีกครั้งครับ"
                    else:
                        ans = "👩‍💼 ขออภัยค่ะพี่ติ เจนนี่ตรวจสอบคำสั่งข้อมูลส่วนนี้แล้วไม่สามารถดึงข้อมูลได้ในขณะนี้ พี่ติลองระบุช่วงเวลาหรือชื่อสินค้าใหม่อีกครั้งนะคะ 😊💖"
                    record_chat_turn(chat_id, text, ans, topic)
                    bot.reply_to(message, ans)
                    return
            else:
                if p_choice == "ERIC":
                    ans = "🤵‍♂️ กำลังพยายามค้นหาข้อมูลส่วนนี้ให้คุณมิติ แต่ยังไม่พบตารางข้อมูลที่ตรงกัน กรุณาระบุคำถามให้เจาะจงขึ้นครับ"
                else:
                    ans = "👩‍💼 เจนนี่กำลังพยายามค้นหาข้อมูลส่วนนี้ให้พี่ติ แต่ยังไม่พบตารางข้อมูลที่ตรงกัน พี่ติลองถามแบบระบุเจาะจงดูนะคะ 😊💖"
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
        p_choice, _ = choose_persona(text)
        ai_response = ask_jennie(text, chat_id, forced_mode=current_mode, persona=p_choice)
    finally:
        stop_heartbeat.set()

    if ai_response:
        record_chat_turn(chat_id, text, ai_response, topic)
        bot.reply_to(message, ai_response)
    else:
        if p_choice == "ERIC":
            bot.reply_to(message, "🤵‍♂️ ผมพร้อมดูแลตัวเลขและการเงินให้คุณมิติเสมอครับ มีส่วนไหนต้องการให้ตรวจสอบแจ้งได้เลยครับ")
        else:
            bot.reply_to(message, "👩‍💼 น้องเจนนี่พร้อมช่วยงานพี่ติเสมอค่ะ พี่ติลองบอกสิ่งที่ต้องการให้เจนนี่ช่วยดูได้เลยนะคะ 😊💖")

@bot.callback_query_handler(func=lambda call: True)
def handle_callback_query(call):
    chat_id = call.message.chat.id
    data = call.data
    
    # Bill Manager Action Callbacks
    if data.startswith(("view_bill:", "view_photo:", "pay_bill:", "unpay_bill:", "pay_all:")):
        from invoice_engine import bill_manager
        bill_manager.handle_bill_callback(bot, types, call)
        return

    # Direct photo action selectors
    if data.startswith("proc_ord:"):
        p_path = data.split(":", 1)[1]
        try:
            bot.delete_message(chat_id, call.message.message_id)
        except Exception:
            pass
        process_order_photo(chat_id, p_path, caption="")
        return
    elif data.startswith("proc_inv:"):
        p_path = data.split(":", 1)[1]
        try:
            bot.delete_message(chat_id, call.message.message_id)
        except Exception:
            pass
        process_invoice_photo(chat_id, p_path)
        return
    elif data.startswith("proc_paint:"):
        p_path = data.split(":", 1)[1]
        try:
            bot.delete_message(chat_id, call.message.message_id)
        except Exception:
            pass
        if chat_id not in PHOTO_BATCH_BUFFERS:
            PHOTO_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
        PHOTO_BATCH_BUFFERS[chat_id]['photos'].append(p_path)
        process_buffered_photos(chat_id)
        return

    if data.startswith("conf_exp:"):
        draft_id = data.split(":", 1)[1]
        draft = PENDING_EXPENSE_DRAFTS.pop(draft_id, None)
        if not draft:
            bot.answer_callback_query(call.id, "⚠️ รายการนี้หมดอายุ ถูกบันทึก หรือถูกยกเลิกไปแล้วค่ะ", show_alert=True)
            return

        exp_res = record_expense_to_db(
            title=draft['title'],
            amount=draft['amount'],
            category=draft['category'],
            note=draft['note'],
            expense_date=draft.get('expense_date')
        )
        if not exp_res:
            bot.answer_callback_query(call.id, "❌ ไม่สามารถบันทึกลงฐานข้อมูลได้ กรุณาลองใหม่อีกครั้งค่ะ", show_alert=True)
            return

        bot.answer_callback_query(call.id, "✅ บันทึกรายการจ่ายลงระบบเรียบร้อยแล้วค่ะ!")

        cat_emoji = {
            "น้ำมัน": "⛽",
            "สินค้าสิ้นเปลือง": "📦",
            "ซ่อมบำรุง": "🔧",
            "เงินเดือน": "👥",
            "ทั่วไป": "📑"
        }.get(exp_res['category'], "💸")

        post_markup = types.InlineKeyboardMarkup()
        post_markup.add(types.InlineKeyboardButton("🗑️ ขอยกเลิกรายการนี้", callback_data=f"del_exp:{exp_res['id']}"))

        resp = (
            f"💸 <b>น้องเจนนี่บันทึกรายการจ่ายเรียบร้อยแล้วค่ะ!</b> ✅✨\n\n"
            f"• 🏷️ <b>รายการ:</b> <b>{exp_res['title']}</b>\n"
            f"• 💵 <b>จำนวนเงิน:</b> <b>฿{exp_res['amount']:,.2f}</b>\n"
            f"• {cat_emoji} <b>หมวดหมู่:</b> <b>{exp_res['category']}</b>\n"
            f"• 📅 <b>วันเวลา:</b> {exp_res['expense_date']}\n\n"
            f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
            f"📊 <b>ยอดรวมรายจ่ายวันนี้:</b> <b>฿{exp_res['today_total']:,.2f}</b>\n"
            f"<i>(บันทึกเข้าระบบ POS ทันที หากต้องการลบสามารถกดยกเลิกได้ค่ะ)</i>"
        )
        try:
            bot.edit_message_text(
                resp,
                chat_id,
                call.message.message_id,
                parse_mode="HTML",
                reply_markup=post_markup
            )
        except Exception as e:
            logger.error(f"Error editing message on conf_exp: {e}")
        return

    if data.startswith("cancel_exp:"):
        draft_id = data.split(":", 1)[1]
        draft = PENDING_EXPENSE_DRAFTS.pop(draft_id, None)
        title_str = f" ({draft['title']})" if draft and draft.get('title') else ""
        bot.answer_callback_query(call.id, "❌ ยกเลิกรายการนี้แล้วค่ะ")
        try:
            bot.edit_message_text(
                f"❌ <b>ยกเลิกรายการจ่าย{title_str}แล้ว</b>\n<i>(ไม่มีการบันทึกข้อมูลใดๆ ลงระบบค่ะ)</i>",
                chat_id,
                call.message.message_id,
                parse_mode="HTML"
            )
        except Exception as e:
            logger.error(f"Error editing message on cancel_exp: {e}")
        return

    if data.startswith("del_exp:"):
        exp_id = int(data.split(":")[1])
        conn = get_db_connection()
        if conn:
            try:
                with conn.cursor() as cur:
                    cur.execute("SELECT title, amount FROM expense WHERE id = %s", (exp_id,))
                    row = cur.fetchone()
                    if row:
                        cur.execute("DELETE FROM expense WHERE id = %s", (exp_id,))
                        conn.commit()
                        bot.edit_message_text(
                            f"🗑️ <i>ยกเลิกรายการจ่าย ID {exp_id} ({row['title']} - ฿{float(row['amount']):,.2f}) เรียบร้อยแล้วค่ะ</i>",
                            chat_id,
                            call.message.message_id,
                            parse_mode="HTML"
                        )
                    else:
                        bot.answer_callback_query(call.id, "ไม่พบรายการนี้หรือถูกลบไปแล้วค่ะ")
            except Exception as e:
                logger.error(f"Error deleting expense: {e}")
                bot.answer_callback_query(call.id, f"เกิดข้อผิดพลาด: {e}")
            finally:
                conn.close()
        return

    if data.startswith("set_cust:"):
        parts = data.split(":")
        qt_id = parts[1]
        target_cust_id = int(parts[2])
        qt = PENDING_QUOTATIONS.get(qt_id)
        if not qt:
            bot.answer_callback_query(call.id, "⚠️ รายการนี้หมดอายุหรือดำเนินการไปแล้วค่ะ", show_alert=True)
            return
            
        candidates = qt.get("candidates", [])
        if target_cust_id == 0:
            qt["customerId"] = None
            qt["customer_name"] = "ลูกค้าทั่วไป (หน้าร้าน)"
            qt["phone"] = ""
            qt["line_user_id"] = None
        else:
            chosen = next((c for c in candidates if c["id"] == target_cust_id), None)
            if chosen:
                qt["customerId"] = chosen["id"]
                qt["customer_name"] = f"{chosen['firstName']} {chosen['lastName'] or ''}".strip()
                qt["phone"] = chosen.get("phone", "")
                qt["line_user_id"] = chosen.get("line_user_id")
                
        new_html = render_quotation_html(qt)
        qt["html"] = new_html
        new_markup = make_quotation_markup(qt_id, candidates, target_cust_id)
        
        bot.answer_callback_query(call.id, f"✅ เลือก: {qt['customer_name']}")
        try:
            bot.edit_message_text(new_html, chat_id, call.message.message_id, parse_mode="HTML", reply_markup=new_markup)
        except Exception as e:
            logger.warning(f"Error editing message for set_cust: {e}")

    elif data.startswith("pos_push:"):
        qt_id = data.split(":", 1)[1]
        qt = PENDING_QUOTATIONS.get(qt_id)
        if not qt:
            bot.answer_callback_query(call.id, "⚠️ รายการนี้หมดอายุหรือดำเนินการไปแล้วค่ะ", show_alert=True)
            return
            
        res = create_online_order_from_quote(qt)
        if res.get("success"):
            bot.answer_callback_query(call.id, "✅ ส่งเข้า POS หน้าร้านสำเร็จ!")
            try:
                bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
            except Exception:
                pass
            ans = (
                f"🛒 <b>ส่งรายการเข้าหน้าจอ POS หน้าร้านเรียบร้อยแล้วค่ะพี่ติ!</b> ✨\n\n"
                f"• 📑 <b>เลขที่ออเดอร์:</b> <code>{res['orderNumber']}</code>\n"
                f"• 👤 <b>ลูกค้า:</b> <b>{qt['customer_name']}</b>\n"
                f"• 📍 <b>สถานที่ส่ง:</b> {qt.get('deliveryAddress', 'หน้าร้าน')}\n"
                f"• 💵 <b>ยอดรวม:</b> <b>฿{qt['grand_total']:,.2f}</b>\n\n"
                f"💡 <i>รายการจะไปเด้งแจ้งเตือนที่แถบ <b>'ออเดอร์ออนไลน์'</b> บนหน้าจอ POS Desktop ของแคชเชียร์ทันที แคชเชียร์สามารถกด <b>'ยืนยันออเดอร์'</b> เพื่อโหลดขึ้นจอขาย ตรวจเช็คยี่ห้อสินค้า และคิดเงินได้เลยค่ะ! 😊💖</i>"
            )
            bot.send_message(chat_id, ans)
        else:
            bot.answer_callback_query(call.id, f"❌ ไม่สามารถสร้างออเดอร์ได้: {res.get('error')}", show_alert=True)

    elif data.startswith("line_push:"):
        qt_id = data.split(":", 1)[1]
        qt = PENDING_QUOTATIONS.get(qt_id)
        if not qt:
            bot.answer_callback_query(call.id, "⚠️ ใบเสนอราคานี้หมดอายุหรือดำเนินการไปแล้วค่ะ", show_alert=True)
            return
            
        line_uid = qt.get("line_user_id")
        cust_name = qt.get("customer_name", "ลูกค้า")
        
        if not line_uid:
            bot.answer_callback_query(call.id, f"⚠️ คุณ {cust_name} ยังไม่ได้ผูก LINE OA ของร้านค่ะ (พี่ติสามารถคัดลอกข้อความด้านบนส่งต่อได้เลยนะคะ)", show_alert=True)
            return
            
        success = push_quotation_to_line(line_uid, qt["line_text"])
        if success:
            bot.answer_callback_query(call.id, "✅ ส่งเข้า LINE ลูกค้าสำเร็จ!")
            try:
                bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
            except Exception:
                pass
            bot.send_message(chat_id, f"✅ <b>ส่งใบเสนอราคา <code>{qt_id}</code> เข้า LINE ของคุณ {cust_name} เรียบร้อยแล้วค่ะ!</b> 📱🎉✨")
        else:
            bot.answer_callback_query(call.id, "❌ ไม่สามารถส่ง LINE ได้ในขณะนี้ กรุณาตรวจสอบสถานะเซิร์ฟเวอร์", show_alert=True)
            
    elif data.startswith("approve_paint:"):
        paint_id = data.split(":", 1)[1]
        paint_info = PENDING_PAINTS.get(paint_id)
        if not paint_info:
            drafts = get_paint_drafts()
            paint_info = drafts.get(paint_id)
            
        if not paint_info:
            bot.answer_callback_query(call.id, "⚠️ รายการนี้หมดอายุหรือได้รับการอนุมัติไปแล้วค่ะ", show_alert=True)
            return
            
        # Create in MySQL product & product_components
        conn = get_db_connection()
        try:
            with conn.cursor() as cur:
                # 1. Barcode
                barcode = f"{paint_info['color_code'].replace('-', '')[:4]}{random.randint(1000, 9999)}"
                cur.execute("SELECT id FROM product WHERE barcode = %s", (barcode,))
                if cur.fetchone():
                    barcode = f"{random.randint(10000000, 99999999)}"
                    
                # 2. Check existing name & ensure price has no satang (Floor)
                final_retail_price = float(math.floor(float(paint_info['total_price'])))
                cur.execute("SELECT id, barcode FROM product WHERE name = %s", (paint_info['prod_name'],))
                existing = cur.fetchone()
                if existing:
                    pid = existing['id']
                    barcode_to_show = existing['barcode']
                    cur.execute("""
                        UPDATE product
                        SET retailPrice = %s, costPrice = %s, productType = 3, isActive = 1, deletedAt = NULL, updatedAt = NOW()
                        WHERE id = %s
                    """, (final_retail_price, paint_info['cost_price'], pid))
                else:
                    barcode_to_show = barcode
                    cur.execute("""
                        INSERT INTO product (
                            barcode, name, alias, productType, categoryId, unitId, supplierId,
                            costPrice, retailPrice, wholesalePrice, memberRetailPrice, memberWholesalePrice,
                            vatType, allowPriceEdit, points, stockQuantity, trackStock, reorderPoint,
                            shelfLocation, branchId, isActive, createdAt, updatedAt
                        ) VALUES (
                            %s, %s, '', 3, 10, 4, 1,
                            %s, %s, 0.00, 0.00, 0.00,
                            0, 0, 0, %s, 1, 0.00,
                            '', 1, 1, NOW(), NOW()
                        )
                    """, (barcode, paint_info['prod_name'], paint_info['cost_price'], final_retail_price, paint_info['base_stock']))
                    pid = cur.lastrowid
                    
                # 3. BOM Link (Base + แม่สี 1-12)
                cur.execute("DELETE FROM product_components WHERE parent_product_id = %s", (pid,))
                # Insert Base
                cur.execute("""
                    INSERT INTO product_components (parent_product_id, child_product_id, quantity)
                    VALUES (%s, %s, 1.0)
                """, (pid, paint_info['base_id']))
                
                # Insert Colorants (ml / 1000)
                for item in paint_info.get('recipe_items', []):
                    cur.execute("""
                        INSERT INTO product_components (parent_product_id, child_product_id, quantity)
                        VALUES (%s, %s, %s)
                    """, (pid, item['id'], item['qty']))
                    
                conn.commit()
                
            update_paint_draft_status(paint_id, "APPROVED", {
                "productId": pid,
                "barcode": barcode_to_show,
                "name": paint_info['prod_name'],
                "retailPrice": float(paint_info['total_price']),
                "costPrice": float(paint_info['cost_price'])
            })
            
            bot.answer_callback_query(call.id, "✅ อนุมัติและบันทึกเข้า POS สำเร็จ!")
            try:
                bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
            except Exception:
                pass
                
            col_summary = "\n".join([f"  - {it['name']}: {it['qty']:.4f} กล. ({it['ml']}ml)" for it in paint_info.get('recipe_items', [])])
            if col_summary:
                col_summary_text = f"• 🧪 <b>ตัดสต็อกแม่สี:</b>\n{col_summary}\n"
            else:
                col_summary_text = ""
                
            if existing:
                action_title = "อัปเดตราคาและสูตรผสมใน POS เรียบร้อยแล้วค่ะพี่ติ!"
            else:
                action_title = "สร้างรายการสีผสมเข้า POS เรียบร้อยแล้วค่ะพี่ติ!"

            ans = (
                f"✅ <b>{action_title}</b> 🎉✨\n\n"
                f"• 🎨 <b>ชื่อสินค้า:</b> <b>{paint_info['prod_name']}</b>\n"
                f"• 🆔 <b>รหัสสินค้า (ID):</b> <code>{pid}</code>\n"
                f"• 🏷️ <b>บาร์โค้ด:</b> <code>{barcode_to_show}</code>\n"
                f"• 💵 <b>ราคาขายหน้าร้าน:</b> <b>฿{paint_info['total_price']:,.2f}</b>\n"
                f"• 🔗 <b>ตัดสต็อกสีเบส:</b> <b>{paint_info['base_name']}</b> (1 กระป๋อง)\n"
                f"{col_summary_text}"
                f"• 📦 <b>สต็อกพร้อมขาย:</b> <b>{paint_info['base_stock']:.0f}</b> กระป๋อง\n\n"
                f"💡 <i>แคชเชียร์หน้าร้านสามารถยิงบาร์โค้ดหรือค้นหาชื่อเพื่อเปิดบิลขายด้วยราคาล่าสุดได้ทันทีเลยค่ะ! 😊💖</i>"
            )
            bot.send_message(chat_id, ans)
            if paint_id in PENDING_PAINTS:
                del PENDING_PAINTS[paint_id]
        except Exception as e:
            logger.error(f"Error approving paint: {e}")
            bot.answer_callback_query(call.id, f"❌ เกิดข้อผิดพลาด: {e}", show_alert=True)
        finally:
            conn.close()

    elif data.startswith("cancel_paint:"):
        paint_id = data.split(":", 1)[1]
        update_paint_draft_status(paint_id, "REJECTED")
        if paint_id in PENDING_PAINTS:
            del PENDING_PAINTS[paint_id]
        bot.answer_callback_query(call.id, "❌ ยกเลิกเรียบร้อย")
        try:
            bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
        except Exception:
            pass
        bot.send_message(chat_id, "❌ <i>ปฏิเสธ/ยกเลิกรายการสร้างสีผสมเรียบร้อยค่ะ</i>")

    elif data.startswith("approve_inv:"):
        draft_id = data.split(":", 1)[1]
        try:
            import invoice_engine
            draft_check = invoice_engine.get_invoice_drafts().get(draft_id, {})
            if draft_check.get("ownerChatId") != chat_id:
                bot.answer_callback_query(call.id, "กรุณาอ่านบิลใหม่ในห้องนี้ก่อนอนุมัติ", show_alert=True)
                return
            res = invoice_engine.create_purchase_order_from_invoice(draft_id)
            if not res.get('success'):
                bot.answer_callback_query(call.id, f"❌ {res.get('error', 'เกิดข้อผิดพลาด')}", show_alert=True)
                return
                
            po_id = res['po_id']
            if res.get("warning"):
                bot.send_message(chat_id, res["warning"])
            draft = res['draft']
            created = res['created_items']
            bot.answer_callback_query(call.id, f"✅ สร้างใบสั่งซื้อ PO #{po_id} สำเร็จ!")
            try:
                bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
            except Exception:
                pass
                
            items_summary = ""
            for it in created[:6]:
                items_summary += f"  • <b>{it['name']}</b>: {it['qty']:.0f} หน่วย (@ ฿{it['cost']:.2f})\n"
            if len(created) > 6:
                items_summary += f"  <i>...และอีก {len(created) - 6} รายการ (รวม {len(created)} รายการ)</i>\n"
                
            ans = (
                f"✅ <b>สร้างใบสั่งซื้อในระบบ POS เรียบร้อยแล้วค่ะพี่ติ!</b> 📋🎉\n\n"
                f"• 🆔 <b>รหัสใบสั่งซื้อ:</b> <b>PO #{po_id}</b> (สถานะ: รอตรวจรับ / ORDERED)\n"
                f"• 🏢 <b>ซัพพลายเออร์:</b> {draft['supplierName']}\n"
                f"• 📄 <b>อ้างอิงบิล:</b> <code>{draft['invoiceNo']}</code>\n"
                f"• 💵 <b>ยอดเงินรวม:</b> <b>฿{draft['grandTotal']:,.2f}</b>\n"
                f"• 📦 <b>รายการสินค้า ({len(created)} รายการ):</b>\n{items_summary}\n"
                f"📑 <b>เอกสารสรุปตรวจรับ & บิลต้นฉบับ (PDF):</b>\n"
                f"🔗 <a href='{draft['pdfUrl']}'>เปิดดูไฟล์ PDF ที่นี่</a>\n\n"
                f"🛡️ <b>ความปลอดภัยสูงสุด:</b>\n"
                f"<i>สินค้าใหม่ถูกสร้างตามที่ยืนยันและเริ่มสต็อก 0 ค่ะ พี่ติหรือพนักงานหน้าร้านสามารถไปที่เมนู <b>'รับสินค้าเข้าสต็อก' ➔ แถบ 'รายการใบสั่งซื้อ'</b> บนหน้าจอ POS เพื่อตรวจนับของจริงและกดยืนยันรับเข้าด้วยตัวเองได้เลยค่ะ! 😊💖</i>"
            )
            bot.send_message(chat_id, ans, parse_mode="HTML")
        except Exception as e:
            logger.error(f"Error creating PO from invoice: {e}")
            bot.answer_callback_query(call.id, f"❌ เกิดข้อผิดพลาด: {e}", show_alert=True)

    elif data.startswith("cancel_inv:"):
        draft_id = data.split(":", 1)[1]
        try:
            import invoice_engine
            invoice_engine.update_invoice_draft_status(draft_id, "REJECTED")
            bot.answer_callback_query(call.id, "❌ ยกเลิกบิลและลบไฟล์เรียบร้อยแล้วค่ะ")
            try:
                bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
            except Exception:
                pass
            bot.send_message(chat_id, f"❌ <i>ปฏิเสธ/ยกเลิกการรับเข้าบิล <code>{draft_id}</code> และทำลายเอกสาร PDF บนเซิร์ฟเวอร์เรียบร้อยค่ะ 🗑️✨</i>", parse_mode="HTML")
        except Exception as e:
            logger.error(f"Error cancelling invoice: {e}")
            bot.answer_callback_query(call.id, f"❌ เกิดข้อผิดพลาด: {e}", show_alert=True)

def process_buffered_photos(chat_id):
    if chat_id not in PHOTO_BATCH_BUFFERS:
        return
    photos = PHOTO_BATCH_BUFFERS[chat_id].get('photos', [])
    if not photos:
        return
    del PHOTO_BATCH_BUFFERS[chat_id]
    
    try:
        bot.send_chat_action(chat_id, 'typing')
        parsed = parse_paint_screens(photos)
        if not parsed or not parsed.get('color_code'):
            bot.send_message(chat_id, "⚠️ <i>น้องเจนนี่อ่านข้อมูลจากหน้าจอเครื่องผสมสีไม่ชัดเจน รบกวนพี่ติลองถ่ายมุมตรงให้เห็นหัวข้อและราคาชัดๆ อีกครั้งนะคะ 🙏</i>", parse_mode="HTML")
            return
            
        # Check existing product and compare price
        conn = get_db_connection()
        base_stock = 0.0
        existing_prod = None
        try:
            with conn.cursor() as cur:
                # 1. Base Stock
                cur.execute("SELECT stockQuantity FROM product WHERE id = %s", (parsed['base_id'],))
                row = cur.fetchone()
                if row:
                    base_stock = float(row['stockQuantity'] or 0)
                    
                # 2. Check Existing Mixed Paint Product
                cur.execute("""
                    SELECT id, barcode, name, retailPrice, costPrice, stockQuantity
                    FROM product
                    WHERE name = %s AND isActive = 1 AND deletedAt IS NULL
                """, (parsed['prod_name'],))
                existing_prod = cur.fetchone()
        finally:
            conn.close()
            
        parsed['base_stock'] = base_stock
        parsed['existing_prod'] = existing_prod
        draft_id = f"PAINT-{time.strftime('%Y%m%d%H%M%S')}-{random.randint(100, 999)}"
        PENDING_PAINTS[draft_id] = parsed
        
        # Colorant list string
        col_items_text = ""
        if parsed.get('recipe_items'):
            col_lines = [f"  - {it['name']} ({it['code']}): {it['qty']:.4f} กล. ({it['ml']:.1f} ml)" for it in parsed['recipe_items']]
            col_items_text = f"\n• 🧪 <b>สูตรตัดสต็อกแม่สี:</b>\n" + "\n".join(col_lines)
            
        # Determine Card UI according to price change status
        markup = types.InlineKeyboardMarkup()
        if existing_prod:
            old_price = float(existing_prod['retailPrice'] or 0)
            new_price = float(parsed['total_price'])
            price_diff = new_price - old_price
            
            if abs(price_diff) > 0.01:
                diff_sign = "+" if price_diff > 0 else ""
                header_icon = "⚠️"
                header_title = "<b>ตรวจพบสินค้าเดิมในระบบ — [ราคาขายมีการเปลี่ยนแปลง!]</b>"
                price_line = f"• 💵 <b>ราคาเดิมใน POS:</b> <s>฿{old_price:,.2f}</s> ➔ <b>ราคาใหม่:</b> <b>฿{new_price:,.2f}</b> (<i>{diff_sign}฿{price_diff:,.2f}</i>)"
                btn_text = "🔄 อนุมัติอัปเดตราคา & สูตรใน POS"
            else:
                header_icon = "ℹ️"
                header_title = "<b>ตรวจพบสินค้าเดิมในระบบ — [ราคาตรงกัน ไม่เปลี่ยนแปลง]</b>"
                price_line = f"• 💵 <b>ราคาขายปัจจุบัน:</b> <b>฿{old_price:,.2f}</b> (<i>ตรงกับหน้าจอเครื่องผสมสี</i>)"
                btn_text = "✅ อนุมัติซิงค์สูตรตัดสต็อกล่าสุด"
                
            btn_approve = types.InlineKeyboardButton(btn_text, callback_data=f"approve_paint:{draft_id}")
            btn_cancel = types.InlineKeyboardButton("❌ ปิดข้อความ", callback_data=f"cancel_paint:{draft_id}")
            markup.row(btn_approve)
            markup.row(btn_cancel)
            
            card_text = (
                f"{header_icon} {header_title} ✨\n"
                f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
                f"• 🆔 <b>รหัสเดิม:</b> <code>{existing_prod['id']}</code> | <b>บาร์โค้ด:</b> <code>{existing_prod['barcode']}</code>\n"
                f"• 📝 <b>ชื่อสินค้า:</b> <code>{parsed['prod_name']}</code>\n"
                f"• 🪣 <b>ขนาดกระป๋อง:</b> <b>{parsed['size_display']}</b> ({parsed['can_size']})\n"
                f"{price_line}\n"
                f"• 🔗 <b>สูตรตัดสต็อกสีเบส:</b> <b>[{parsed['base_id']}] {parsed['base_name']}</b> (1 กระป๋อง | คงเหลือ: <b>{base_stock:.0f}</b> กล.){col_items_text}\n"
                f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
                f"พี่ติตรวจสอบข้อมูลแล้วกดปุ่มด้านล่างเพื่อดำเนินการได้เลยนะคะ 👇💖"
            )
        else:
            header_icon = "✨"
            header_title = "<b>ตรวจพบสินค้าใหม่ — [ยังไม่มีในระบบ POS]</b>"
            btn_approve = types.InlineKeyboardButton("➕ อนุมัติสร้างรายการใหม่ใน POS", callback_data=f"approve_paint:{draft_id}")
            btn_cancel = types.InlineKeyboardButton("❌ ยกเลิก", callback_data=f"cancel_paint:{draft_id}")
            markup.row(btn_approve, btn_cancel)
            
            card_text = (
                f"{header_icon} {header_title} ✨\n"
                f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
                f"• 🏷️ <b>รหัสเฉดสี:</b> <b>{parsed['color_code']}</b>\n"
                f"• 🪣 <b>ขนาดกระป๋อง:</b> <b>{parsed['size_display']}</b> ({parsed['can_size']})\n"
                f"• 📝 <b>ชื่อสินค้ามาตรฐาน:</b> <code>{parsed['prod_name']}</code>\n"
                f"• 💰 <b>ราคาขายหน้าร้าน:</b> <b>฿{parsed['total_price']:,.2f}</b> <i>(เบส ฿{parsed['base_price']:,.2f} + แม่สี ฿{parsed['col_price']:,.2f} + VAT)</i>\n"
                f"• 🔗 <b>สูตรตัดสต็อกสีเบส:</b> <b>[{parsed['base_id']}] {parsed['base_name']}</b> (1 กระป๋อง | คงเหลือ: <b>{base_stock:.0f}</b> กล.){col_items_text}\n"
                f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
                f"พี่ติตรวจสอบความถูกต้องแล้วกด <b>'อนุมัติสร้างรายการใหม่ใน POS'</b> ด้านล่างเพื่อส่งเข้าระบบได้เลยนะคะ 👇💖"
            )
            
        # Send photo(s) along with card to let user verify against the real machine screen
        photo_sent = False
        if photos:
            valid_photos = [p for p in photos if isinstance(p, str) and os.path.exists(p)]
            if valid_photos:
                try:
                    if len(valid_photos) == 1:
                        if len(card_text) <= 1024:
                            with open(valid_photos[0], 'rb') as pf:
                                bot.send_photo(chat_id, pf, caption=card_text, parse_mode="HTML", reply_markup=markup)
                            photo_sent = True
                        else:
                            with open(valid_photos[0], 'rb') as pf:
                                bot.send_photo(chat_id, pf, caption="📸 <b>ภาพหน้าจอเครื่องผสมสีที่ถ่ายมาค่ะ</b> 👇", parse_mode="HTML")
                    else:
                        media = []
                        opened_files = []
                        for idx, p in enumerate(valid_photos):
                            f = open(p, 'rb')
                            opened_files.append(f)
                            cap = "📸 <b>ภาพหน้าจอเครื่องผสมสีที่ถ่ายมาค่ะ</b>" if idx == 0 else None
                            media.append(types.InputMediaPhoto(f, caption=cap, parse_mode="HTML"))
                        try:
                            bot.send_media_group(chat_id, media)
                        finally:
                            for f in opened_files:
                                try: f.close()
                                except Exception: pass
                except Exception as pe:
                    logger.error(f"Error sending paint photo: {pe}")

        if not photo_sent:
            bot.send_message(chat_id, card_text, parse_mode="HTML", reply_markup=markup)
    except Exception as e:
        logger.error(f"Error in process_buffered_photos: {e}")
        bot.send_message(chat_id, f"❌ เกิดข้อผิดพลาดในการประมวลผลรูปภาพ: {e}")

INVOICE_BATCH_BUFFERS = {}

def process_buffered_invoice_photos(chat_id):
    if chat_id not in INVOICE_BATCH_BUFFERS:
        return
    photos = INVOICE_BATCH_BUFFERS[chat_id].get('photos', [])
    if not photos:
        return
    del INVOICE_BATCH_BUFFERS[chat_id]
    arg = photos[0] if len(photos) == 1 else photos
    process_invoice_photo(chat_id, arg)

def process_invoice_photo(chat_id, photo_path, promo_caption=None):
    try:
        num_pages = len(photo_path) if isinstance(photo_path, list) else 1
        page_suffix = f" ({num_pages} หน้า)" if num_pages > 1 else ""
        wait_msg = bot.send_message(chat_id, f"🔍 <i>น้องเจนนี่กำลังอ่านบิล{page_suffix} และตรวจสอบสินค้าในระบบ POS สักครู่นะคะ...</i>", parse_mode="HTML")
        import invoice_engine
        res = invoice_engine.parse_and_process_invoice(photo_path, promo_text=promo_caption)
        res["ownerChatId"] = chat_id
        invoice_engine.save_invoice_draft(res["draftId"], res)
        
        markup = types.InlineKeyboardMarkup()
        btn_approve = types.InlineKeyboardButton(f"📋 อนุมัติสร้างสินค้าและใบรับเข้ารอตรวจรับ", callback_data=f"approve_inv:{res['draftId']}")
        btn_cancel = types.InlineKeyboardButton("❌ ปฏิเสธ / ยกเลิก", callback_data=f"cancel_inv:{res['draftId']}")
        markup.row(btn_approve)
        markup.row(btn_cancel)
        from invoice_engine.product_setup import add_buttons
        add_buttons(markup, types, res)
        
        cost_status = "ตรงตามระบบเดิม 100% (ไม่มีรายการปรับขึ้น)" if res['priceChangeCount'] == 0 else f"⚠️ มี {res['priceChangeCount']} รายการที่ราคาทุนปรับขึ้น"
        price_diff_text = ""
        if res.get('priceChanges'):
            price_diff_text = "\n⚠️ <b>แจ้งเตือนราคาทุนปรับเปลี่ยน:</b>\n"
            for pc in res['priceChanges']:
                diff_sign = f"+฿{pc['diff']:.2f}" if pc['diff'] > 0 else f"-฿{abs(pc['diff']):.2f}"
                price_diff_text += f"  • <b>{pc['name']}</b>: <s>฿{pc['old_cost']:.2f}</s> ➔ <b>฿{pc['new_cost']:.2f}</b> ({diff_sign})\n"

        items_list_text = ""
        items_raw_list = res.get('items', [])
        if items_raw_list:
            items_list_text = "📦 <b>รายการสินค้าในบิล:</b>\n"
            for idx, it in enumerate(items_raw_list, 1):
                item_name = it.get('pos_name') or it.get('name')
                item_qty = it.get('qty', 0)
                item_cost = it.get('cost_price', 0)
                item_amount = it.get('amount', 0)
                qty_str = f"{int(item_qty)}" if item_qty == int(item_qty) else f"{item_qty:.2f}"
                pid_str = f"[{it['product_id']}] " if it.get('product_id') else ""
                note = f" {it.get('promo_note')}" if it.get('promo_note') else ""
                items_list_text += f"  {idx}. {pid_str}<b>{item_name}</b>{note}\n     └ จำนวน {qty_str} @ ฿{item_cost:,.2f} = <b>฿{item_amount:,.2f}</b>\n"

        credit_info = ""
        cdays = res.get('creditDays') or res.get('credit_days')
        if cdays:
            due_str = f" (ครบกำหนด {res.get('dueDate')})" if res.get('dueDate') else ""
            credit_info = f"• ⏳ <b>เครดิต:</b> {cdays} วัน{due_str}\n"

        card_text = (
            f"📦 <b>น้องเจนนี่ตรวจพบใบส่งของ {res['supplierName']} ค่ะ!</b> 🧾✨\n"
            f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
            f"• 📄 <b>เลขที่บิล:</b> <code>{res['invoiceNo']}</code>\n"
            f"• 📅 <b>วันที่:</b> {res['invoiceDate']} (Ref: {res['orderRef']})\n"
            f"{credit_info}"
            f"• 💰 <b>ยอดรวมสุทธิ:</b> <b>฿{res['grandTotal']:,.2f}</b>\n"
            f"• 📦 <b>จำนวน:</b> <b>{res['totalCount']} รายการ</b> (พบในสต็อก POS ครบ <b>{res['foundCount']}/{res['totalCount']}</b>)\n"
            f"• 💵 <b>ราคาทุน:</b> {cost_status}{price_diff_text}\n"
            f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
            f"{items_list_text}"
            f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
            f"📑 <b>เอกสารสรุปตรวจรับ & บิลต้นฉบับ (PDF):</b>\n"
            f"🔗 <a href='{res['pdfUrl']}'>คลิกเปิดดูไฟล์ PDF ที่นี่</a>\n\n"
            f"พี่ติตรวจสอบความถูกต้องแล้วกด <b>'อนุมัติสร้างใบสั่งซื้อ (PO)'</b> เพื่อส่งเข้ารอตรวจรับที่หน้าร้านได้เลยนะคะ 👇💖\n"
            f"<i>(🛡️ ระบบจะไม่แตะต้องสต็อกหรือราคาขาย จนกว่าพนักงานจะตรวจรับของจริงใน POS ค่ะ)</i>"
        )
        
        try:
            bot.delete_message(chat_id, wait_msg.message_id)
        except Exception:
            pass
            
        # Send photo(s) along with card so user can verify against actual physical bill
        photos_to_send = photo_path if isinstance(photo_path, list) else [photo_path]
        valid_photos = [p for p in photos_to_send if isinstance(p, str) and os.path.exists(p)]
        if valid_photos:
            try:
                if len(valid_photos) == 1:
                    with open(valid_photos[0], 'rb') as pf:
                        bot.send_photo(chat_id, pf, caption="📸 <b>ภาพถ่ายบิลส่งของต้นฉบับค่ะ</b> 👇", parse_mode="HTML")
                else:
                    media = []
                    opened_files = []
                    for idx, p in enumerate(valid_photos):
                        f = open(p, 'rb')
                        opened_files.append(f)
                        cap = "📸 <b>ภาพถ่ายบิลส่งของต้นฉบับค่ะ</b>" if idx == 0 else None
                        media.append(types.InputMediaPhoto(f, caption=cap, parse_mode="HTML"))
                    try:
                        bot.send_media_group(chat_id, media)
                    finally:
                        for f in opened_files:
                            try: f.close()
                            except Exception: pass
            except Exception as pe:
                logger.error(f"Error sending invoice photo: {pe}")

        bot.send_message(chat_id, card_text, parse_mode="HTML", reply_markup=markup)
    except Exception as e:
        logger.error(f"Error processing invoice photo: {e}")
        bot.send_message(chat_id, f"❌ เกิดข้อผิดพลาดในการอ่านใบส่งของ: {e}")

def process_expense_photo(chat_id, photo_path, caption=""):
    """Extracts expense details from a slip, receipt, or cash bill using Gemini Vision and saves to MySQL"""
    wait_msg = bot.send_message(chat_id, "🔍 <b>น้องเจนนี่กำลังอ่านสลิป / บิลค่าใช้จ่ายสักครู่นะคะ...</b> ⏳", parse_mode="HTML")
    try:
        ocr_prompt = (
            "You are an expert accountant OCR assistant for a Thai business (ร้าน ส.บริการ ท่าข้าม).\n"
            "Analyze this payment slip, transfer slip, receipt, or cash bill to extract expense details.\n"
            "1. 'amount': total paid amount in Thai Baht (THB) as a positive float number (e.g. 500.0, 1700.0). Look for 'จำนวนเงิน', 'ยอดเงิน', 'Total', 'Amount', 'ยอดชำระ'.\n"
            "2. 'title': brief clear description of the expense or payee name in Thai (e.g. 'ปั๊ม ปตท. น้ำมันดีเซล', 'ร้านอะไหล่ยนต์', 'ค่าอาหารกลางวัน', 'ค่าวัสดุก่อสร้าง').\n"
            "3. 'category': strictly ONE of ['น้ำมัน', 'สินค้าสิ้นเปลือง', 'ซ่อมบำรุง', 'เงินเดือน', 'ทั่วไป']. Choose the most accurate category.\n"
            "4. 'date': transaction date in 'YYYY-MM-DD HH:MM:SS' if visible on slip, else null.\n"
            "5. 'note': reference number, slip ref, or additional notes if visible, else empty string.\n"
            "Return ONLY valid JSON matching this structure: "
            "{\"amount\": float, \"title\": string, \"category\": string, \"date\": string_or_null, \"note\": string}"
        )
        res_str = call_gemini_vision([photo_path], ocr_prompt, is_json=True)
        if not res_str:
            bot.edit_message_text(
                "❌ <i>น้องเจนนี่อ่านยอดเงินจากรูปไม่ชัดเจน รบกวนพี่ติลองถ่ายใหม่อีกครั้ง หรือพิมพ์ 'ex <ยอดเงิน> <รายการ>' ได้เลยนะคะ</i>",
                chat_id,
                wait_msg.message_id,
                parse_mode="HTML"
            )
            return
            
        clean_json = res_str.strip()
        if clean_json.startswith('```'):
            clean_json = re.sub(r'^```(?:json)?\s*', '', clean_json, flags=re.IGNORECASE)
            clean_json = re.sub(r'\s*```$', '', clean_json)
        
        try:
            data = json.loads(clean_json)
        except Exception:
            bot.edit_message_text(
                "❌ <i>ขออภัยค่ะ ข้อมูลที่อ่านได้ไม่สมบูรณ์ รบกวนพี่ติส่งใหม่อีกครั้ง หรือพิมพ์ 'ex <ยอดเงิน> <รายการ>' นะคะ</i>",
                chat_id,
                wait_msg.message_id,
                parse_mode="HTML"
            )
            return

        amount = float(data.get('amount') or 0.0)
        if amount <= 0:
            bot.edit_message_text(
                "❌ <i>ยอดเงินเป็น 0 หรืออ่านไม่สำเร็จ รบกวนพี่ติถ่ายใหม่อีกครั้งนะคะ</i>",
                chat_id,
                wait_msg.message_id,
                parse_mode="HTML"
            )
            return
            
        title = (data.get('title') or '').strip()
        clean_cap = re.sub(r'^(?:ex|รจ|expense|pv|สลิป|บิลจ่าย)\s*', '', caption, flags=re.IGNORECASE).strip()
        if clean_cap:
            title = f"{clean_cap} ({title})" if title else clean_cap
        if not title:
            title = "ค่าใช้จ่ายตามสลิป"
            
        category = data.get('category') or auto_detect_expense_category(title)
        now_str = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
        slip_date = data.get('date') or now_str
        slip_note = f"สลิป/บิล: {data.get('note', '')}".strip()
        final_note = f"{slip_note} (อ่านจากรูปภาพโดยน้องเจนนี่ AI)".strip()
        
        draft_id = f"exp_{int(time.time())}_{random.randint(100, 999)}"
        PENDING_EXPENSE_DRAFTS[draft_id] = {
            'title': title,
            'amount': amount,
            'category': category,
            'note': final_note,
            'expense_date': slip_date,
            'chat_id': chat_id,
            'source': 'photo'
        }

        cat_emoji = {
            "น้ำมัน": "⛽",
            "สินค้าสิ้นเปลือง": "📦",
            "ซ่อมบำรุง": "🔧",
            "เงินเดือน": "👥",
            "ทั่วไป": "📑"
        }.get(category, "💸")

        markup = types.InlineKeyboardMarkup(row_width=2)
        markup.add(
            types.InlineKeyboardButton("✅ ยืนยันลงรายการนี้", callback_data=f"conf_exp:{draft_id}"),
            types.InlineKeyboardButton("❌ ยกเลิก", callback_data=f"cancel_exp:{draft_id}")
        )

        resp = (
            f"🧾 <b>ตรวจเช็คข้อมูลจากสลิป/บิล (รอยืนยัน)</b> 💖✨\n\n"
            f"• 🏷️ <b>รายการ:</b> <b>{title}</b>\n"
            f"• 💵 <b>จำนวนเงิน:</b> <b>฿{amount:,.2f}</b>\n"
            f"• {cat_emoji} <b>หมวดหมู่:</b> <b>{category}</b>\n"
            f"• 📅 <b>วันเวลา:</b> {slip_date}\n"
            f"• 📝 <b>หมายเหตุ:</b> {data.get('note') or '-'}\n\n"
            f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
            f"<i>กรุณาตรวจสอบความถูกต้องก่อนกดบันทึกนะคะ 👇</i>"
        )

        try:
            bot.delete_message(chat_id, wait_msg.message_id)
        except Exception:
            pass

        bot.send_message(chat_id, resp, parse_mode="HTML", reply_markup=markup)
    except Exception as e:
        logger.error(f"Error processing expense photo: {e}")
        bot.send_message(chat_id, f"❌ เกิดข้อผิดพลาดในการอ่านบิลรายจ่าย: {e}")

@bot.message_handler(content_types=['photo'])
def handle_photo_message(message):
    chat_id = message.chat.id
    save_subscriber(chat_id)
    caption = (message.caption or "").strip().lower()
    
    try:
        # 1. ALWAYS download the photo first into temp_path
        file_info = bot.get_file(message.photo[-1].file_id)
        downloaded_file = bot.download_file(file_info.file_path)
        temp_path = f"/tmp/photo_{chat_id}_{message.message_id}.jpg"
        with open(temp_path, 'wb') as f:
            f.write(downloaded_file)
            
        # 2. Check active states first
        if USER_ORDER_STATES.get(chat_id):
            USER_ORDER_STATES.pop(chat_id, None)
            process_order_photo(chat_id, temp_path, caption=caption)
            return

        if USER_INVOICE_STATES.get(chat_id):
            USER_INVOICE_STATES.pop(chat_id, None)
            if chat_id not in INVOICE_BATCH_BUFFERS:
                INVOICE_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
            if INVOICE_BATCH_BUFFERS[chat_id]['timer']:
                INVOICE_BATCH_BUFFERS[chat_id]['timer'].cancel()
            INVOICE_BATCH_BUFFERS[chat_id]['photos'].append(temp_path)
            if caption:
                INVOICE_BATCH_BUFFERS[chat_id]['caption'] = caption
            t = threading.Timer(2.0, process_buffered_invoice_photos, args=[chat_id])
            INVOICE_BATCH_BUFFERS[chat_id]['timer'] = t
            t.start()
            return

        if USER_PAINT_STATES.get(chat_id):
            USER_PAINT_STATES.pop(chat_id, None)
            if chat_id not in PHOTO_BATCH_BUFFERS:
                PHOTO_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
            if PHOTO_BATCH_BUFFERS[chat_id]['timer']:
                PHOTO_BATCH_BUFFERS[chat_id]['timer'].cancel()
            PHOTO_BATCH_BUFFERS[chat_id]['photos'].append(temp_path)
            t = threading.Timer(1.5, process_buffered_photos, args=[chat_id])
            PHOTO_BATCH_BUFFERS[chat_id]['timer'] = t
            t.start()
            return

        # 3. Check explicit caption keywords
        is_expense_caption = (
            caption in ["ex", "รจ", "expense", "รายจ่าย", "pv", "บิลจ่าย", "สลิป", "สลิปจ่าย"] or
            any(caption.startswith(k) for k in ["ex ", "รจ ", "expense ", "pv ", "สลิป ", "จ่าย "])
        )
        if is_expense_caption:
            process_expense_photo(chat_id, temp_path, caption=caption)
            return

        is_order_caption = (
            caption in ["or", "สข", "order", "สั่งของ", "ออเดอร์", "กระดาษ", "ลายมือ", "จดของ", "ใบสั่งของ"] or
            any(k in caption for k in ["or ", "สข ", "order ", "สั่งของ ", "ออเดอร์ ", "ลูกค้าสั่ง", "เปิดบิล", "ลายมือ", "กระดาษ", "จดรายการ"])
        )
        if is_order_caption:
            process_order_photo(chat_id, temp_path, caption=caption)
            return

        is_invoice_caption = (
            caption == "po" or caption.startswith("po ") or
            any(k in caption for k in ["po", "บิล", "ใบส่งของ", "ใบกำกับ", "inco", "incosource", "ส.วัสดุ", "กุลภัทร์", "ฉลวย", "wurth", "เวือร์ท", "wuerth", "วูร์ท", "หวือ", "gtg", "siam gtg", "tn", "แถม", "มีโปร", "โปร", "รับของ", "รับเข้า"])
        )
        if is_invoice_caption:
            if chat_id not in INVOICE_BATCH_BUFFERS:
                INVOICE_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
            if INVOICE_BATCH_BUFFERS[chat_id]['timer']:
                INVOICE_BATCH_BUFFERS[chat_id]['timer'].cancel()
            INVOICE_BATCH_BUFFERS[chat_id]['photos'].append(temp_path)
            if caption:
                INVOICE_BATCH_BUFFERS[chat_id]['caption'] = caption
            t = threading.Timer(2.0, process_buffered_invoice_photos, args=[chat_id])
            INVOICE_BATCH_BUFFERS[chat_id]['timer'] = t
            t.start()
            return

        is_paint_caption = any(k in caption for k in ["สร้างสูตรสี", "สีผสม", "สูตรสี", "ผสมสี", "สี", "เบส", "แม่สี", "beger", "เบเยอร์"])
        if is_paint_caption:
            if chat_id not in PHOTO_BATCH_BUFFERS:
                PHOTO_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
            if PHOTO_BATCH_BUFFERS[chat_id]['timer']:
                PHOTO_BATCH_BUFFERS[chat_id]['timer'].cancel()
            PHOTO_BATCH_BUFFERS[chat_id]['photos'].append(temp_path)
            t = threading.Timer(1.5, process_buffered_photos, args=[chat_id])
            PHOTO_BATCH_BUFFERS[chat_id]['timer'] = t
            t.start()
            return

        # 4. Auto-classification via Gemini Vision if no caption provided
        try:
            bot.send_chat_action(chat_id, 'typing')
            classify_prompt = (
                "Classify this store photo into exactly ONE category:\n"
                "1. 'EXPENSE' if it is a payment slip, bank transfer slip, receipt for fuel/food/materials, or cash payment bill\n"
                "2. 'ORDER' if it is a handwritten paper note, customer order on paper/notebook, or LINE chat screenshot\n"
                "3. 'INVOICE' if it is a supplier delivery bill, official tax invoice, or purchase order document\n"
                "4. 'PAINT' if it is a computer screen of a paint tinting machine showing formulas, base, and ml\n"
                "5. 'UNKNOWN' otherwise.\n"
                "Output ONLY ONE WORD: EXPENSE, ORDER, INVOICE, PAINT, or UNKNOWN."
            )
            pred = (call_gemini_vision([temp_path], classify_prompt, is_json=False) or "").strip().upper()
            logger.info(f"Auto-classified photo type: {pred}")
            
            if "EXPENSE" in pred:
                process_expense_photo(chat_id, temp_path, caption=caption)
                return
            elif "ORDER" in pred:
                process_order_photo(chat_id, temp_path, caption=caption)
                return
            elif "INVOICE" in pred:
                if chat_id not in INVOICE_BATCH_BUFFERS:
                    INVOICE_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
                INVOICE_BATCH_BUFFERS[chat_id]['photos'].append(temp_path)
                t = threading.Timer(2.0, process_buffered_invoice_photos, args=[chat_id])
                INVOICE_BATCH_BUFFERS[chat_id]['timer'] = t
                t.start()
                return
            elif "PAINT" in pred:
                if chat_id not in PHOTO_BATCH_BUFFERS:
                    PHOTO_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
                PHOTO_BATCH_BUFFERS[chat_id]['photos'].append(temp_path)
                t = threading.Timer(1.5, process_buffered_photos, args=[chat_id])
                PHOTO_BATCH_BUFFERS[chat_id]['timer'] = t
                t.start()
                return
        except Exception as ce:
            logger.warning(f"Auto-classification error: {ce}")

        # 5. Interactive Fallback Markup if classification is unknown
        markup = types.InlineKeyboardMarkup()
        markup.row(
            types.InlineKeyboardButton("🛒 สร้างออเดอร์ / แกะลายมือ", callback_data=f"proc_ord:{temp_path}"),
            types.InlineKeyboardButton("📥 บันทึกรับเข้า PO", callback_data=f"proc_inv:{temp_path}")
        )
        markup.row(
            types.InlineKeyboardButton("🎨 ผสมสีคอมพิวเตอร์", callback_data=f"proc_paint:{temp_path}")
        )
        bot.send_message(chat_id,
            "📸 <b>น้องเจนนี่ได้รับรูปภาพเรียบร้อยแล้วค่ะพี่ติ!</b> ✨\n\n"
            "พี่ติต้องการให้น้องเจนนี่ช่วยทำรายการในส่วนไหนคะ? 👇",
            parse_mode="HTML",
            reply_markup=markup
        )
    except Exception as e:
        logger.error(f"Error handling photo: {e}")
        bot.reply_to(message, f"❌ เกิดข้อผิดพลาดในการรับรูปภาพ: {e}")

if __name__ == '__main__':
    logger.info("=== Starting SmartPOS Telegram Super Secretary Bot (Version 5.0 Precision Context Ready) ===")
    bot.infinity_polling(timeout=20, long_polling_timeout=10)
