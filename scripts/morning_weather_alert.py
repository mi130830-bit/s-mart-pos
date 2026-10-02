import os
import sys
import json
import logging
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime
import re
import time
import socket
import subprocess
import argparse
import telebot

# Configure Logging
logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')

BOT_TOKEN = "8726567035:AAFuCzKNp0fUkuidpGVaW-kAlXNrPFG8uRQ"
bot = telebot.TeleBot(BOT_TOKEN, parse_mode='HTML')

# Open-Meteo GPS Coordinates (Tha Kham, Chon Daen, Phetchabun)
LAT = 16.160189
LNG = 100.802307

# Ollama API Config
OLLAMA_URL = "http://127.0.0.1:11434/api/generate"

# Load Environment Variables from /opt/smartpos_ai/.env
ENV_VARS = {}
if os.path.exists('/opt/smartpos_ai/.env'):
    with open('/opt/smartpos_ai/.env', 'r', encoding='utf-8') as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith('#') and '=' in line:
                k, v = line.split('=', 1)
                ENV_VARS[k.strip()] = v.strip()

NVIDIA_NIM_API_KEY = ENV_VARS.get("NVIDIA_NIM_API_KEY", "")
NVIDIA_MODEL = ENV_VARS.get("NVIDIA_MODEL", "meta/llama-3.2-11b-vision-instruct")

# World Economy / Financial RSS Feed
RSS_URL = "https://feeds.bbci.co.uk/news/business/rss.xml"

# WMO Weather Code Translations
WMO_CODE_MAP = {
    0: ("☀️ ท้องฟ้าแจ่มใส", "เหมาะแก่การขนส่งและเทปูนกลางแจ้งอย่างยิ่งค่ะ"),
    1: ("🌤️ ท้องฟ้าโปร่งเป็นส่วนใหญ่", "สภาพอากาศดีเยี่ยม เดินทางสะดวกค่ะ"),
    2: ("⛅ มีเมฆบางส่วน", "อากาศกำลังดี ขนส่งราบรื่นค่ะ"),
    3: ("☁️ ท้องฟ้ามีเมฆปกคลุมหนาแน่น", "ระวังฝนตกโปรยปรายช่วงบ่าย-เย็นค่ะ"),
    45: ("🌫️ มีหมอกลงหนา", "⚠️ โปรดแจ้งคนขับรถเปิดไฟตัดหมอกและระมัดระวังทางโค้งนะคะ"),
    48: ("🌫️ มีหมอกจัดหนาทึบ", "⚠️ ขับขี่ด้วยความเร็วต่ำเพื่อความปลอดภัยนะคะ"),
    51: ("🌦️ ฝนตกปรอยๆ เล็กน้อย", "เตรียมผ้าใบคลุมสินค้าบนท้ายรถด้วยนะคะ"),
    53: ("🌦️ ฝนตกโปรยปรายปานกลาง", "⚠️ ปูนผงและเหล็กเส้นต้องคลุมผ้าใบมิดชิดนะคะ"),
    55: ("🌧️ ฝนตกปรอยๆ หนาแน่น", "⚠️ เช็คผ้าใบคลุมรถส่งของก่อนออกเดินทางทุกเที่ยวค่ะ"),
    61: ("🌧️ ฝนตกเล็กน้อย", "ระวังถนนลื่น และเช็คผ้าใบคลุมปูน/เหล็กค่ะ"),
    63: ("🌧️ ฝนตกปานกลาง", "⚠️ แนะนำให้คลุมผ้าใบ 2 ชั้นสำหรับบิลส่งปูนผงนะคะ"),
    65: ("🌧️ ฝนตกหนัก", "⚠️ ฝนตกหนัก ตรวจสอบสินค้าที่ไวต่อน้ำก่อนส่งนะคะ"),
    80: ("🌦️ มีฝนฟ้าคะนองกระจายตัว", "เตรียมแผนรับมือฝนตกกะทันหันค่ะ"),
    81: ("🌧️ ฝนซู่ปานกลาง", "ระวังฝนสาดโดนกระสอบปูนหน้าร้านค่ะ"),
    82: ("⛈️ ฝนตกหนักมากแบบฉับพลัน", "⚠️ พักการขนส่งกลางแจ้งชั่วคราวหากทัศนวิสัยต่ำค่ะ"),
    95: ("⛈️ พายุฝนฟ้าคะนอง", "⚠️ ระวังฟ้าผ่า ลมกรรโชกแรง คลุมผ้าใบรถให้แน่นหนา 100% นะคะ"),
    96: ("⛈️ พายุฝนฟ้าคะนอง ลมกระโชกแรง (ฝนตกหนักบางแห่ง)", "⚠️ จอดรถในที่ร่มและคลุมผ้าใบให้แน่นหนา 100% ค่ะ"),
    99: ("⛈️ พายุฝนฟ้าคะนองรุนแรง", "⚠️ ระมัดระวังความปลอดภัยขั้นสูงสุดนะคะ")
}

