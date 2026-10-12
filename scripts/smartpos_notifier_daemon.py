import time
import datetime
import json
import os
import re
import subprocess
import requests
import pymysql

DB_CONFIG = {
    'host': '192.168.1.201',
    'user': 'admin',
    'password': '1234',
    'database': 'sorborikan',
    'cursorclass': pymysql.cursors.DictCursor,
    'autocommit': True
}

STATE_FILE = '/opt/smartpos_ai/notifier_state.json'
SUBSCRIBERS_FILE = '/opt/smartpos_ai/subscribers.json'
JENNIE_BOT_TOKEN = "8726567035:AAFuCzKNp0fUkuidpGVaW-kAlXNrPFG8uRQ"

# Cooldown memory for system error alerts (throttle 15 mins for identical host & error)
ERROR_COOLDOWNS = {}

def get_db():
    return pymysql.connect(**DB_CONFIG)

def load_state(cur):
    state = {}
    if os.path.exists(STATE_FILE):
        try:
            with open(STATE_FILE, 'r', encoding='utf-8') as f:
                state = json.load(f)
        except Exception:
            pass

    # Initialize defaults if not present
    if 'last_order_id' not in state:
        cur.execute("SELECT COALESCE(MAX(id), 0) as max_id FROM `order`")
        state['last_order_id'] = cur.fetchone()['max_id']

    if 'last_ledger_id' not in state:
        cur.execute("SELECT COALESCE(MAX(id), 0) as max_id FROM stockledger")
        state['last_ledger_id'] = cur.fetchone()['max_id']

    if 'last_void_time' not in state:
        state['last_void_time'] = datetime.datetime.now().strftime('%Y-%m-%d %H:%M:%S')

    if 'last_hourly_report' not in state:
        state['last_hourly_report'] = ''

    if 'last_app_error_id' not in state:
        cur.execute("SELECT COALESCE(MAX(id), 0) as max_id FROM activity_log WHERE action = 'APP_ERROR'")
        state['last_app_error_id'] = cur.fetchone()['max_id']

    if 'last_security_id' not in state:
        cur.execute("SELECT COALESCE(MAX(id), 0) as max_id FROM activity_log WHERE action IN ('ADMIN_LOGIN', 'USER_LOGIN', 'UPDATE_PRODUCT_PRICE', 'DELETE_PRODUCT', 'RESET_ALL_POINTS')")
        state['last_security_id'] = cur.fetchone()['max_id']

    if 'last_disk_check_timestamp' not in state:
        state['last_disk_check_timestamp'] = 0

    if 'last_disk_alert_timestamp' not in state:
        state['last_disk_alert_timestamp'] = 0

    if 'last_overdue_delivery_report' not in state:
        state['last_overdue_delivery_report'] = ''

    save_state(state)
    return state

def save_state(state):
    try:
        with open(STATE_FILE, 'w', encoding='utf-8') as f:
            json.dump(state, f, ensure_ascii=False, indent=2)
    except Exception as e:
        print(f"Error saving state: {e}")

def get_settings(cur):
    cur.execute("SELECT setting_key, setting_value FROM system_settings WHERE setting_key LIKE '%telegram%'")
    rows = cur.fetchall()
    settings = {r['setting_key']: r['setting_value'] for r in rows}
    
    enabled = str(settings.get('telegram_enabled', 'false')).lower() in ('true', '1')
    token = settings.get('telegram_token', '')
    chat_id = settings.get('telegram_chat_id', '')
    
    return {
        'enabled': enabled,
        'token': token,
        'chat_id': chat_id,
        'notify_payment': str(settings.get('telegram_notify_payment', 'true')).lower() in ('true', '1'),
        'notify_debt': str(settings.get('telegram_notify_debt', 'true')).lower() in ('true', '1'),
        'notify_delete_bill': str(settings.get('telegram_notify_delete_bill', 'true')).lower() in ('true', '1'),
        'notify_stock_adjust': str(settings.get('telegram_notify_stock_adjust', 'false')).lower() in ('true', '1'),
        'notify_hourly_sales': str(settings.get('telegram_notify_hourly_sales', 'true')).lower() in ('true', '1'),
    }

