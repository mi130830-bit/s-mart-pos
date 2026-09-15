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
    Sends alert to configured POS notfy channel AND directly to subscribers (Admin/พี่ติ)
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

def check_new_orders(cur, settings, state):
    last_id = state.get('last_order_id', 0)
    cur.execute("""
        SELECT o.id, o.orderNumber, o.customerId, o.grandTotal, o.received, o.changeAmount, o.change,
               o.paymentMethod, o.status, o.deliveryType, o.createdAt,
               c.firstName, c.lastName
        FROM `order` o
        LEFT JOIN customer c ON o.customerId = c.id
        WHERE o.id > %s
        ORDER BY o.id ASC
        LIMIT 20
    """, (last_id,))
    orders = cur.fetchall()

    for order in orders:
        oid = order['id']
        state['last_order_id'] = max(state['last_order_id'], oid)
        
        status = order.get('status', '').upper()
        if status != 'COMPLETED':
            continue

        grand_total = float(order.get('grandTotal') or 0.0)
        received = float(order.get('received') or 0.0)
        change = float(order.get('changeAmount') or order.get('change') or 0.0)
        pay_method = order.get('paymentMethod') or 'เงินสด'
        cust_name = f"{order.get('firstName', '')} {order.get('lastName', '')}".strip()
        if not cust_name:
            cust_name = "ทั่วไป"

        # Fetch Items
        cur.execute("SELECT productName, quantity, price, total FROM orderitem WHERE orderId = %s", (oid,))
        items = cur.fetchall()
        
        items_summary = ""
        for it in items[:10]:
            qty_int = int(it['quantity']) if it['quantity'] == int(it['quantity']) else float(it['quantity'])
            items_summary += f"  • {escape_html(it['productName'])} x {qty_int}\n"
        if len(items) > 10:
            items_summary += f"  <i>...และอีก {len(items)-10} รายการ</i>\n"

        debt_amount = max(0.0, grand_total - received)
        is_debt = debt_amount > 0.01 and order.get('customerId') is not None

        if is_debt:
            if not settings.get('notify_debt'):
                continue
            cur.execute("""
                SELECT COALESCE(SUM(amount), 0) as total_debt 
                FROM debtor_transaction 
                WHERE customerId = %s AND (isDeleted = 0 OR isDeleted IS NULL)
            """, (order['customerId'],))
            total_debt_row = cur.fetchone()
            total_debt = float(total_debt_row['total_debt']) if total_debt_row else debt_amount

            msg = (
                f"📝 <b>ขายเงินเชื่อ/ลงบัญชี (Credit Sale)</b>\n"
                f"━━━━━━━━━━━━━━━━━━\n"
                f"🧾 <b>เลขที่บิล:</b> #{oid}\n"
                f"👤 <b>ลูกค้า:</b> <b>{escape_html(cust_name)}</b>\n"
                f"📦 <b>รายการสินค้า ({len(items)} รายการ):</b>\n{items_summary}"
                f"━━━━━━━━━━━━━━━━━━\n"
                f"💵 <b>ยอดบิลนี้:</b> ฿{grand_total:,.2f}\n"
                f"📥 <b>ชำระแล้ว:</b> ฿{received:,.2f}\n"
                f"⚠️ <b>ยอดค้างบิลนี้:</b> <b>฿{debt_amount:,.2f}</b>\n"
                f"📊 <b>หนี้ค้างรวมทั้งหมด:</b> <b>฿{total_debt:,.2f}</b>\n"
                f"━━━━━━━━━━━━━━━━━━"
            )
        else:
            if not settings.get('notify_payment'):
                continue
            msg = (
                f"💰 <b>แจ้งเตือนการขาย (New Sale)</b>\n"
                f"━━━━━━━━━━━━━━━━━━\n"
                f"🧾 <b>เลขที่บิล:</b> #{oid}\n"
                f"👤 <b>ลูกค้า:</b> {escape_html(cust_name)}\n"
                f"📦 <b>รายการสินค้า ({len(items)} รายการ):</b>\n{items_summary}"
                f"━━━━━━━━━━━━━━━━━━\n"
                f"💵 <b>ยอดสุทธิ:</b> <b>฿{grand_total:,.2f}</b>\n"
                f"📥 <b>รับเงิน:</b> ฿{received:,.2f}\n"
                f"💸 <b>เงินทอน:</b> ฿{change:,.2f}\n"
                f"🏷️ <b>วิธีชำระ:</b> {pay_method}\n"
                f"━━━━━━━━━━━━━━━━━━"
            )

        send_telegram(settings['token'], settings['chat_id'], msg)
        time.sleep(0.3)

    save_state(state)