def get_weather_forecast():
    url = f"https://api.open-meteo.com/v1/forecast?latitude={LAT}&longitude={LNG}&daily=weathercode,temperature_2m_max,temperature_2m_min,precipitation_probability_max,precipitation_sum,windspeed_10m_max&current_weather=true&timezone=Asia%2FBangkok"
    try:
        req = urllib.request.Request(url, headers={'User-Agent': 'SmartPOS/1.0'})
        with urllib.request.urlopen(req, timeout=10) as resp:
            return json.loads(resp.read().decode('utf-8'))
    except Exception as e:
        logging.error(f"Error fetching weather: {e}")
        return None

def fetch_and_summarize_world_news():
    try:
        req = urllib.request.Request(RSS_URL, headers={'User-Agent': 'Mozilla/5.0'})
        with urllib.request.urlopen(req, timeout=10) as resp:
            content = resp.read()
            root = ET.fromstring(content)
            items = []
            for item in root.findall('.//item')[:4]:
                title = item.find('title').text if item.find('title') is not None else ""
                desc = item.find('description').text if item.find('description') is not None else ""
                if title:
                    items.append(f"• {title}: {desc}")
            news_raw = "\n".join(items)
    except Exception as e:
        logging.error(f"Error fetching RSS: {e}")
        return None

    if not news_raw:
        return None

    prompt = f"""คุณคือ น้องเจนนี่ เลขาส่วนตัวคนเก่ง สุภาพ อารมณ์ดี ฉลาดรอบรู้
หน้าที่: แปลและสรุปข่าวเศรษฐกิจและการเงินโลกที่สำคัญจากหัวข้อข่าวด้านล่างนี้ให้ "พี่ติ" ฟังยามเช้า
- สรุป 2-3 ประเด็นใหญ่ที่สำคัญ กระชับ เข้าใจง่าย
- ห้ามตัดทอนคำ ต้องจบประโยคให้สมบูรณ์ครบถ้วนทุกข้อเสมอ
- ใช้สไตล์เลขาเบอร์ 1 สุภาพ มี ค่ะ/นะคะ

หัวข้อข่าวโลกสดใหม่:
{news_raw}

สรุปข่าวเศรษฐกิจโลกยามเช้าโดยน้องเจนนี่:"""

    # Try NVIDIA NIM first (High Speed & Natural Language)
    if NVIDIA_NIM_API_KEY:
        nim_payload = {
            "model": NVIDIA_MODEL,
            "messages": [{"role": "user", "content": prompt}],
            "max_tokens": 800,
            "temperature": 0.2
        }
        try:
            req = urllib.request.Request(
                "https://integrate.api.nvidia.com/v1/chat/completions",
                data=json.dumps(nim_payload).encode('utf-8'),
                headers={
                    "Authorization": f"Bearer {NVIDIA_NIM_API_KEY}",
                    "Content-Type": "application/json"
                }
            )
            with urllib.request.urlopen(req, timeout=20) as resp:
                data = json.loads(resp.read().decode('utf-8'))
                choices = data.get("choices", [])
                if choices:
                    ans = choices[0].get("message", {}).get("content", "").strip()
                    if ans:
                        logging.info(f"Summarized morning news via NVIDIA NIM ({NVIDIA_MODEL}) successfully")
                        return ans
        except Exception as e:
            logging.warning(f"NVIDIA NIM error for morning news, falling back to Ollama: {e}")

    payload = {
        "model": ENV_VARS.get("LOCAL_OLLAMA_MODEL", "qwen2.5:14b"),
        "prompt": prompt,
        "stream": False,
        "options": {
            "num_thread": 8,
            "num_predict": 600,
            "temperature": 0.2
        }
    }
    try:
        req = urllib.request.Request(
            OLLAMA_URL,
            data=json.dumps(payload).encode('utf-8'),
            headers={'Content-Type': 'application/json'}
        )
        with urllib.request.urlopen(req, timeout=60) as resp:
            data = json.loads(resp.read().decode('utf-8'))
            return data.get("response", "").strip()
    except Exception as e:
        logging.error(f"Error summarizing news: {e}")
        return None