def send_telegram(token, chat_id, text):
    if not token or not chat_id:
        return False
    url = f"https://api.telegram.org/bot{token}/sendMessage"
    payload = {
        'chat_id': chat_id,
        'text': text,
        'parse_mode': 'HTML'
    }
    try:
        r = requests.post(url, json=payload, timeout=8)
        if r.status_code != 200:
            requests.post(url, json={'chat_id': chat_id, 'text': text}, timeout=8)
        return True
    except Exception as e:
        print(f"Error sending telegram: {e}")
        return False

def send_alert_multicast(settings, text, priority="NORMAL"):
    """
    Sends alert to configured POS notfy channel AND directly to subscribers (Admin/à¸žà¸µà¹ˆà¸•à¸´)
    """
    # 1. Primary POS notfy channel
    if settings.get('enabled') and settings.get('token') and settings.get('chat_id'):
        send_telegram(settings['token'], settings['chat_id'], text)
        
    # 2. For HIGH or CRITICAL priority: Multicast directly via Jenny to subscribers
    if priority in ("HIGH", "CRITICAL") and os.path.exists(SUBSCRIBERS_FILE):
        try:
            with open(SUBSCRIBERS_FILE, 'r', encoding='utf-8') as f:
                subs = json.load(f)
                for s in subs:
                    if str(s) != str(settings.get('chat_id')):
                        send_telegram(JENNIE_BOT_TOKEN, str(s), text)
        except Exception as e:
            print(f"Error multicasting to subscribers: {e}")

def escape_html(text):
    if not text:
        return ""
    return str(text).replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')


# -----------------------------------------------------------------------------
# ðŸš€ 1. Real-time POS System Error Alert (à¸”à¸±à¸à¸ˆà¸±à¸š Error à¸—à¸±à¸™à¸—à¸µ à¹„à¸¡à¹ˆà¸•à¹‰à¸­à¸‡à¸£à¸­à¸•à¸µ 5)
# -----------------------------------------------------------------------------
def check_system_errors(cur, settings, state):
    last_err_id = state.get('last_app_error_id', 0)
    cur.execute("""
        SELECT id, action, details, createdAt
        FROM activity_log
        WHERE action = 'APP_ERROR' AND id > %s
        ORDER BY id ASC
        LIMIT 10
    """, (last_err_id,))
    errs = cur.fetchall()

    now = time.time()
    for err in errs:
        eid = err['id']
        state['last_app_error_id'] = max(state.get('last_app_error_id', 0), eid)
        details = err.get('details') or ''
        created = str(err.get('createdAt') or '')[:19]

        host_match = re.match(r'\[(.*?)\]', details)
        hostname = host_match.group(1) if host_match else "à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¹„à¸¡à¹ˆà¸£à¸°à¸šà¸¸"

        err_type = "à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”à¸£à¸°à¸šà¸š"
        if "SocketException" in details:
            err_type = "à¹€à¸„à¸£à¸·à¸­à¸‚à¹ˆà¸²à¸¢ / à¸•à¹ˆà¸­à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸«à¸¥à¸¸à¸” (Socket Timeout)"
        elif "Could not connect to MySQL" in details:
            err_type = "à¹€à¸Šà¸·à¹ˆà¸­à¸¡à¸•à¹ˆà¸­ MySQL Server à¹„à¸¡à¹ˆà¹„à¸”à¹‰"
        elif "Critical Exception" in details:
            err_type = "à¹à¸­à¸›à¸žà¸¥à¸´à¹€à¸„à¸Šà¸±à¸™à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”à¸£à¸¸à¸™à¹à¸£à¸‡ (Critical)"
        elif "PlatformDispatcher" in details:
            err_type = "à¸à¸²à¸£à¸›à¸£à¸°à¸¡à¸§à¸¥à¸œà¸¥à¸žà¸·à¹‰à¸™à¸«à¸¥à¸±à¸‡à¸¥à¹‰à¸¡à¹€à¸«à¸¥à¸§ (Async Error)"

        cooldown_key = f"{hostname}:{err_type}"
        # Throttle: à¹„à¸¡à¹ˆà¸ªà¹ˆà¸‡à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸‹à¹‰à¸³à¸ªà¸³à¸«à¸£à¸±à¸šà¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¹€à¸”à¸´à¸¡/à¸­à¸²à¸à¸²à¸£à¹€à¸”à¸´à¸¡à¸ à¸²à¸¢à¹ƒà¸™ 15 à¸™à¸²à¸—à¸µ
        if cooldown_key in ERROR_COOLDOWNS and (now - ERROR_COOLDOWNS[cooldown_key]) < 900:
            continue

        ERROR_COOLDOWNS[cooldown_key] = now

        short_details = details
        if len(short_details) > 300:
            short_details = short_details[:300] + "..."

        msg = (
            f"ðŸš¨ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”à¸£à¸°à¸šà¸š (POS System Alert)</b>\n"
            f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
            f"ðŸ’» <b>à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸—à¸µà¹ˆà¸žà¸šà¸›à¸±à¸à¸«à¸²:</b> <code>{escape_html(hostname)}</code>\n"
            f"âš ï¸ <b>à¸›à¸£à¸°à¹€à¸ à¸—:</b> <b>{escape_html(err_type)}</b>\n"
            f"â° <b>à¹€à¸§à¸¥à¸²:</b> {created}\n"
            f"ðŸ“ <b>à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”:</b>\n<code>{escape_html(short_details)}</code>\n"
            f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
            f"ðŸ’¡ <i>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸•à¸£à¸§à¸ˆà¸žà¸šà¸›à¸±à¸à¸«à¸²à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™ à¹à¸™à¸°à¸™à¸³à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸à¸²à¸£à¹€à¸Šà¸·à¹ˆà¸­à¸¡à¸•à¹ˆà¸­à¸«à¸£à¸·à¸­à¸à¸²à¸£à¸—à¸³à¸‡à¸²à¸™à¸‚à¸­à¸‡à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸°à¸„à¸° ðŸ˜ŠðŸ› ï¸</i>"
        )
        send_alert_multicast(settings, msg, priority="CRITICAL")
        time.sleep(0.3)

    save_state(state)