def check_void_orders(cur, settings, state):
    if not settings.get('notify_delete_bill'):
        return

    last_void = state.get('last_void_time', '')
    cur.execute("""
        SELECT o.id, o.grandTotal, o.voidReason, o.updatedAt, o.createdAt,
               c.firstName, c.lastName
        FROM `order` o
        LEFT JOIN customer c ON o.customerId = c.id
        WHERE o.status = 'VOID' AND o.updatedAt > %s
        ORDER BY o.updatedAt ASC
        LIMIT 10
    """, (last_void,))
    voids = cur.fetchall()

    for v in voids:
        oid = v['id']
        void_reason = v.get('voidReason') or 'ไม่ระบุเหตุผล'
        total = float(v.get('grandTotal') or 0.0)
        cust_name = f"{v.get('firstName', '')} {v.get('lastName', '')}".strip() or "ทั่วไป"
        
        cur.execute("SELECT productName, quantity FROM orderitem WHERE orderId = %s", (oid,))
        items = cur.fetchall()
        items_summary = ""
        for it in items[:6]:
            qty_int = int(it['quantity']) if it['quantity'] == int(it['quantity']) else float(it['quantity'])
            items_summary += f"  • {escape_html(it['productName'])} x {qty_int}\n"

        msg = (
            f"🗑️ <b>แจ้งเตือนยกเลิกบิล / ลบบิล (Void Bill)</b>\n"
            f"━━━━━━━━━━━━━━━━━━\n"
            f"🧾 <b>เลขที่บิล:</b> #{oid}\n"
            f"👤 <b>ลูกค้า:</b> {escape_html(cust_name)}\n"
            f"💵 <b>ยอดเงินที่ยกเลิก:</b> <b>฿{total:,.2f}</b>\n"
            f"⚠️ <b>เหตุผลที่ยกเลิก:</b> <code>{escape_html(void_reason)}</code>\n"
            f"📦 <b>สินค้าที่คืนเข้าสต็อก:</b>\n{items_summary}"
            f"━━━━━━━━━━━━━━━━━━"
        )
        send_telegram(settings['token'], settings['chat_id'], msg)
        if v.get('updatedAt'):
            state['last_void_time'] = v['updatedAt'].strftime('%Y-%m-%d %H:%M:%S')

    save_state(state)

def check_stock_adjustments(cur, settings, state):
    if not settings.get('notify_stock_adjust'):
        return

    last_lid = state.get('last_ledger_id', 0)
    cur.execute("""
        SELECT s.id, s.productId, s.transactionType, s.quantityChange, s.note, s.createdAt,
               p.name as productName
        FROM stockledger s
        LEFT JOIN product p ON s.productId = p.id
        WHERE s.id > %s AND s.transactionType LIKE '%%ADJUST%%'
        ORDER BY s.id ASC
        LIMIT 10
    """, (last_lid,))
    adjusts = cur.fetchall()

    for adj in adjusts:
        lid = adj['id']
        state['last_ledger_id'] = max(state['last_ledger_id'], lid)
        pname = adj.get('productName') or f"Product ID #{adj['productId']}"
        qty = float(adj.get('quantityChange') or 0.0)
        sign = f"+{qty:.0f}" if qty > 0 else f"{qty:.0f}"
        note = adj.get('note') or 'ปรับสต็อกหน้าร้าน'

        msg = (
            f"📦 <b>แจ้งเตือนการปรับสต็อก (Stock Adjustment)</b>\n"
            f"━━━━━━━━━━━━━━━━━━\n"
            f"🏷️ <b>สินค้า:</b> <b>{escape_html(pname)}</b>\n"
            f"📊 <b>จำนวนที่ปรับ:</b> <b>{sign} หน่วย</b>\n"
            f"📝 <b>หมายเหตุ/เหตุผล:</b> {escape_html(note)}\n"
            f"━━━━━━━━━━━━━━━━━━"
        )
        send_telegram(settings['token'], settings['chat_id'], msg)
        time.sleep(0.3)

    save_state(state)