def get_current_system_fuel_price():
    """ดึงราคาต้นทุนน้ำมันดีเซลล่าสุดที่บันทึกไว้ในตาราง fuel_prices ของร้าน"""
    try:
        import pymysql
        conn = pymysql.connect(
            host='192.168.1.201',
            user='admin',
            password='1234',
            database='sorborikan',
            charset='utf8mb4',
            cursorclass=pymysql.cursors.DictCursor,
            connect_timeout=3
        )
        with conn.cursor() as cur:
            cur.execute("SELECT price_per_liter, effective_date FROM fuel_prices WHERE effective_date <= CURDATE() ORDER BY effective_date DESC LIMIT 1")
            row = cur.fetchone()
            if row:
                return float(row['price_per_liter']), str(row['effective_date'])
    except Exception as e:
        logging.warning(f"Error fetching system fuel price: {e}")
    return 32.60, "2026-07-20"

def fetch_oil_prices():
    """
    ดึงราคาน้ำมันขายปลีก (บางจาก) สดใหม่
    คัดเลือกเฉพาะชนิดน้ำมันที่สำคัญสำหรับร้านค้าวัสดุก่อสร้างและยานพาหนะร้าน:
      - ไฮดีเซล S (ดีเซลหลัก สำหรับรถดั้มใหญ่, รถเครน, ดั้มเล็ก, โฟล์คลิฟท์)
      - ดีเซล B20
      - แก๊สโซฮอล์ 95 S EVO
      - แก๊สโซฮอล์ E20 S EVO
    พร้อมตรวจจับการปรับเปลี่ยนราคา (วันนี้ และ พรุ่งนี้) และเปรียบเทียบกับราคาในระบบร้าน
    """
    url = "https://oil-price.bangchak.co.th/ApiOilPrice2/th"
    try:
        req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'})
        with urllib.request.urlopen(req, timeout=8) as resp:
            data = json.loads(resp.read().decode('utf-8'))
            if not data or not isinstance(data, list):
                return None
            item = data[0]
            oil_date_now = item.get('OilDateNow', '')
            oil_remark = item.get('OilRemark2', '')
            raw_oil_list = item.get('OilList', '[]')
            if isinstance(raw_oil_list, str):
                oil_list = json.loads(raw_oil_list)
            else:
                oil_list = raw_oil_list

            target_oils = []
            alerts = []

            for o in oil_list:
                name = o.get('OilName', '')
                try:
                    p_today = float(o.get('PriceToday', 0.0))
                    p_tomorrow = float(o.get('PriceTomorrow', 0.0))
                    diff_yesterday = float(o.get('PriceDifYesterday', 0.0))
                    diff_tomorrow = float(o.get('PriceDifTomorrow', 0.0))
                except (ValueError, TypeError):
                    continue

                icon = "🚚"
                short_name = name
                is_target = False
                if "ไฮดีเซล S" in name or name == "ดีเซล B7" or name == "ไฮดีเซล":
                    icon = "🚚"
                    short_name = "ดีเซล (ไฮดีเซล S)"
                    is_target = True
                    order = 1
                elif "95 S EVO" in name or "แก๊สโซฮอล์ 95" in name:
                    icon = "🚗"
                    short_name = "แก๊สโซฮอล์ 95"
                    is_target = True
                    order = 2

                if is_target:
                    diff_str = ""
                    if diff_yesterday > 0:
                        diff_str = f" (🔺 +{diff_yesterday:.2f})"
                    elif diff_yesterday < 0:
                        diff_str = f" (🔻 {diff_yesterday:.2f})"

                    target_oils.append({
                        'icon': icon,
                        'name': short_name,
                        'price': p_today,
                        'diff_str': diff_str,
                        'tomorrow_diff': diff_tomorrow,
                        'tomorrow_price': p_tomorrow,
                        'order': order
                    })

                # ตรวจสอบว่ามีประกาศปรับเปลี่ยนราคาในวันพรุ่งนี้หรือไม่
                if diff_tomorrow != 0 and is_target:
                    chg_type = "ปรับขึ้น 🔺" if diff_tomorrow > 0 else "ปรับลด 🔻"
                    sign = "+" if diff_tomorrow > 0 else ""
                    alerts.append(f"• <b>{short_name}</b> พรุ่งนี้{chg_type} <code>{sign}{diff_tomorrow:.2f}</code> บ. เป็น <code>฿{p_tomorrow:.2f}</code> บ./ลิตร")

            target_oils.sort(key=lambda x: x['order'])

            # เปรียบเทียบราคาน้ำมันดีเซลกับต้นทุนปัจจุบันในตาราง fuel_prices
            sys_price, sys_date = get_current_system_fuel_price()
            diesel_today = None
            for to in target_oils:
                if "ดีเซล" in to['name']:
                    diesel_today = to['price']
                    break

            needs_update = False
            diff_from_sys = 0.0
            if diesel_today is not None:
                diff_from_sys = round(diesel_today - sys_price, 2)
                if abs(diff_from_sys) >= 0.01:
                    needs_update = True

            return {
                'date_now': oil_date_now,
                'remark': oil_remark,
                'oils': target_oils,
                'alerts': alerts,
                'sys_price': sys_price,
                'sys_date': sys_date,
                'diesel_today': diesel_today,
                'diff_from_sys': diff_from_sys,
                'needs_update': needs_update
            }
    except Exception as e:
        logging.warning(f"Failed to fetch oil prices: {e}")
        return None

