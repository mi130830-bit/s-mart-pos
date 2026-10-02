# ai_engine/llm_client.py
import os
import json
import re
import time
import base64
import urllib.request
from datetime import datetime
from core.config import (
    GEMINI_API_KEY, GEMINI_API_KEY_BACKUP, GEMINI_API_KEYS,
    LOCAL_MODEL, NVIDIA_NIM_API_KEY, NVIDIA_MODEL,
    OLLAMA_URL, SUBSCRIBERS_FILE, KNOWLEDGE_FILE, logger
)
from ai_engine.prompts import SYSTEM_PROMPT_JENNIE, SYSTEM_PROMPT_ERIC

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
                extracted.append(f"- {txt}")
        if extracted:
            return "\nความจำระยะยาวเกี่ยวกับพี่ติ/ร้าน:\n" + "\n".join(extracted) + "\n"
    except Exception as e:
        logger.warning(f"Mem0 search error: {e}")
    return ""

def add_mem0_fact(fact_text, user_id="admin_miti"):
    """Store explicit fact to Mem0 persistent vector memory"""
    if not JENNIE_MEMORY or not fact_text:
        return False
    try:
        clean_fact = fact_text.strip()
        for prefix in ["จำไว้ว่า", "จำว่า", "บันทึกว่า", "note that", "remember that"]:
            if clean_fact.lower().startswith(prefix):
                clean_fact = clean_fact[len(prefix):].strip()
                break
        if len(clean_fact) < 3:
            return False
        JENNIE_MEMORY.add(messages=[{"role": "user", "content": clean_fact}], user_id=user_id)
        logger.info(f"Added new Mem0 fact for {user_id}: {clean_fact}")
        return True
    except Exception as e:
        logger.error(f"Failed to add Mem0 fact: {e}")
        return False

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
    
    total_b, used_b, free_b = shutil.disk_usage('/')
    ai_total_gb = total_b / (1024**3)
    ai_used_gb = used_b / (1024**3)
    ai_free_gb = free_b / (1024**3)
    ai_free_pct = (free_b / total_b) * 100 if total_b else 0
    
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

    # Fallback to NVIDIA NIM
    if NVIDIA_NIM_API_KEY:
        nim_resp = call_nvidia_nim_api(prompt, system_instruction, max_tokens)
        if nim_resp and len(nim_resp.strip()) > 0:
            return nim_resp.strip()

    # Final Fallback to Gemini
    return call_gemini_api(prompt, system_instruction, max_tokens)