def check_hourly_sales(cur, settings, state):
    if not settings.get('notify_hourly_sales'):
        return

    now = datetime.datetime.now()
    current_hour_str = now.strftime('%Y-%m-%d %H:00')
    if state.get('last_hourly_report') == current_hour_str:
        return

    prev_hour_start = (now - datetime.timedelta(hours=1)).replace(minute=0, second=0, microsecond=0)
    prev_hour_end = now.replace(minute=0, second=0, microsecond=0)
    
    cur.execute("""
        SELECT COUNT(*) as count, COALESCE(SUM(grandTotal), 0) as total
        FROM `order`
        WHERE status = 'COMPLETED' AND createdAt >= %s AND createdAt < %s
    """, (prev_hour_start, prev_hour_end))
    hr_row = cur.fetchone()
    hr_count = hr_row['count']
    hr_total = float(hr_row['total'])

    today_start = now.replace(hour=0, minute=0, second=0, microsecond=0)
    cur.execute("""
        SELECT COUNT(*) as count, COALESCE(SUM(grandTotal), 0) as total
        FROM `order`
        WHERE status = 'COMPLETED' AND createdAt >= %s AND createdAt < %s
    """, (today_start, prev_hour_end))
    day_row = cur.fetchone()
    day_count = day_row['count']
    day_total = float(day_row['total'])

    if 6 <= now.hour <= 20:
        hr_label = f"{prev_hour_start.strftime('%H:00')} - {prev_hour_end.strftime('%H:00')}"
        msg = (
            f"⏰ <b>รายงานยอดขายรายชั่วโมง (Hourly Sales)</b>\n"
            f"━━━━━━━━━━━━━━━━━━\n"
            f"📅 <b>ช่วงเวลา:</b> {hr_label}\n"
            f"💰 <b>ยอดชั่วโมงนี้:</b> <b>฿{hr_total:,.2f}</b> ({hr_count} บิล)\n\n"
            f"📈 <b>ยอดสะสมวันนี้ (ถึง {prev_hour_end.strftime('%H:00')} น.)</b>\n"
            f"━━━━━━━━━━━━━━━━━━\n"
            f"💰 <b>ยอดรวมทั้งวัน:</b> <b>฿{day_total:,.2f}</b>\n"
            f"📄 <b>บิลรวมทั้งสิ้น:</b> <b>{day_count} ใบ</b>\n"
            f"━━━━━━━━━━━━━━━━━━"
        )
        send_telegram(settings['token'], settings['chat_id'], msg)

    state['last_hourly_report'] = current_hour_str
    save_state(state)

# -----------------------------------------------------------------------------
# 🚀 1. Real-time POS System Error Alert (ดักจับ Error ทันที ไม่ต้องรอตี 5)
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
        hostname = host_match.group(1) if host_match else "เครื่องไม่ระบุ"

        err_type = "ข้อผิดพลาดระบบ"
        if "SocketException" in details:
            err_type = "เครือข่าย / ต่อฐานข้อมูลหลุด (Socket Timeout)"
        elif "Could not connect to MySQL" in details:
            err_type = "เชื่อมต่อ MySQL Server ไม่ได้"
        elif "Critical Exception" in details:
            err_type = "แอปพลิเคชันเกิดข้อผิดพลาดรุนแรง (Critical)"
        elif "PlatformDispatcher" in details:
            err_type = "การประมวลผลพื้นหลังล้มเหลว (Async Error)"

        cooldown_key = f"{hostname}:{err_type}"
        # Throttle: ไม่ส่งแจ้งเตือนซ้ำสำหรับเครื่องเดิม/อาการเดิมภายใน 15 นาที
        if cooldown_key in ERROR_COOLDOWNS and (now - ERROR_COOLDOWNS[cooldown_key]) < 900:
            continue

        ERROR_COOLDOWNS[cooldown_key] = now

        short_details = details
        if len(short_details) > 300:
            short_details = short_details[:300] + "..."

        msg = (
            f"🚨 <b>แจ้งเตือนข้อผิดพลาดระบบ (POS System Alert)</b>\n"
            f"━━━━━━━━━━━━━━━━━━\n"
            f"💻 <b>เครื่องที่พบปัญหา:</b> <code>{escape_html(hostname)}</code>\n"
            f"⚠️ <b>ประเภท:</b> <b>{escape_html(err_type)}</b>\n"
            f"⏰ <b>เวลา:</b> {created}\n"
            f"📝 <b>รายละเอียด:</b>\n<code>{escape_html(short_details)}</code>\n"
            f"━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>น้องเจนนี่ตรวจพบปัญหาหน้าร้าน แนะนำตรวจสอบการเชื่อมต่อหรือการทำงานของเครื่องนะคะ 😊🛠️</i>"
        )
        send_alert_multicast(settings, msg, priority="CRITICAL")
        time.sleep(0.3)

    save_state(state)

