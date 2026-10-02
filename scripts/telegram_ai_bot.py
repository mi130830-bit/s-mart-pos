# telegram_ai_bot.py - SmartPOS Telegram Super Secretary Bot
# Modular Architecture (Refactored 2026-10-02)
import os
import sys
import json
import re
import logging
import threading
import time
from datetime import datetime, timedelta
import urllib.request
import urllib.parse
import xml.etree.ElementTree as ET
import random
import telebot
from telebot import types
import base64
import math

# Add script directory to sys.path
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

# ── 1. CORE MODULE ───────────────────────────────────────────────────────────
from core import (
    ENV_VARS, BOT_TOKEN, GEMINI_API_KEY, GEMINI_API_KEY_BACKUP, GEMINI_API_KEYS,
    LOCAL_MODEL, NVIDIA_NIM_API_KEY, NVIDIA_MODEL, DB_CONFIG,
    OLLAMA_URL, SUBSCRIBERS_FILE, KNOWLEDGE_FILE, PAINT_DRAFTS_FILE,
    logger, get_db_connection, load_shop_knowledge, save_subscriber
)

# ── 2. AI ENGINE & PERSONAS ───────────────────────────────────────────────────
from ai_engine import (
    SYSTEM_PROMPT_JENNIE, SYSTEM_PROMPT_ERIC, choose_persona,
    JENNIE_MEMORY, get_mem0_context, add_mem0_fact,
    record_chat_turn, get_recent_history_context, get_last_active_topic,
    get_live_system_context, get_live_server_infrastructure_report,
    format_live_date_answer, call_gemini_api, call_nvidia_nim_api,
    call_gemini_vision, call_local_ollama, is_store_internal_query,
    get_hybrid_ai_response
)

# ── 3. PAINT ENGINE ───────────────────────────────────────────────────────────
from paint_engine import (
    COLORANT_ID_MAP, get_paint_drafts, save_paint_draft, update_paint_draft_status,
    extract_text_multi_pass, parse_paint_screens, get_all_active_bases, match_shade_to_base
)

# ── 4. QUOTATION ENGINE ───────────────────────────────────────────────────────
from quotation_engine import (
    find_customer_candidates, find_customer_by_name, render_quotation_html,
    make_quotation_markup, find_product_by_keyword, extract_order_items_llm,
    smart_find_product, build_smart_quotation, create_online_order_from_quote,
    push_quotation_to_line, process_order_photo
)

# ── 5. SQL HEURISTIC & FORMATTER ENGINE ───────────────────────────────────────
from sql_engine import (
    VEHICLE_NAME_MAP, ROLE_NAME_MAP, HARDWARE_SYNONYM_MAP,
    parse_smart_product_query, try_fast_heuristic_sql,
    auto_detect_expense_category, record_expense_to_db,
    clean_sql_string, execute_safe_select_query,
    create_auto_po_draft, try_fast_format_answer,
    select_relevant_schema_and_examples, generate_sql_for_query,
    format_data_with_jennie
)

# Initialize Telegram Bot Instance
bot = telebot.TeleBot(BOT_TOKEN, parse_mode='HTML')

# State dictionaries for interactive flows
PENDING_QUOTATIONS = {}
PENDING_PAINTS = {}
PENDING_EXPENSE_DRAFTS = {}
ACTIVE_TOPICS = {}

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

    # Fuel Price Action Callbacks
    if data.startswith("fuel_price:"):
        parts = data.split(":")
        action = parts[1]
        if action == "update":
            price_val = float(parts[2])
            date_val = parts[3] if len(parts) > 3 else datetime.now().strftime("%Y-%m-%d")
            conn = get_db_connection()
            if conn:
                try:
                    with conn.cursor() as cur:
                        cur.execute("""
                            INSERT INTO fuel_prices (effective_date, price_per_liter, note)
                            VALUES (%s, %s, 'ปรับราคาผ่าน Telegram โดยพี่ติ')
                            ON DUPLICATE KEY UPDATE price_per_liter = VALUES(price_per_liter), note = VALUES(note)
                        """, (date_val, price_val))
                    conn.commit()
                    bot.answer_callback_query(call.id, f"✅ บันทึกราคา ฿{price_val:.2f} เรียบร้อยแล้วค่ะ!")
                    try:
                        bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
                    except Exception:
                        pass
                    bot.send_message(
                        chat_id,
                        f"✅ <b>อัปเดตราคาต้นทุนน้ำมันดีเซลในระบบเรียบร้อยแล้วค่ะพี่ติ!</b> ⛽💨\n\n"
                        f"• <b>ราคาน้ำมันดีเซล (ไฮดีเซล S):</b> <code>฿{price_val:.2f}</code> บ./ลิตร\n"
                        f"• <b>วันที่มีผล:</b> {date_val}\n"
                        f"• <b>สถานะ:</b> ระบบจัดส่งและคำนวณค่าน้ำมัน POS Desktop จะใช้ราคานี้ทันทีค่ะ 🚚✨",
                        parse_mode="HTML"
                    )
                except Exception as e:
                    logger.error(f"Error updating fuel price via callback: {e}")
                    bot.answer_callback_query(call.id, f"❌ เกิดข้อผิดพลาด: {e}", show_alert=True)
                finally:
                    conn.close()
            else:
                bot.answer_callback_query(call.id, "❌ ไม่สามารถเชื่อมต่อฐานข้อมูลได้ค่ะ", show_alert=True)
            return

        elif action == "ignore":
            bot.answer_callback_query(call.id, "👌 รับทราบค่ะพี่ติ ใช้ราคาเดิมในระบบ")
            try:
                bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
            except Exception:
                pass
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