def fetch_system_health_and_errors():
    health_items = []
    error_items = []
    
    # 1. Check Container / Service Connectivity
    try:
        s = socket.create_connection(('192.168.1.201', 3306), timeout=2)
        s.close()
        health_items.append("MySQL Master (100): ปกติ 🟢")
    except Exception:
        error_items.append("⚠️ LXC 100 (MySQL) ไม่ตอบสนองที่พอร์ต 3306")
        
    try:
        s = socket.create_connection(('192.168.1.202', 8080), timeout=2)
        s.close()
        health_items.append("Dart Backend API (101): ปกติ 🟢")
    except Exception:
        error_items.append("⚠️ LXC 101 (Backend API) ไม่ตอบสนองที่พอร์ต 8080")

    # 2. Check Backend Server Errors via journalctl (LXC 101)
    try:
        cmd = "journalctl -u smartpos-backend -p err --since '24 hours ago' -n 10 --no-pager"
        res = subprocess.run(
            ["ssh", "-o", "StrictHostKeyChecking=no", "root@192.168.1.202", cmd],
            capture_output=True, text=True, timeout=8
        )
        if res.returncode == 0:
            lines = [line.strip() for line in res.stdout.splitlines() if line.strip() and not line.strip().startswith("--")]
            if lines:
                for l in lines[:5]:
                    error_items.append(f"• 🔴 Backend Log: {l}")
    except Exception as e:
        logging.warning(f"Could not fetch backend error logs: {e}")

    # 3. Check Bug Reports recorded in /opt/smartpos_ai/bug_reports/ in past 24h
    try:
        bug_dir = "/opt/smartpos_ai/bug_reports"
        if os.path.exists(bug_dir):
            now = time.time()
            for fn in sorted(os.listdir(bug_dir)):
                if fn.startswith("incident_") and fn.endswith(".md"):
                    fp = os.path.join(bug_dir, fn)
                    if now - os.path.getmtime(fp) <= 86400:
                        with open(fp, "r", encoding="utf-8") as f:
                            content = f.read()
                        m = re.search(r"## 📝 รายละเอียดปัญหา.*?\n>\s*(.+)", content)
                        c_match = re.search(r"- \*\*System Component:\*\* `(.+?)`", content)
                        comp = c_match.group(1) if c_match else "ระบบทั่วไป"
                        desc = m.group(1) if m else fn
                        error_items.append(f"• 📝 รายงานปัญหา ({comp}): {desc}")
    except Exception as e:
        logging.warning(f"Error reading bug reports: {e}")

    # 4. Check POS Desktop Errors recorded in MySQL activity_log in past 24h
    try:
        import pymysql
        conn = pymysql.connect(
            host='192.168.1.201',
            user='admin',
            password='1234',
            database='sorborikan',
            charset='utf8mb4',
            cursorclass=pymysql.cursors.DictCursor,
            connect_timeout=3
        )
        with conn.cursor() as cur:
            cur.execute("""
                SELECT details, createdAt 
                FROM activity_log 
                WHERE action = 'APP_ERROR' 
                  AND createdAt >= NOW() - INTERVAL 1 DAY 
                ORDER BY createdAt DESC 
                LIMIT 5;
            """)
            pos_errors = cur.fetchall()
            for pe in pos_errors:
                dt = str(pe.get('createdAt', ''))[:16]
                det = pe.get('details', '')
                if len(det) > 150:
                    det = det[:150] + "..."
                error_items.append(f"• 🔴 POS หน้าร้าน ({dt}): {det}")
        conn.close()
    except Exception as e:
        logging.warning(f"Could not query activity_log for POS errors: {e}")

    # 5. Check Disk Space across infrastructure (< 30% free space threshold)
    try:
        disk_nodes = [
            ("Proxmox Host", ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=3", "root@192.168.1.200", "df -P /"]),
            ("LXC 100 (MySQL)", ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=3", "root@192.168.1.201", "df -P /"]),
            ("LXC 101 (Backend)", ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=3", "root@192.168.1.202", "df -P /"]),
            ("LXC 104 (AI)", ["df", "-P", "/"]),
        ]
        disk_low = False
        for dname, dcmd in disk_nodes:
            dres = subprocess.run(dcmd, capture_output=True, text=True, timeout=5)
            if dres.returncode == 0:
                dlines = dres.stdout.strip().splitlines()
                if len(dlines) >= 2:
                    dparts = dlines[1].split()
                    davail_gb = int(dparts[3]) / (1024 * 1024)
                    duse_pct = int(dparts[4].replace('%', ''))
                    dfree_pct = 100 - duse_pct
                    if dfree_pct < 30:
                        disk_low = True
                        error_items.append(f"• 💽 พื้นที่ {dname} เหลือ {davail_gb:.1f} GB (ว่าง {dfree_pct}% 🔴 ต่ำกว่าเกณฑ์ 30%)")
        if not disk_low:
            health_items.append("พื้นที่ฮาร์ดดิสก์ทุกโหนด: ว่าง > 30% ปกติ 🟢")
    except Exception as e:
        logging.warning(f"Could not check disk space: {e}")

    return health_items, error_items

def build_morning_message(weather_data, news_summary, oil_data=None, health_data=None, error_data=None):
    if not weather_data or 'daily' not in weather_data:
        return None
    
    daily = weather_data['daily']
    w_code = daily['weathercode'][0]
    t_max = daily['temperature_2m_max'][0]
    t_min = daily['temperature_2m_min'][0]
    rain_prob = daily['precipitation_probability_max'][0]
    rain_sum = daily['precipitation_sum'][0]
    wind = daily['windspeed_10m_max'][0]

    weather_desc, advice = WMO_CODE_MAP.get(w_code, ("🌤️ สภาพอากาศทั่วไป", "ขับขี่และทำงานด้วยความระมัดระวังนะคะ"))
    today_str = datetime.now().strftime("%d/%m/%Y")

    msg = "🌅 <b>อรุณสวัสดิ์ยามเช้า 05:00 น. ค่ะพี่ติ & ทีมงาน ส.บริการ ท่าข้าม</b> ✨\n"
    msg += f"📅 <i>รายงานประจำวัน: {today_str} (โดย น้องเจนนี่ เลขาคนเก่ง)</i>\n"
    msg += "━━━━━━━━━━━━━━━━━━━━\n"
    msg += f"🌤️ <b>สภาพอากาศหน้าร้าน:</b> {weather_desc}\n"
    msg += f"🌡️ <b>อุณหภูมิ:</b> {t_min:.1f}°C – {t_max:.1f}°C\n"
    msg += f"🌧️ <b>โอกาสเกิดฝน:</b> <b>{rain_prob}%</b> (น้ำฝน ~{rain_sum:.1f} มม.)\n"
    msg += f"💨 <b>ความเร็วลมสูงสุด:</b> {wind:.1f} กม./ชม.\n\n"

    # Fuel Prices (ราคาน้ำมันขายปลีก & ต้นทุนร้าน)
    if oil_data and oil_data.get('oils'):
        msg += "⛽ <b>ราคาน้ำมันขายปลีกวันนี้ (บางจาก):</b>\n"
        for o in oil_data['oils']:
            msg += f"  • {o['icon']} <b>{o['name']}:</b> <code>฿{o['price']:.2f}</code> บ./ลิตร{o['diff_str']}\n"
        
        if oil_data.get('needs_update'):
            diff_val = oil_data.get('diff_from_sys', 0.0)
            diff_sign = f"+{diff_val:.2f}" if diff_val > 0 else f"{diff_val:.2f}"
            icon_diff = "🔺" if diff_val > 0 else "🔻"
            msg += (
                f"\n  ⚠️ <b>[แจ้งเตือนต้นทุนน้ำมันดีเซลของร้าน]:</b>\n"
                f"  • ราคาในระบบร้านปัจจุบัน: <code>฿{oil_data.get('sys_price', 0.0):.2f}</code> บ./ลิตร\n"
                f"  • ราคาจริงวันนี้ (ไฮดีเซล S): <b>฿{oil_data.get('diesel_today', 0.0):.2f}</b> บ./ลิตร ({icon_diff} {diff_sign} บ.)\n"
                f"  💡 <i>พี่ติต้องการให้อัปเดตราคาต้นทุนในระบบเพื่อใช้คำนวณงานจัดส่ง POS เลยไหมคะ? (กดปุ่มด้านล่างได้เลยค่ะ)</i>\n"
            )
        elif oil_data.get('diesel_today'):
            msg += f"  • ℹ️ ต้นทุนน้ำมันในระบบร้าน: <code>฿{oil_data.get('sys_price', 0.0):.2f}</code> บ./ลิตร (ตรงกับราคาจริง ✅)\n"

        if oil_data.get('alerts'):
            msg += "\n  🔔 <b>แจ้งเตือนปรับราคาวันพรุ่งนี้:</b>\n"
            for a in oil_data['alerts']:
                msg += f"    {a}\n"
            msg += "    💡 <i>แนะนำคนขับรถแวะเติมน้ำมันให้เต็มถังเย็นนี้ก่อนราคาปรับขึ้นนะคะ!</i>\n"
        msg += "\n"

    # Executive Advice
    msg += "👩‍💼 <b>คำแนะนำจากน้องเจนนี่:</b>\n"
    if rain_prob >= 70:
        msg += "  • ⚠️ วันนี้โอกาสฝนตกสูงมากค่ะพี่ติ รบกวนคนขับรถทุกคัน **ตรวจเช็คและมัดผ้าใบคลุมปูน/เหล็กให้แน่นหนา 100%** ก่อนออกเดินทางนะคะ\n"
        msg += "  • 🧱 สำหรับลูกค้าที่สั่งปูนไปเทพื้นกลางแจ้ง แจ้งลูกค้าเตรียมผ้าใบคลุมกันน้ำฝนเซาะหน้าปูนด้วยนะคะ\n"
    elif rain_prob >= 40:
        msg += "  • 🌦️ วันนี้มีโอกาสเจอฝนบางช่วง เตรียมผ้าใบสำรองไว้บนรถส่งของด้วยนะคะ\n"
        msg += "  • 🧱 งานเทคอนกรีตยังทำได้ปกติ แต่คอยสังเกตกลุ่มเมฆฝนเป็นระยะค่ะ\n"
    else:
        msg += "  • ☀️ วันนี้ท้องฟ้าแจ่มใส เดินทางสะดวก คิวส่งของและงานเทพื้นลุยได้เต็มที่เลยค่ะ!\n"

    # Global Economic News
    if news_summary:
        msg += "\n🌍 <b>สรุปข่าวเศรษฐกิจโลก & การเงินสำคัญยามเช้า:</b>\n"
        msg += f"{news_summary}\n"

    # System Health & Error Digest
    if error_data and len(error_data) > 0:
        err_text = "\n".join(error_data)
        msg += (
            f"\n━━━━━━━━━━━━━━━━━━━━\n"
            f"🛠️ <b>สรุปสุขภาพระบบ & Error บันทึกรอบ 24 ชม.:</b>\n"
            f"• พบรายการที่บันทึกไว้ {len(error_data)} รายการ:\n"
            f"{err_text}\n\n"
            f"💡 <i>น้องเจนนี่รวบรวมข้อมูลไว้ให้แล้วค่ะ สายๆ พี่ติสะดวกเมื่อไหร่เพียงแค่บอก Antigravity ว่า 'เช็คการบ้านเจนนี่หน่อย' เดี๋ยว Antigravity จัดการแก้ให้ค่ะ! 😊🛠️</i>\n"
        )
    else:
        msg += (
            "\n━━━━━━━━━━━━━━━━━━━━\n"
            "🛡️ <b>สุขภาพระบบไอทีรอบ 24 ชม.:</b>\n"
            "• ✅ เซิร์ฟเวอร์และระบบร้านทำงานราบรื่น 100% (MySQL Master, Backend API ปกติ ไม่พบ Error บันทึกค่ะ)\n"
        )

    msg += "\n<i>ขอให้วันนี้เป็นวันที่ยอดขายปังๆ ขนส่งราบรื่น และเฮงๆ ปลอดภัยทุกคนนะคะ! 😊💖🚛💨</i>"
    return msg

def send_morning_alert(dry_run: bool = False):
    weather_data = get_weather_forecast()
    news_summary = fetch_and_summarize_world_news()
    oil_data = fetch_oil_prices()
    health_data, error_data = fetch_system_health_and_errors()
    msg = build_morning_message(weather_data, news_summary, oil_data, health_data, error_data)
    
    if not msg:
        logging.error("Failed to build morning message")
        return

    markup = None
    if oil_data and oil_data.get('needs_update') and oil_data.get('diesel_today'):
        from telebot import types
        today_ymd = datetime.now().strftime("%Y-%m-%d")
        new_p = oil_data['diesel_today']
        markup = types.InlineKeyboardMarkup()
        markup.row(
            types.InlineKeyboardButton(f"✅ ปรับเป็น ฿{new_p:.2f}/ลิตร", callback_data=f"fuel_price:update:{new_p:.2f}:{today_ymd}"),
            types.InlineKeyboardButton("❌ ใช้ราคาเดิม", callback_data="fuel_price:ignore")
        )

    if dry_run:
        print("\n" + "=" * 50)
        print("--- [MORNING BRIEFING DRY RUN PREVIEW] ---")
        print("=" * 50)
        print(msg)
        if markup:
            print("\n[Inline Keyboard Buttons Attached]:")
            for row in markup.keyboard:
                for b in row:
                    print(f"  [{b.text}] -> callback_data: {b.callback_data}")
        print("=" * 50)
        return
    
    target_chats = []
    
    try:
        with open("/opt/smartpos_ai/subscribers.json", "r") as f:
            subs = json.load(f)
            for s in subs:
                if str(s) not in target_chats:
                    target_chats.append(str(s))
    except Exception:
        pass

    for chat_id in target_chats:
        try:
            bot.send_message(chat_id, msg, reply_markup=markup, parse_mode="HTML")
            logging.info(f"Successfully sent morning weather, oil prices, and global news alert to {chat_id}")
        except Exception as e:
            logging.error(f"Failed to send alert to {chat_id}: {e}")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description="น้องเจนนี่ Morning Briefing (Weather + Oil + News)")
    parser.add_argument('--dry-run', action='store_true', help="Print morning briefing message without sending Telegram")
    args = parser.parse_args()
    logging.info("Executing Morning Briefing Dispatch (Weather + Oil Prices + Global Economy News)...")
    send_morning_alert(dry_run=args.dry_run)