# -----------------------------------------------------------------------------
# 💽 2. Server Disk Space Warning (< 30% Free Space / > 70% Used)
# -----------------------------------------------------------------------------
def check_disk_space(settings, state):
    now = time.time()
    last_check = state.get('last_disk_check_timestamp', 0)
    # ตรวจเช็คทุก 30 นาที (1,800 วินาที)
    if now - last_check < 1800:
        return

    state['last_disk_check_timestamp'] = now

    nodes = [
        {"name": "🖥️ Proxmox Host (192.168.1.200)", "cmd": ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=3", "root@192.168.1.200", "df -P /"]},
        {"name": "📦 LXC 100 (MySQL Master)", "cmd": ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=3", "root@192.168.1.201", "df -P /"]},
        {"name": "📦 LXC 101 (Backend API)", "cmd": ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=3", "root@192.168.1.202", "df -P /"]},
        {"name": "🧠 LXC 104 (AI น้องเจนนี่)", "cmd": ["df", "-P", "/"]},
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

                    # เกณฑ์ตามที่พี่ติกำหนด: พื้นที่ว่างน้อยกว่า 30% (Use > 70%)
                    if free_pct < 30:
                        status_icon = "🔴" if free_pct < 15 else "🟡"
                        warnings.append(f"  • {node['name']}: ว่าง <b>{free_pct}%</b> (เหลือ {avail_gb:.1f} GB) {status_icon}")
        except Exception as e:
            print(f"Error checking disk for {node['name']}: {e}")

    if warnings:
        last_alert = state.get('last_disk_alert_timestamp', 0)
        # แจ้งเตือนซ้ำไม่เกิน 1 ครั้งในทุก 6 ชั่วโมงเพื่อไม่ให้รบกวน
        if now - last_alert > 21600:
            warn_text = "\n".join(warnings)
            msg = (
                f"💽 <b>แจ้งเตือนความจุฮาร์ดดิสก์เซิร์ฟเวอร์ (Disk Warning)</b>\n"
                f"━━━━━━━━━━━━━━━━━━\n"
                f"⚠️ <b>ตรวจพบเครื่องที่มีพื้นที่ว่างน้อยกว่า 30%:</b>\n"
                f"{warn_text}\n"
                f"━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>เกณฑ์เฝ้าระวัง: พื้นที่ว่างต่ำกว่า 30% แนะนำตรวจสอบหรือหมุนเวียนลบไฟล์สำรองเก่า (Backup Dump) เพื่อป้องกันระบบล็อกค่ะพี่ติ 😊🛠️</i>"
            )
            send_alert_multicast(settings, msg, priority="HIGH")
            state['last_disk_alert_timestamp'] = now

    save_state(state)

# -----------------------------------------------------------------------------
# 🔒 3. Security & Critical Audit Trail (ล็อกอินนอกเวลา & แก้ไขสำคัญ)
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

        # 1. การล็อกอินนอกเวลาทำการร้าน (ก่อน 06:00 น. หรือหลัง 20:30 น.)
        if act in ('ADMIN_LOGIN', 'USER_LOGIN') and created_dt:
            hr = created_dt.hour
            minute = created_dt.minute
            is_off_hours = (hr < 6) or (hr > 20) or (hr == 20 and minute > 30)
            if is_off_hours:
                time_str = created_dt.strftime('%H:%M น. (%d/%m/%Y)')
                msg = (
                    f"🔒 <b>แจ้งเตือนความปลอดภัย: ล็อกอินนอกเวลาทำการ</b>\n"
                    f"━━━━━━━━━━━━━━━━━━\n"
                    f"👤 <b>การเข้าสู่ระบบ:</b> <code>{escape_html(act)}</code>\n"
                    f"⏰ <b>เวลา:</b> {time_str}\n"
                    f"📝 <b>รายละเอียด:</b> {escape_html(details)}\n"
                    f"━━━━━━━━━━━━━━━━━━"
                )
                send_alert_multicast(settings, msg, priority="HIGH")
                time.sleep(0.3)

        # 2. การแก้ไขราคาขาย / ลบสินค้า / รีเซ็ตแต้ม
        elif act in ('UPDATE_PRODUCT_PRICE', 'DELETE_PRODUCT', 'RESET_ALL_POINTS'):
            time_str = created_dt.strftime('%H:%M น. (%d/%m/%Y)') if created_dt else ""
            msg = (
                f"🛡️ <b>บันทึกกิจกรรมสำคัญ (Audit Trail)</b>\n"
                f"━━━━━━━━━━━━━━━━━━\n"
                f"⚠️ <b>การดำเนินการ:</b> <b>{escape_html(act)}</b>\n"
                f"⏰ <b>เวลา:</b> {time_str}\n"
                f"📝 <b>รายละเอียด:</b>\n<code>{escape_html(details)}</code>\n"
                f"━━━━━━━━━━━━━━━━━━"
            )
            send_alert_multicast(settings, msg, priority="NORMAL")
            time.sleep(0.3)

    save_state(state)

# -----------------------------------------------------------------------------
# 🚚 4. Logistics Watchdog (งานส่งของตกค้างค้างส่งช่วงปิดร้าน)
# -----------------------------------------------------------------------------
def check_overdue_deliveries(cur, settings, state):
    now = datetime.datetime.now()
    today_str = now.strftime('%Y-%m-%d')
    # ตรวจสอบตอน 18:30 น. (ช่วงปิดร้าน) วันละ 1 ครั้ง
    if now.hour == 18 and now.minute >= 30 and state.get('last_overdue_delivery_report') != today_str:
        cur.execute("""
            SELECT dj.orderId, dj.status, dj.createdAt, o.grandTotal,
                   c.firstName, c.lastName, c.phone
            FROM delivery_jobs dj
            LEFT JOIN `order` o ON o.id = dj.orderId
            LEFT JOIN customer c ON c.id = o.customerId
            WHERE dj.status IN ('PENDING', 'SHIPPING') AND DATE(dj.createdAt) = CURDATE()
            ORDER BY dj.createdAt ASC
            LIMIT 10
        """)
        jobs = cur.fetchall()
        if jobs:
            items_summary = ""
            for j in jobs[:5]:
                cname = f"{j.get('firstName', '')} {j.get('lastName', '')}".strip() or "ทั่วไป"
                items_summary += f"  • บิล #{j['orderId']}: {escape_html(cname)} (สถานะ: {j['status']})\n"
            if len(jobs) > 5:
                items_summary += f"  <i>...และอีก {len(jobs)-5} รายการ</i>\n"

            msg = (
                f"🚚 <b>แจ้งเตือนงานจัดส่งตกค้าง (Pending Deliveries)</b>\n"
                f"━━━━━━━━━━━━━━━━━━\n"
                f"⏰ <b>เวลา: 18:30 น. (ช่วงปิดร้าน)</b>\n"
                f"📦 <b>พบงานที่ยังไม่ปิดงานสำเร็จ {len(jobs)} งาน:</b>\n"
                f"{items_summary}"
                f"━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>กรุณาตรวจสอบคนขับรถและเคลียร์สถานะส่งของก่อนปิดร้านนะคะ 😊🚛</i>"
            )
            send_alert_multicast(settings, msg, priority="HIGH")

        state['last_overdue_delivery_report'] = today_str
        save_state(state)

def main():
    print("🚀 SmartPOS Independent Telegram Notifier Daemon starting...")
    conn = get_db()
    with conn.cursor() as cur:
        state = load_state(cur)
        print(f"✅ Initialized state: last_order_id={state['last_order_id']}, last_ledger_id={state['last_ledger_id']}, last_err_id={state.get('last_app_error_id', 0)}")
    conn.close()

    while True:
        try:
            conn = get_db()
            with conn.cursor() as cur:
                settings = get_settings(cur)
                if settings['enabled']:
                    check_new_orders(cur, settings, state)
                    check_void_orders(cur, settings, state)
                    check_stock_adjustments(cur, settings, state)
                    check_hourly_sales(cur, settings, state)
                    
                    # 🚀 Watchdog Enhancements
                    check_system_errors(cur, settings, state)
                    check_security_audit(cur, settings, state)
                    check_overdue_deliveries(cur, settings, state)
            conn.close()

            # Disk Space Check (runs every 30 mins)
            check_disk_space(settings, state)

        except Exception as e:
            print(f"⚠️ Error in notifier loop: {e}")
            try:
                conn.close()
            except Exception:
                pass

        time.sleep(2)

if __name__ == '__main__':
    main()