# -----------------------------------------------------------------------------
# ðŸ’½ 2. Server Disk Space Warning (< 30% Free Space / > 70% Used)
# -----------------------------------------------------------------------------
def check_disk_space(settings, state):
    now = time.time()
    last_check = state.get('last_disk_check_timestamp', 0)
    # à¸•à¸£à¸§à¸ˆà¹€à¸Šà¹‡à¸„à¸—à¸¸à¸ 30 à¸™à¸²à¸—à¸µ (1,800 à¸§à¸´à¸™à¸²à¸—à¸µ)
    if now - last_check < 1800:
        return

    state['last_disk_check_timestamp'] = now

    nodes = [
        {"name": "ðŸ–¥ï¸ Proxmox Host (192.168.1.200)", "cmd": ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=3", "root@192.168.1.200", "df -P /"]},
        {"name": "ðŸ“¦ LXC 100 (MySQL Master)", "cmd": ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=3", "root@192.168.1.201", "df -P /"]},
        {"name": "ðŸ“¦ LXC 101 (Backend API)", "cmd": ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=3", "root@192.168.1.202", "df -P /"]},
        {"name": "ðŸ§  LXC 104 (AI à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ)", "cmd": ["df", "-P", "/"]},
    ]

    warnings = []
    for node in nodes:
        try:
            res = subprocess.run(node["cmd"], capture_output=True, text=True, timeout=5)
            if res.returncode == 0:
                lines = res.stdout.strip().splitlines()
                if len(lines) >= 2:
                    parts = lines[1].split()
                    avail_k = int(parts[3])
                    use_pct = int(parts[4].replace('%', ''))
                    free_pct = 100 - use_pct
                    avail_gb = avail_k / (1024 * 1024)

                    # à¹€à¸à¸“à¸‘à¹Œà¸•à¸²à¸¡à¸—à¸µà¹ˆà¸žà¸µà¹ˆà¸•à¸´à¸à¸³à¸«à¸™à¸”: à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸§à¹ˆà¸²à¸‡à¸™à¹‰à¸­à¸¢à¸à¸§à¹ˆà¸² 30% (Use > 70%)
                    if free_pct < 30:
                        status_icon = "ðŸ”´" if free_pct < 15 else "ðŸŸ¡"
                        warnings.append(f"  â€¢ {node['name']}: à¸§à¹ˆà¸²à¸‡ <b>{free_pct}%</b> (à¹€à¸«à¸¥à¸·à¸­ {avail_gb:.1f} GB) {status_icon}")
        except Exception as e:
            print(f"Error checking disk for {node['name']}: {e}")

    if warnings:
        last_alert = state.get('last_disk_alert_timestamp', 0)
        # à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸‹à¹‰à¸³à¹„à¸¡à¹ˆà¹€à¸à¸´à¸™ 1 à¸„à¸£à¸±à¹‰à¸‡à¹ƒà¸™à¸—à¸¸à¸ 6 à¸Šà¸±à¹ˆà¸§à¹‚à¸¡à¸‡à¹€à¸žà¸·à¹ˆà¸­à¹„à¸¡à¹ˆà¹ƒà¸«à¹‰à¸£à¸šà¸à¸§à¸™
        if now - last_alert > 21600:
            warn_text = "\n".join(warnings)
            msg = (
                f"ðŸ’½ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸„à¸§à¸²à¸¡à¸ˆà¸¸à¸®à¸²à¸£à¹Œà¸”à¸”à¸´à¸ªà¸à¹Œà¹€à¸‹à¸´à¸£à¹Œà¸Ÿà¹€à¸§à¸­à¸£à¹Œ (Disk Warning)</b>\n"
                f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                f"âš ï¸ <b>à¸•à¸£à¸§à¸ˆà¸žà¸šà¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸—à¸µà¹ˆà¸¡à¸µà¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸§à¹ˆà¸²à¸‡à¸™à¹‰à¸­à¸¢à¸à¸§à¹ˆà¸² 30%:</b>\n"
                f"{warn_text}\n"
                f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                f"ðŸ’¡ <i>à¹€à¸à¸“à¸‘à¹Œà¹€à¸à¹‰à¸²à¸£à¸°à¸§à¸±à¸‡: à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸§à¹ˆà¸²à¸‡à¸•à¹ˆà¸³à¸à¸§à¹ˆà¸² 30% à¹à¸™à¸°à¸™à¸³à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸«à¸£à¸·à¸­à¸«à¸¡à¸¸à¸™à¹€à¸§à¸µà¸¢à¸™à¸¥à¸šà¹„à¸Ÿà¸¥à¹Œà¸ªà¸³à¸£à¸­à¸‡à¹€à¸à¹ˆà¸² (Backup Dump) à¹€à¸žà¸·à¹ˆà¸­à¸›à¹‰à¸­à¸‡à¸à¸±à¸™à¸£à¸°à¸šà¸šà¸¥à¹‡à¸­à¸à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´ ðŸ˜ŠðŸ› ï¸</i>"
            )
            send_alert_multicast(settings, msg, priority="HIGH")
            state['last_disk_alert_timestamp'] = now

    save_state(state)

# -----------------------------------------------------------------------------
# ðŸ”’ 3. Security & Critical Audit Trail (à¸¥à¹‡à¸­à¸à¸­à¸´à¸™à¸™à¸­à¸à¹€à¸§à¸¥à¸² & à¹à¸à¹‰à¹„à¸‚à¸ªà¸³à¸„à¸±à¸)
# -----------------------------------------------------------------------------
def check_security_audit(cur, settings, state):
    last_sec_id = state.get('last_security_id', 0)
    cur.execute("""
        SELECT id, action, details, createdAt, userId
        FROM activity_log
        WHERE id > %s AND action IN ('ADMIN_LOGIN', 'USER_LOGIN', 'UPDATE_PRODUCT_PRICE', 'DELETE_PRODUCT', 'RESET_ALL_POINTS')
        ORDER BY id ASC
        LIMIT 10
    """, (last_sec_id,))
    rows = cur.fetchall()

    for r in rows:
        rid = r['id']
        state['last_security_id'] = max(state.get('last_security_id', 0), rid)
        act = r['action']
        details = r.get('details') or ''
        created_dt = r.get('createdAt')

        # 1. à¸à¸²à¸£à¸¥à¹‡à¸­à¸à¸­à¸´à¸™à¸™à¸­à¸à¹€à¸§à¸¥à¸²à¸—à¸³à¸à¸²à¸£à¸£à¹‰à¸²à¸™ (à¸à¹ˆà¸­à¸™ 06:00 à¸™. à¸«à¸£à¸·à¸­à¸«à¸¥à¸±à¸‡ 20:30 à¸™.)
        if act in ('ADMIN_LOGIN', 'USER_LOGIN') and created_dt:
            hr = created_dt.hour
            minute = created_dt.minute
            is_off_hours = (hr < 6) or (hr > 20) or (hr == 20 and minute > 30)
            if is_off_hours:
                time_str = created_dt.strftime('%H:%M à¸™. (%d/%m/%Y)')
                msg = (
                    f"ðŸ”’ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸„à¸§à¸²à¸¡à¸›à¸¥à¸­à¸”à¸ à¸±à¸¢: à¸¥à¹‡à¸­à¸à¸­à¸´à¸™à¸™à¸­à¸à¹€à¸§à¸¥à¸²à¸—à¸³à¸à¸²à¸£</b>\n"
                    f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                    f"ðŸ‘¤ <b>à¸à¸²à¸£à¹€à¸‚à¹‰à¸²à¸ªà¸¹à¹ˆà¸£à¸°à¸šà¸š:</b> <code>{escape_html(act)}</code>\n"
                    f"â° <b>à¹€à¸§à¸¥à¸²:</b> {time_str}\n"
                    f"ðŸ“ <b>à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”:</b> {escape_html(details)}\n"
                    f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”"
                )
                send_alert_multicast(settings, msg, priority="HIGH")
                time.sleep(0.3)

        # 2. à¸à¸²à¸£à¹à¸à¹‰à¹„à¸‚à¸£à¸²à¸„à¸²à¸‚à¸²à¸¢ / à¸¥à¸šà¸ªà¸´à¸™à¸„à¹‰à¸² / à¸£à¸µà¹€à¸‹à¹‡à¸•à¹à¸•à¹‰à¸¡
        elif act in ('UPDATE_PRODUCT_PRICE', 'DELETE_PRODUCT', 'RESET_ALL_POINTS'):
            time_str = created_dt.strftime('%H:%M à¸™. (%d/%m/%Y)') if created_dt else ""
            msg = (
                f"ðŸ›¡ï¸ <b>à¸šà¸±à¸™à¸—à¸¶à¸à¸à¸´à¸ˆà¸à¸£à¸£à¸¡à¸ªà¸³à¸„à¸±à¸ (Audit Trail)</b>\n"
                f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                f"âš ï¸ <b>à¸à¸²à¸£à¸”à¸³à¹€à¸™à¸´à¸™à¸à¸²à¸£:</b> <b>{escape_html(act)}</b>\n"
                f"â° <b>à¹€à¸§à¸¥à¸²:</b> {time_str}\n"
                f"ðŸ“ <b>à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”:</b>\n<code>{escape_html(details)}</code>\n"
                f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”"
            )
            send_alert_multicast(settings, msg, priority="NORMAL")
            time.sleep(0.3)

    save_state(state)

# -----------------------------------------------------------------------------
# ðŸšš 4. Logistics Watchdog (à¸‡à¸²à¸™à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡à¸•à¸à¸„à¹‰à¸²à¸‡à¸„à¹‰à¸²à¸‡à¸ªà¹ˆà¸‡à¸Šà¹ˆà¸§à¸‡à¸›à¸´à¸”à¸£à¹‰à¸²à¸™)
# -----------------------------------------------------------------------------
def check_overdue_deliveries(cur, settings, state):
    now = datetime.datetime.now()
    today_str = now.strftime('%Y-%m-%d')
    # à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸•à¸­à¸™ 18:30 à¸™. (à¸Šà¹ˆà¸§à¸‡à¸›à¸´à¸”à¸£à¹‰à¸²à¸™) à¸§à¸±à¸™à¸¥à¸° 1 à¸„à¸£à¸±à¹‰à¸‡
    if now.hour == 18 and now.minute >= 30 and state.get('last_overdue_delivery_report') != today_str:
        cur.execute("""
            SELECT dj.orderId, dj.status, dj.createdAt, o.grandTotal,
                   c.firstName, c.lastName, c.phone
            FROM delivery_jobs dj
            LEFT JOIN `order` o ON o.id = dj.orderId
            LEFT JOIN customer c ON c.id = o.customerId
            WHERE dj.status IN ('PENDING', 'SHIPPING')
              AND (dj.jobType = 'delivery' OR (dj.jobType IS NULL AND o.deliveryType = 'delivery'))
              AND DATE(dj.createdAt) = CURDATE()
            ORDER BY dj.createdAt ASC
            LIMIT 10
        """)
        jobs = cur.fetchall()
        if jobs:
            items_summary = ""
            for j in jobs[:5]:
                cname = f"{j.get('firstName', '')} {j.get('lastName', '')}".strip() or "à¸—à¸±à¹ˆà¸§à¹„à¸›"
                items_summary += f"  â€¢ à¸šà¸´à¸¥ #{j['orderId']}: {escape_html(cname)} (à¸ªà¸–à¸²à¸™à¸°: {j['status']})\n"
            if len(jobs) > 5:
                items_summary += f"  <i>...à¹à¸¥à¸°à¸­à¸µà¸ {len(jobs)-5} à¸£à¸²à¸¢à¸à¸²à¸£</i>\n"

            msg = (
                f"ðŸšš <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸‡à¸²à¸™à¸ˆà¸±à¸”à¸ªà¹ˆà¸‡à¸•à¸à¸„à¹‰à¸²à¸‡ (Pending Deliveries)</b>\n"
                f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                f"â° <b>à¹€à¸§à¸¥à¸²: 18:30 à¸™. (à¸Šà¹ˆà¸§à¸‡à¸›à¸´à¸”à¸£à¹‰à¸²à¸™)</b>\n"
                f"ðŸ“¦ <b>à¸žà¸šà¸‡à¸²à¸™à¸—à¸µà¹ˆà¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¸›à¸´à¸”à¸‡à¸²à¸™à¸ªà¸³à¹€à¸£à¹‡à¸ˆ {len(jobs)} à¸‡à¸²à¸™:</b>\n"
                f"{items_summary}"
                f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                f"ðŸ’¡ <i>à¸à¸£à¸¸à¸“à¸²à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸„à¸™à¸‚à¸±à¸šà¸£à¸–à¹à¸¥à¸°à¹€à¸„à¸¥à¸µà¸¢à¸£à¹Œà¸ªà¸–à¸²à¸™à¸°à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡à¸à¹ˆà¸­à¸™à¸›à¸´à¸”à¸£à¹‰à¸²à¸™à¸™à¸°à¸„à¸° ðŸ˜ŠðŸš›</i>"
            )
            send_alert_multicast(settings, msg, priority="HIGH")

        state['last_overdue_delivery_report'] = today_str
        save_state(state)


# -----------------------------------------------------------------------------
# ðŸ›ï¸ 4.1 Pickup Jobs Auto-Cleanup (à¸—à¸³à¸„à¸§à¸²à¸¡à¸ªà¸°à¸­à¸²à¸”à¸šà¸´à¸¥à¸£à¸±à¸šà¹€à¸­à¸‡ PENDING à¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´)
# à¸à¸Ž:
# 1. à¸­à¸²à¸¢à¸¸à¸„à¸£à¸šà¹„à¸¡à¹ˆà¸™à¹‰à¸­à¸¢à¸à¸§à¹ˆà¸² 30 à¸™à¸²à¸—à¸µ -> à¸¥à¸šà¸—à¸µà¸¥à¸°à¸£à¸­à¸š à¸£à¸­à¸šà¸¥à¸°à¹„à¸¡à¹ˆà¹€à¸à¸´à¸™ 30 à¸šà¸´à¸¥
# 2. à¹€à¸à¸´à¸™ 17:00 à¸™. (5 à¹‚à¸¡à¸‡à¹€à¸¢à¹‡à¸™) -> à¸¥à¸šà¸šà¸´à¸¥à¸£à¸±à¸šà¹€à¸­à¸‡ PENDING à¸—à¸±à¹‰à¸‡à¸«à¸¡à¸”à¸—à¸±à¸™à¸—à¸µ
# -----------------------------------------------------------------------------
def cleanup_pickup_jobs(cur, state):
    now = datetime.datetime.now()
    last_run = state.get('last_pickup_cleanup_ts', 0)
    # à¸£à¸±à¸™à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸—à¸¸à¸ 60 à¸§à¸´à¸™à¸²à¸—à¸µ
    if time.time() - last_run < 60:
        return

    state['last_pickup_cleanup_ts'] = time.time()

    try:
        if now.hour >= 17:
            # à¸«à¸¥à¸±à¸‡ 17:00 à¸™.: à¸¥à¸šà¸šà¸´à¸¥à¸£à¸±à¸šà¸‚à¸­à¸‡à¹€à¸­à¸‡ PENDING à¸—à¸±à¹‰à¸‡à¸«à¸¡à¸”
            cur.execute("""
                SELECT dj.orderId
                FROM delivery_jobs dj
                LEFT JOIN `order` o ON o.id = dj.orderId
                WHERE dj.status = 'PENDING'
                  AND (dj.jobType IN ('pickup', 'none') OR (dj.jobType IS NULL AND o.deliveryType IN ('pickup', 'none')))
            """)
            rows = cur.fetchall()
            if rows:
                order_ids = [r['orderId'] for r in rows]
                for i in range(0, len(order_ids), 100):
                    batch = order_ids[i:i+100]
                    format_strings = ','.join(['%s'] * len(batch))
                    cur.execute(f"DELETE FROM delivery_jobs WHERE orderId IN ({format_strings})", tuple(batch))
                print(f"ðŸ§¹ [Auto-Cleanup] Post-17:00: Cleaned {len(order_ids)} pending pickup jobs.")
        else:
            # à¸à¹ˆà¸­à¸™ 17:00 à¸™.: à¸¥à¸šà¸šà¸´à¸¥à¸£à¸±à¸šà¹€à¸­à¸‡ PENDING à¸—à¸µà¹ˆà¸­à¸²à¸¢à¸¸ >= 30 à¸™à¸²à¸—à¸µ à¸„à¸£à¸±à¹‰à¸‡à¸¥à¸°à¹„à¸¡à¹ˆà¹€à¸à¸´à¸™ 30 à¸šà¸´à¸¥
            cur.execute("""
                SELECT dj.orderId
                FROM delivery_jobs dj
                LEFT JOIN `order` o ON o.id = dj.orderId
                WHERE dj.status = 'PENDING'
                  AND (dj.jobType IN ('pickup', 'none') OR (dj.jobType IS NULL AND o.deliveryType IN ('pickup', 'none')))
                  AND dj.createdAt <= NOW() - INTERVAL 30 MINUTE
                ORDER BY dj.createdAt ASC
                LIMIT 30
            """)
            rows = cur.fetchall()
            if rows:
                order_ids = [r['orderId'] for r in rows]
                format_strings = ','.join(['%s'] * len(order_ids))
                cur.execute(f"DELETE FROM delivery_jobs WHERE orderId IN ({format_strings})", tuple(order_ids))
                print(f"ðŸ§¹ [Auto-Cleanup] Aged >=30m: Cleaned {len(order_ids)} pending pickup jobs (Batch <= 30).")
    except Exception as e:
        print(f"âš ï¸ [cleanup_pickup_jobs] Error: {e}")

def main():
    print("ðŸš€ SmartPOS Independent Telegram Notifier Daemon starting...")
    conn = get_db()
    with conn.cursor() as cur:
        state = load_state(cur)
        print(f"âœ… Initialized state: last_order_id={state['last_order_id']}, last_ledger_id={state['last_ledger_id']}, last_err_id={state.get('last_app_error_id', 0)}")
    conn.close()

    while True:
        try:
            conn = get_db()
            with conn.cursor() as cur:
                settings = get_settings(cur)
                # ðŸš€ Watchdog Enhancements
                check_system_errors(cur, settings, state)
                check_security_audit(cur, settings, state)
                check_overdue_deliveries(cur, settings, state)
                cleanup_pickup_jobs(cur, state)
            conn.close()

            # Disk Space Check (runs every 30 mins)
            check_disk_space(settings, state)

        except Exception as e:
            print(f"âš ï¸ Error in notifier loop: {e}")
            try:
                conn.close()
            except Exception:
                pass

        time.sleep(2)

if __name__ == '__main__':
    main()

