import json
import subprocess
import sqlite3
import shutil
import datetime

# 0. Backup DB
db_path = '/opt/n8n_data/database.sqlite'
bak_path = f"/opt/n8n_data/database.sqlite.bak_before_cli_import_{datetime.datetime.now().strftime('%Y%m%d_%H%M%S')}"
shutil.copy2(db_path, bak_path)
print(f"âœ… Created backup: {bak_path}")

# ==============================================================================
# 1. BUILD pos_hourly_sales_01 JSON
# ==============================================================================
with open('/opt/n8n_data/wf_hourly_sales.json', 'r', encoding='utf-8') as f:
    hourly_wf_raw = json.load(f)

hourly_wf = hourly_wf_raw[0] if isinstance(hourly_wf_raw, list) else hourly_wf_raw
hourly_wf['id'] = 'pos_hourly_sales_01'
hourly_wf['name'] = 'â° à¸£à¸²à¸¢à¸‡à¸²à¸™à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸£à¸²à¸¢à¸Šà¸±à¹ˆà¸§à¹‚à¸¡à¸‡ (Hourly Sales)'
hourly_wf['active'] = True

for n in hourly_wf['nodes']:
    if n.get('type') == 'n8n-nodes-base.mySql':
        n['parameters']['query'] = "SELECT (SELECT setting_value FROM system_settings WHERE setting_key = 'telegram_notify_hourly_sales' LIMIT 1) as isEnabled, COUNT(*) as totalBills, COALESCE(SUM(grandTotal), 0) as totalSales, SUM(CASE WHEN createdAt >= NOW() - INTERVAL 1 HOUR THEN 1 ELSE 0 END) as hourlyBills, COALESCE(SUM(CASE WHEN createdAt >= NOW() - INTERVAL 1 HOUR THEN grandTotal ELSE 0 END), 0) as hourlySales FROM `order` WHERE status = 'COMPLETED' AND createdAt >= CURDATE();"
    elif n.get('type') == 'n8n-nodes-base.code':
        n['parameters']['jsCode'] = r'''const data = $input.first().json;
const isEnabled = String(data.isEnabled).toLowerCase() === 'true' || data.isEnabled === '1' || data.isEnabled === 1;
const isManualOrWebhook = $execution?.mode === 'manual' || $execution?.mode === 'webhook';

// ðŸ›‘ à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸ªà¸§à¸´à¸•à¸Šà¹Œà¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸ˆà¸²à¸ system_settings à¸‚à¸­à¸‡ POS Desktop
if (!isManualOrWebhook && !isEnabled) {
  return []; // à¸›à¸´à¸”à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸ˆà¸²à¸à¸«à¸™à¹‰à¸² POS Desktop -> à¹„à¸¡à¹ˆà¸ªà¹ˆà¸‡à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡
}

const now = new Date();

const parts = new Intl.DateTimeFormat('en-US', {
  timeZone: 'Asia/Bangkok',
  weekday: 'short',
  hour: 'numeric',
  hour12: false
}).formatToParts(now);

const currentHour = parseInt(parts.find(p => p.type === 'hour')?.value || '0', 10);
const currentDay = parts.find(p => p.type === 'weekday')?.value;

// ðŸ›‘ à¸§à¸±à¸™à¸­à¸²à¸—à¸´à¸•à¸¢à¹Œà¸£à¹‰à¸²à¸™à¸›à¸´à¸”: à¹„à¸¡à¹ˆà¸ªà¹ˆà¸‡à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸¢à¸­à¸”à¸‚à¸²à¸¢
if (!isManualOrWebhook && currentDay === 'Sun') {
  return [];
}

if (!isManualOrWebhook && (currentHour < 8 || currentHour > 17)) {
  return [];
}

const prevHour = (currentHour - 1 + 24) % 24;
const hourLabel = `${String(prevHour).padStart(2, '0')}:00 - ${String(currentHour).padStart(2, '0')}:00`;

const hTotal = Number(data.hourlySales || 0).toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2});
const hCount = data.hourlyBills || 0;
const dTotal = Number(data.totalSales || 0).toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2});
const dCount = data.totalBills || 0;

let header = 'â° <b>à¸£à¸²à¸¢à¸‡à¸²à¸™à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸£à¸²à¸¢à¸Šà¸±à¹ˆà¸§à¹‚à¸¡à¸‡ (n8n Hub)</b>';
if (currentHour === 8) {
  header = 'ðŸŒ… <b>à¸ªà¸£à¸¸à¸›à¸¢à¸­à¸”à¹€à¸›à¸´à¸”à¸£à¹‰à¸²à¸™à¸Šà¸±à¹ˆà¸§à¹‚à¸¡à¸‡à¹à¸£à¸ (n8n Hub)</b>';
} else if (currentHour === 17) {
  header = 'ðŸ <b>à¸ªà¸£à¸¸à¸›à¸¢à¸­à¸”à¸›à¸´à¸”à¸£à¹‰à¸²à¸™à¸›à¸£à¸°à¸ˆà¸³à¸§à¸±à¸™ (n8n Hub)</b>';
}

const text = `${header}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ“… <b>à¸Šà¹ˆà¸§à¸‡à¹€à¸§à¸¥à¸²:</b> ${hourLabel} à¸™.\nðŸ’° <b>à¸¢à¸­à¸”à¸Šà¸±à¹ˆà¸§à¹‚à¸¡à¸‡à¸™à¸µà¹‰:</b> à¸¿${hTotal} (${hCount} à¸šà¸´à¸¥)\n\nðŸ“ˆ <b>à¸¢à¸­à¸”à¸ªà¸°à¸ªà¸¡à¸§à¸±à¸™à¸™à¸µà¹‰</b> (à¸–à¸¶à¸‡ ${String(currentHour).padStart(2, '0')}:00 à¸™.)\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ’° <b>à¸¢à¸­à¸”à¸£à¸§à¸¡:</b> à¸¿${dTotal}\nðŸ“„ <b>à¸šà¸´à¸¥à¸£à¸§à¸¡:</b> ${dCount} à¹ƒà¸š\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸª <i>à¹€à¸§à¸¥à¸²à¸—à¸³à¸à¸²à¸£à¸£à¹‰à¸²à¸™ à¸ª.à¸šà¸£à¸´à¸à¸²à¸£: à¸ˆà¸±à¸™à¸—à¸£à¹Œ - à¹€à¸ªà¸²à¸£à¹Œ 07:00 - 17:00 à¸™. (à¸§à¸±à¸™à¸­à¸²à¸—à¸´à¸•à¸¢à¹Œà¸›à¸´à¸”à¸—à¸³à¸à¸²à¸£)</i>\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;

return [{ json: { text } }];'''

with open('/opt/n8n_data/clean_hourly.json', 'w', encoding='utf-8') as f:
    json.dump([hourly_wf], f, ensure_ascii=False, indent=2)

# ==============================================================================
# 2. BUILD pos_low_stock_01 JSON
# ==============================================================================
with open('/opt/n8n_data/wf_low_stock.json', 'r', encoding='utf-8') as f:
    low_stock_raw = json.load(f)

low_stock_wf = low_stock_raw[0] if isinstance(low_stock_raw, list) else low_stock_raw
low_stock_wf['id'] = 'pos_low_stock_01'
low_stock_wf['name'] = 'ðŸ“¦ à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸ªà¸´à¸™à¸„à¹‰à¸²à¸ªà¸•à¹‡à¸­à¸à¸•à¹ˆà¸³ (Low Stock Alert)'
low_stock_wf['active'] = True

with open('/opt/n8n_data/clean_low_stock.json', 'w', encoding='utf-8') as f:
    json.dump([low_stock_wf], f, ensure_ascii=False, indent=2)

# ==============================================================================
# 3. BUILD pos_oil_price_alert_01 JSON
# ==============================================================================
with open('/opt/n8n_data/wf_oil_price_alert.json', 'r', encoding='utf-8') as f:
    oil_raw = json.load(f)

oil_wf = oil_raw[0] if isinstance(oil_raw, list) else oil_raw
oil_wf['id'] = 'pos_oil_price_alert_01'
oil_wf['name'] = 'â›½ à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹à¸¥à¸°à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸£à¸²à¸„à¸²à¸™à¹‰à¸³à¸¡à¸±à¸™à¸§à¸±à¸™à¸£à¸¸à¹ˆà¸‡à¸‚à¸¶à¹‰à¸™ (Oil Price Tomorrow Alert)'
oil_wf['active'] = True

for n in oil_wf['nodes']:
    if n.get('type') == 'n8n-nodes-base.scheduleTrigger':
        n['name'] = 'à¸•à¸£à¸§à¸ˆà¹€à¸Šà¹‡à¸„à¹€à¸§à¸¥à¸² 19:05 à¸™. à¸—à¸¸à¸à¸§à¸±à¸™'
        n['parameters'] = {
            "rule": {
                "interval": [
                    {
                        "field": "cronExpression",
                        "expression": "5 19 * * *"
                    }
                ]
            }
        }
    elif n.get('type') == 'n8n-nodes-base.code':
        # Ensure it sends to PosGPS
        code = n['parameters']['jsCode']
        code = code.replace("7839145001:AAGYNOWwm1qCZBGpVxXpGza_RhF6pvBtdy8", "8410912861:AAHbx46faZGY4_P__oz9j7CvS6YTCQP3FWg")
        code = code.replace("-5576020223", "-5507041706")
        code = code.replace("5637538985", "-5507041706")
        n['parameters']['jsCode'] = code

with open('/opt/n8n_data/clean_oil.json', 'w', encoding='utf-8') as f:
    json.dump([oil_wf], f, ensure_ascii=False, indent=2)

# ==============================================================================
# 4. BUILD pos_events_hub_01 JSON
# ==============================================================================
with open('/opt/n8n_data/wf_events_hub.json', 'r', encoding='utf-8') as f:
    events_raw = json.load(f)

events_wf = events_raw[0] if isinstance(events_raw, list) else events_raw
events_wf['id'] = 'pos_events_hub_01'
events_wf['name'] = 'ðŸ”” à¸¨à¸¹à¸™à¸¢à¹Œà¸à¸¥à¸²à¸‡à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™ POS Desktop (POS Events Hub)'
events_wf['active'] = True

# Robust JS Code with strict GPS routing
events_code = r'''// 1. à¸”à¸¶à¸‡à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ˆà¸²à¸ Webhook Payload
const webhookData = $('Webhook Trigger').first()?.json || {};
const body = webhookData.body || webhookData;
const event = String(body.event || '').toLowerCase();
const rawMessage = body.message || body.text || '';
const data = body.data || {};
const source = body.source || 'POS_DESKTOP';

// 2. à¸”à¸¶à¸‡à¸à¸²à¸£à¸•à¸±à¹‰à¸‡à¸„à¹ˆà¸²à¸ˆà¸²à¸ MySQL (system_settings)
let settings = {};
try {
  const settingRows = $('Fetch System Settings').all().map(item => item.json);
  for (const row of settingRows) {
    if (row.setting_key) {
      settings[row.setting_key] = String(row.setting_value).toLowerCase() === 'true' || row.setting_value === '1' || row.setting_value === 1;
    }
  }
} catch (e) {
  settings = {};
}

// à¸à¸³à¸«à¸™à¸” Bot Token à¹à¸¥à¸° Chat ID à¸à¸¥à¸²à¸‡
const NOTIFY_BOT_TOKEN = '7839145001:AAGYNOWwm1qCZBGpVxXpGza_RhF6pvBtdy8';
const NOTIFY_CHAT_ID = '-5576020223';
const GPS_BOT_TOKEN = '8410912861:AAHbx46faZGY4_P__oz9j7CvS6YTCQP3FWg';
const GPS_CHAT_ID = '-5507041706';
const DEFAULT_LINE_TOKEN = 'AMfjNIIHGqjpGoDnwXvJpOICWRJwekvmHr/TD3eIdGjG5D/ti/de+1H7hG1CYa78JFUdgrHJMZCq0wznkxCosr3B6QUHIvKuPSIO/BFVzs61MewKv8Xxmn1RYFczOKSra6HwFDQ65cCrhIcIcmlPuwdB04t89/1O/w1cDnyilFU=';

function escapeHtml(text) {
  if (!text) return '';
  return String(text).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

function formatMarkdownToHtml(md) {
  if (!md) return '';
  let str = String(md);
  str = str.replace(/\*(.*?)\*/g, '<b>$1</b>');
  str = str.replace(/_(.*?)_/g, '<i>$1</i>');
  str = str.replace(/`(.*?)`/g, '<code>$1</code>');
  if (!str.includes('n8n Hub') && !str.includes('S-Mart')) {
    str += '\n\nðŸ¤– <i>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸œà¹ˆà¸²à¸™ n8n Hub (LXC 105)</i>';
  }
  return str;
}

// ðŸŸ¢ LINE OA Events
if (event === 'line_push_message') {
  const to = body.to || body.userId || data.to || data.userId;
  const text = body.text || data.text || '';
  if (to && text) {
    return [{ json: { channel: 'line', to, lineToken: body.lineToken || DEFAULT_LINE_TOKEN, messages: [{ type: 'text', text }] } }];
  }
} else if (event === 'line_push_image') {
  const to = body.to || body.userId || data.to || data.userId;
  const imageUrl = body.imageUrl || data.imageUrl;
  const previewUrl = body.previewUrl || data.previewUrl || imageUrl;
  if (to && imageUrl) {
    return [{ json: { channel: 'line', to, lineToken: body.lineToken || DEFAULT_LINE_TOKEN, messages: [{ type: 'image', originalContentUrl: imageUrl, previewImageUrl: previewUrl }] } }];
  }
} else if (event === 'line_push_flex') {
  const to = body.to || body.userId || data.to || data.userId;
  const altText = body.altText || data.altText || 'à¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆ / à¸£à¸²à¸¢à¸à¸²à¸£à¸ˆà¸²à¸à¸£à¹‰à¸²à¸™ S-Mart';
  const contents = body.contents || data.contents;
  if (to && contents) {
    return [{ json: { channel: 'line', to, lineToken: body.lineToken || DEFAULT_LINE_TOKEN, messages: [{ type: 'flex', altText, contents }] } }];
  }
}

// ðŸšš 3.0 à¸ªà¸±à¸à¸à¸²à¸“ GPS / à¸ªà¸•à¸²à¸£à¹Œà¸—à¸£à¸– / à¸”à¸±à¸šà¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸¢à¸™à¸•à¹Œ -> à¹€à¸‚à¹‰à¸²à¸«à¹‰à¸­à¸‡ POS-GPS 100%
if (event === 'gps_engine' || event === 'gps_status' || event.startsWith('gps')) {
  const vehicle = data.vehicle || body.vehicle || 'à¸£à¸–à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡';
  const status = data.status || body.status || '';
  let text = '';
  
  if (rawMessage) {
    text = formatMarkdownToHtml(rawMessage);
  } else if (status === 'online' || status === 'started') {
    text = `ðŸŸ¢ <b>${escapeHtml(vehicle)} à¸ªà¸•à¸²à¸£à¹Œà¸—à¸£à¸–à¹à¸¥à¹‰à¸§!</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ“¡ à¸£à¸°à¸šà¸š GPS à¸­à¸­à¸™à¹„à¸¥à¸™à¹Œà¹à¸¥à¸°à¸à¸³à¸¥à¸±à¸‡à¸ªà¹ˆà¸‡à¸ªà¸±à¸à¸à¸²à¸“\nâ° <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸•à¸´à¸”à¸•à¸²à¸¡à¸à¸­à¸‡à¸£à¸– S-Mart Logistics</i>`;
  } else {
    text = `ðŸ›‘ <b>${escapeHtml(vehicle)} à¸”à¸±à¸šà¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡!</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nâš ï¸ à¸ªà¸±à¸à¸à¸²à¸“ GPS à¸‚à¸²à¸”à¸«à¸²à¸¢ à¸«à¸£à¸·à¸­à¸”à¸±à¸šà¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸¢à¸™à¸•à¹Œà¹€à¸à¸´à¸™ 2 à¸™à¸²à¸—à¸µ\nâ° <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸•à¸´à¸”à¸•à¸²à¸¡à¸à¸­à¸‡à¸£à¸– S-Mart Logistics</i>`;
  }
  
  return [{ json: { channel: 'telegram', text, botToken: GPS_BOT_TOKEN, targetChatId: GPS_CHAT_ID } }];
}

// ðŸšš 3.1 à¸‡à¸²à¸™à¸ˆà¸±à¸”à¸ªà¹ˆà¸‡: à¸›à¸¥à¹ˆà¸­à¸¢à¸£à¸– (Out for Delivery) -> à¹€à¸‚à¹‰à¸²à¸«à¹‰à¸­à¸‡ POS-GPS 100%
if (event === 'delivery_departure') {
  const oid = body.orderId || data.orderId || '-';
  const cname = body.customerName || data.customerName || '-';
  const driver = body.driver || data.driver || '-';
  const vehicle = body.vehicle || data.vehicle || '-';
  const phone = body.customerPhone || data.customerPhone;
  const addr = body.address || data.address;
  const amt = Number(body.totalAmount || data.totalAmount || 0);
  const isCod = body.isCod === true || body.paymentMethod === 'cod';
  const isPaid = body.paymentMethod === 'paid';
  
  let paymentText = '';
  if (isPaid) {
    paymentText = 'ðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸŸ¢ <b>à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™à¹à¸¥à¹‰à¸§ (à¹„à¸¡à¹ˆà¸•à¹‰à¸­à¸‡à¹€à¸à¹‡à¸šà¹€à¸‡à¸´à¸™)</b>';
  } else if (isCod) {
    paymentText = `ðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸ”´ <b>à¹€à¸à¹‡à¸šà¹€à¸‡à¸´à¸™à¸›à¸¥à¸²à¸¢à¸—à¸²à¸‡ (COD) à¸¿${amt.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})}</b>`;
  } else if (amt > 0) {
    paymentText = `ðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸ“ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²à¸¥à¸‡à¸šà¸±à¸à¸Šà¸µ (à¸¢à¸­à¸”à¸«à¸™à¸µà¹‰ à¸¿${amt.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})})</b>`;
  } else {
    paymentText = 'ðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸŸ¢ <b>à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™à¹à¸¥à¹‰à¸§</b>';
  }

  const phoneStr = phone ? `\nðŸ“ž <b>à¹€à¸šà¸­à¸£à¹Œà¹‚à¸—à¸£:</b> <code>${escapeHtml(phone)}</code>` : '';
  const addrStr = addr ? `\nðŸ  <b>à¹„à¸›à¸ªà¹ˆà¸‡à¸—à¸µà¹ˆ:</b> ${escapeHtml(addr)}` : '';
  const destStr = body.destinationUrl ? `\nðŸ“ <b>à¸žà¸´à¸à¸±à¸”à¸›à¸¥à¸²à¸¢à¸—à¸²à¸‡:</b> <a href="${body.destinationUrl}">à¹€à¸›à¸´à¸” Google Maps</a>` : '';
  const track = body.trackingUrl ? `\nðŸ—ºï¸ <b>à¸¥à¸´à¸‡à¸à¹Œà¸•à¸´à¸”à¸•à¸²à¸¡à¸£à¸–à¸ªà¸”:</b> <a href="${body.trackingUrl}">à¹€à¸›à¸´à¸”à¸”à¸¹ GPS à¸ªà¸”</a>` : '';

  const text = `ðŸšš <b>à¸›à¸¥à¹ˆà¸­à¸¢à¸£à¸–à¸ˆà¸±à¸”à¸ªà¹ˆà¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²</b> (Out for Delivery)\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸš› <b>à¸£à¸–:</b> <code>${escapeHtml(vehicle)}</code>\nðŸ”– <b>à¸šà¸´à¸¥:</b> #${oid}\nâ° <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })} à¸™.\nðŸ‘¤ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²:</b> <b>${escapeHtml(cname)}</b>${phoneStr}${addrStr}\nðŸ‘· <b>à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸ªà¹ˆà¸‡:</b> ${escapeHtml(driver)}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n${paymentText}${destStr}${track}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸œà¹ˆà¸²à¸™ n8n Hub (LXC 105)</i>`;

  return [{ json: { channel: 'telegram', text, botToken: GPS_BOT_TOKEN, targetChatId: GPS_CHAT_ID } }];
}

// ðŸšš 3.2 à¸‡à¸²à¸™à¸ˆà¸±à¸”à¸ªà¹ˆà¸‡: à¸£à¸–à¸–à¸¶à¸‡à¸ˆà¸¸à¸”à¸ªà¹ˆà¸‡ (Arrived) -> à¹€à¸‚à¹‰à¸²à¸«à¹‰à¸­à¸‡ POS-GPS 100%
if (event === 'delivery_arrived') {
  const oid = body.orderId || data.orderId || '-';
  const cname = body.customerName || data.customerName || '-';
  const phone = body.customerPhone || data.customerPhone || '';
  const addr = body.customerAddress || data.customerAddress || '';
  const vehicle = body.vehicle || data.vehicle || 'à¸£à¸–à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡';
  const driver = body.driver || data.driver || '-';
  const amt = Number(body.price || data.price || 0);
  const isCod = body.isCod === true || data.isCod === true;
  const payMethod = String(body.paymentMethod || data.paymentMethod || '').toLowerCase();
  
  let paymentText = '';
  if (isCod || payMethod === 'cod') {
    paymentText = `\nðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸ”´ <b>à¹€à¸à¹‡à¸šà¹€à¸‡à¸´à¸™à¸›à¸¥à¸²à¸¢à¸—à¸²à¸‡ (COD) à¸¿${amt.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})}</b>`;
  } else if (payMethod.includes('credit') || payMethod.includes('à¹€à¸Šà¸·à¹ˆà¸­') || payMethod.includes('à¸¥à¸‡à¸šà¸±à¸à¸Šà¸µ')) {
    paymentText = `\nðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸ“ <b>à¸¥à¸‡à¸šà¸±à¸à¸Šà¸µ/à¸‚à¸²à¸¢à¹€à¸Šà¸·à¹ˆà¸­ (à¹€à¸‹à¹‡à¸™à¸£à¸±à¸šà¸‚à¸­à¸‡)</b>`;
  } else {
    paymentText = `\nðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸŸ¢ <b>à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™à¹à¸¥à¹‰à¸§ (à¹„à¸¡à¹ˆà¸•à¹‰à¸­à¸‡à¹€à¸à¹‡à¸šà¹€à¸‡à¸´à¸™)</b>`;
  }

  const phoneStr = phone ? `\nðŸ“ž <b>à¹€à¸šà¸­à¸£à¹Œà¹‚à¸—à¸£:</b> <code>${escapeHtml(phone)}</code>` : '';
  const addrStr = addr ? `\nðŸ  <b>à¸ªà¸–à¸²à¸™à¸—à¸µà¹ˆà¸ªà¹ˆà¸‡:</b> ${escapeHtml(addr)}` : '';
  const locStr = body.locationUrl ? `\nðŸ“ <a href="${body.locationUrl}">ðŸ—ºï¸ à¸”à¸¹à¸•à¸³à¹à¸«à¸™à¹ˆà¸‡à¸—à¸µà¹ˆà¸ˆà¸­à¸”à¸£à¸–à¸ˆà¸£à¸´à¸‡</a>` : '';

  const text = `ðŸ“ <b>[${escapeHtml(vehicle)}] à¸–à¸¶à¸‡à¸ˆà¸¸à¸”à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡à¹à¸¥à¹‰à¸§!</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ”– <b>à¸šà¸´à¸¥:</b> <b>#${oid}</b>\nâ° <b>à¹€à¸§à¸¥à¸²à¸–à¸¶à¸‡:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })} à¸™.\nðŸ‘¤ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²:</b> <b>${escapeHtml(cname)}</b>${phoneStr}${addrStr}\nðŸ‘· <b>à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸ªà¹ˆà¸‡:</b> ${escapeHtml(driver)}${paymentText}${locStr}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸•à¸´à¸”à¸•à¸²à¸¡à¸à¸­à¸‡à¸£à¸– S-Mart Logistics</i>`;

  return [{ json: { channel: 'telegram', text, botToken: GPS_BOT_TOKEN, targetChatId: GPS_CHAT_ID } }];
}

// ðŸšš 3.3 à¸‡à¸²à¸™à¸ˆà¸±à¸”à¸ªà¹ˆà¸‡: à¸ªà¹ˆà¸‡à¸ªà¸³à¹€à¸£à¹‡à¸ˆ (Completed) -> à¹€à¸‚à¹‰à¸²à¸«à¹‰à¸­à¸‡ POS-GPS 100%
if (event === 'delivery_completed') {
  const oid = body.orderId || data.orderId || '-';
  const cname = body.customerName || data.customerName || '-';
  const driver = body.driver || data.driver || '-';
  const vehicle = body.vehicle || data.vehicle || '-';
  const amt = Number(body.totalAmount || data.totalAmount || 0);
  const collectedCod = body.collectedCod != null ? Number(body.collectedCod) : null;
  const isCodCollected = collectedCod !== null && collectedCod > 0;
  
  let paymentText = '';
  if (isCodCollected) {
    paymentText = `\nðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸ’µ <b>à¹€à¸à¹‡à¸šà¹€à¸‡à¸´à¸™ COD à¸ªà¸³à¹€à¸£à¹‡à¸ˆ à¸¿${collectedCod.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})}</b> (à¹€à¸‡à¸´à¸™à¸­à¸¢à¸¹à¹ˆà¸—à¸µà¹ˆ ${escapeHtml(driver)})`;
  } else if (amt > 0) {
    paymentText = `\nðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸ“ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²à¸¥à¸‡à¸šà¸±à¸à¸Šà¸µ (à¸¢à¸­à¸”à¸«à¸™à¸µà¹‰ à¸¿${amt.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})})</b>`;
  } else {
    paymentText = `\nðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸŸ¢ <b>à¸ªà¹ˆà¸‡à¸¡à¸­à¸šà¸ªà¸´à¸™à¸„à¹‰à¸²à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢ (à¸Šà¸³à¸£à¸°à¹à¸¥à¹‰à¸§)</b>`;
  }

  const loc = body.locationUrl ? `\nðŸ“ <b>à¸žà¸´à¸à¸±à¸”à¸›à¸´à¸”à¸‡à¸²à¸™à¸ˆà¸£à¸´à¸‡:</b> <a href="${body.locationUrl}">à¸”à¸¹à¸•à¸³à¹à¸«à¸™à¹ˆà¸‡à¸šà¸™ Maps</a>` : '';
  const noteStr = body.note ? `\nðŸ“ <b>à¸«à¸¡à¸²à¸¢à¹€à¸«à¸•à¸¸:</b> ${escapeHtml(body.note)}` : '';

  const text = `ðŸ <b>à¸£à¸–à¸ªà¹ˆà¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²à¹€à¸ªà¸£à¹‡à¸ˆà¸ªà¸´à¹‰à¸™ & à¸à¸³à¸¥à¸±à¸‡à¸à¸¥à¸±à¸šà¸£à¹‰à¸²à¸™</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ”– <b>à¸šà¸´à¸¥:</b> #${oid}\nðŸš› <b>à¸£à¸–:</b> <code>${escapeHtml(vehicle)}</code>\nðŸ‘¨â€âœˆï¸ <b>à¸„à¸™à¸‚à¸±à¸š:</b> ${escapeHtml(driver)}\nðŸ‘¤ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²:</b> ${escapeHtml(cname)}\nâ° <b>à¹€à¸§à¸¥à¸²à¸›à¸´à¸”à¸‡à¸²à¸™:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })} à¸™.${paymentText}${noteStr}${loc}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸œà¹ˆà¸²à¸™ n8n Hub (LXC 105)</i>`;

  return [{ json: { channel: 'telegram', text, botToken: GPS_BOT_TOKEN, targetChatId: GPS_CHAT_ID } }];
}

// 3.4 à¸¥à¸šà¸šà¸´à¸¥ / à¸¢à¸à¹€à¸¥à¸´à¸à¸šà¸´à¸¥ (telegram_notify_delete_bill)
if (event === 'delete_bill' || event === 'void_bill' || event === 'void_order') {
  if (settings['telegram_notify_delete_bill'] === false) return [];
  const billId = data.orderId || data.billId || body.orderId || '-';
  const reason = data.reason || body.reason || 'à¹„à¸¡à¹ˆà¸£à¸°à¸šà¸¸à¸ªà¸²à¹€à¸«à¸•à¸¸';
  const cashier = data.cashier || body.cashier || data.userName || 'à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™';
  const amount = Number(data.totalAmount || data.grandTotal || body.totalAmount || 0);
  const amtStr = amount > 0 ? `\nðŸ’° <b>à¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¸šà¸´à¸¥:</b> à¸¿${amount.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}` : '';
  
  const text = `ðŸš« <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸à¸²à¸£à¸¢à¸à¹€à¸¥à¸´à¸à¸šà¸´à¸¥ (Void Bill)</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ§¾ <b>à¸šà¸´à¸¥:</b> #${billId}${amtStr}\nðŸ‘¤ <b>à¸œà¸¹à¹‰à¸¢à¸à¹€à¸¥à¸´à¸:</b> ${escapeHtml(cashier)}\nðŸ“ <b>à¹€à¸«à¸•à¸¸à¸œà¸¥:</b> ${escapeHtml(reason)}\nðŸ“… <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.5 à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰ / à¸Šà¸³à¸£à¸°à¸«à¸™à¸µà¹‰ / à¸¥à¸‡à¸šà¸±à¸à¸Šà¸µ (telegram_notify_debt)
if (event === 'debt' || event === 'debt_payment' || event === 'credit_sale') {
  if (settings['telegram_notify_debt'] === false) return [];
  const isPay = event === 'debt_payment' || data.type === 'PAYMENT';
  const cname = data.customerName || body.customerName || 'à¸¥à¸¹à¸à¸„à¹‰à¸²';
  const amt = Number(data.amount || data.paidAmount || data.grandTotal || body.amount || 0);
  const remain = data.remainingDebt != null ? Number(data.remainingDebt) : null;
  const cashier = data.cashier || body.cashier || 'à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™';
  
  let title = isPay ? 'ðŸ’µ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¸«à¸™à¸µà¹‰ (Debt Payment)</b>' : 'ðŸ“ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸¥à¸¹à¸à¸„à¹‰à¸²à¸¥à¸‡à¸šà¸±à¸à¸Šà¸µ (Credit Sale)</b>';
  let remainStr = remain != null ? `\nðŸ’³ <b>à¸«à¸™à¸µà¹‰à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­:</b> à¸¿${remain.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}` : '';
  
  const text = `${title}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ‘¤ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²:</b> ${escapeHtml(cname)}\nðŸ’° <b>à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™:</b> à¸¿${amt.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}${remainStr}\nðŸ‘· <b>à¸œà¸¹à¹‰à¸—à¸³à¸£à¸²à¸¢à¸à¸²à¸£:</b> ${escapeHtml(cashier)}\nðŸ“… <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.6 à¸›à¸´à¸”à¸à¸°à¸¥à¸´à¹‰à¸™à¸Šà¸±à¸ (telegram_notify_shift_close)
if (event === 'shift_close') {
  if (settings['telegram_notify_shift_close'] === false) return [];
  const shiftId = data.shiftId || body.shiftId || '-';
  const cashier = data.cashier || body.cashier || 'à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™';
  const totalSales = Number(data.totalSales || body.totalSales || 0);
  const expectedCash = Number(data.expectedCash || body.expectedCash || 0);
  const actualCash = Number(data.actualCash || body.actualCash || 0);
  const diff = actualCash - expectedCash;
  const diffStr = diff === 0 ? 'ðŸŸ¢ à¸•à¸£à¸‡à¹€à¸›à¹Šà¸°' : (diff > 0 ? `ðŸ”º à¹€à¸à¸´à¸™ à¸¿${diff.toFixed(2)}` : `ðŸ”» à¸‚à¸²à¸” à¸¿${Math.abs(diff).toFixed(2)}`);
  
  const text = `ðŸ”’ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸›à¸´à¸”à¸à¸°à¸¥à¸´à¹‰à¸™à¸Šà¸±à¸ (Shift Closed)</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ·ï¸ <b>à¸à¸°à¸—à¸µà¹ˆ:</b> #${shiftId}\nðŸ‘¤ <b>à¸œà¸¹à¹‰à¸›à¸´à¸”à¸à¸°:</b> ${escapeHtml(cashier)}\nðŸ’° <b>à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸£à¸§à¸¡:</b> à¸¿${totalSales.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}\nðŸ’µ <b>à¹€à¸‡à¸´à¸™à¸ªà¸”à¹ƒà¸™à¸¥à¸´à¹‰à¸™à¸Šà¸±à¸:</b> à¸¿${actualCash.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}\nðŸ“Š <b>à¸œà¸¥à¸•à¹ˆà¸²à¸‡:</b> ${diffStr}\nðŸ“… <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.7 à¸›à¸£à¸±à¸šà¸ªà¸•à¹‡à¸­à¸à¸ªà¸´à¸™à¸„à¹‰à¸² (telegram_notify_stock_adjust)
if (event === 'stock_adjust') {
  if (settings['telegram_notify_stock_adjust'] === false) return [];
  const pname = data.productName || body.productName || 'à¸ªà¸´à¸™à¸„à¹‰à¸²';
  const changeQty = Number(data.changeQuantity || data.quantity || body.quantity || 0);
  const remainQty = Number(data.remainingQuantity || data.stockQuantity || body.stockQuantity || 0);
  const reason = data.reason || body.reason || 'à¸›à¸£à¸±à¸šà¸ªà¸•à¹‡à¸­à¸à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™';
  const user = data.user || body.user || 'à¸žà¸™à¸±à¸à¸‡à¸²à¸™';
  
  const sign = changeQty > 0 ? `+${changeQty}` : `${changeQty}`;
  const text = `ðŸ“¦ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸à¸²à¸£à¸›à¸£à¸±à¸šà¸ªà¸•à¹‡à¸­à¸ (Stock Adjustment)</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ·ï¸ <b>à¸ªà¸´à¸™à¸„à¹‰à¸²:</b> <b>${escapeHtml(pname)}</b>\nðŸ“Š <b>à¸ˆà¸³à¸™à¸§à¸™à¸—à¸µà¹ˆà¸›à¸£à¸±à¸š:</b> <b>${sign} à¸«à¸™à¹ˆà¸§à¸¢</b> (à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­: ${remainQty})\nðŸ‘¤ <b>à¸œà¸¹à¹‰à¸›à¸£à¸±à¸šà¸›à¸£à¸¸à¸‡:</b> ${escapeHtml(user)}\nðŸ“ <b>à¹€à¸«à¸•à¸¸à¸œà¸¥:</b> ${escapeHtml(reason)}\nðŸ“… <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.8 à¸ªà¸³à¸£à¸­à¸‡à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥ (db_backup)
if (event === 'db_backup' || event === 'backup_success' || event === 'backup_failed') {
  const isSuccess = body.status === 'success' || event === 'backup_success' || data.status === 'SUCCESS';
  const filename = data.filename || body.file || body.filename || 'backup.sql';
  const size = data.size || body.size || '-';
  const icon = isSuccess ? 'ðŸ’¾' : 'ðŸš¨';
  const title = isSuccess ? 'à¸ªà¸³à¸£à¸­à¸‡à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ªà¸³à¹€à¸£à¹‡à¸ˆ' : 'à¸ªà¸³à¸£à¸­à¸‡à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¹‰à¸¡à¹€à¸«à¸¥à¸§!';
  
  const text = `${icon} <b>${title} (Database Backup)</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ“ <b>à¹„à¸Ÿà¸¥à¹Œ:</b> <code>${escapeHtml(filename)}</code>\nðŸ“Š <b>à¸‚à¸™à¸²à¸”:</b> ${escapeHtml(size)}\nðŸ“… <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.9 à¸„à¸´à¸”à¹€à¸‡à¸´à¸™à¸—à¸¸à¸à¸šà¸´à¸¥ (telegram_notify_payment)
if (event === 'sale' || event === 'payment') {
  if (settings['telegram_notify_payment'] === false) return [];
  const oid = data.orderId || body.orderId || '-';
  const total = Number(data.grandTotal || body.grandTotal || 0);
  const method = data.paymentMethod || body.paymentMethod || 'à¹€à¸‡à¸´à¸™à¸ªà¸”';
  const cname = data.customerName || body.customerName || 'à¸¥à¸¹à¸à¸„à¹‰à¸²à¸—à¸±à¹ˆà¸§à¹„à¸›';
  
  const text = `ðŸ’° <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸à¸²à¸£à¸‚à¸²à¸¢ (New Sale)</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ§¾ <b>à¸šà¸´à¸¥:</b> #${oid}\nðŸ’µ <b>à¸¢à¸­à¸”à¸ªà¸¸à¸—à¸˜à¸´:</b> à¸¿${total.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}\nðŸ’³ <b>à¸Šà¸³à¸£à¸°à¹‚à¸”à¸¢:</b> ${escapeHtml(method)}\nðŸ‘¤ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²:</b> ${escapeHtml(cname)}\nðŸ“… <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.10 Fallback
if (rawMessage && typeof rawMessage === 'string') {
  const isGps = body.target === 'gps' || body.bot === 'gps' || event.includes('gps') || event.includes('delivery') || rawMessage.includes('GPS') || rawMessage.includes('à¸ªà¸•à¸²à¸£à¹Œà¸—à¸£à¸–') || rawMessage.includes('à¸”à¸±à¸šà¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡') || rawMessage.includes('à¸£à¸–à¸ªà¹ˆà¸‡');
  return [{
    json: {
      channel: 'telegram',
      text: formatMarkdownToHtml(rawMessage),
      botToken: isGps ? GPS_BOT_TOKEN : NOTIFY_BOT_TOKEN,
      targetChatId: isGps ? GPS_CHAT_ID : NOTIFY_CHAT_ID
    }
  }];
}

return [];
'''

for n in events_wf['nodes']:
    if n.get('name') == 'Process Message and Check Settings' or n.get('type') == 'n8n-nodes-base.code':
        n['name'] = 'à¸›à¸£à¸°à¸¡à¸§à¸¥à¸œà¸¥à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¹à¸¥à¸°à¹€à¸Šà¹‡à¸„à¸ªà¸§à¸´à¸•à¸Šà¹Œ'
        n['parameters']['jsCode'] = events_code

with open('/opt/n8n_data/clean_events.json', 'w', encoding='utf-8') as f:
    json.dump([events_wf], f, ensure_ascii=False, indent=2)

print("âœ… Prepared all 4 clean JSON workflows.")

# ==============================================================================
# 5. IMPORT VIA N8N CLI INTO DOCKER
# ==============================================================================
# Copy clean json files into container and run import
files = ['clean_hourly.json', 'clean_low_stock.json', 'clean_oil.json', 'clean_events.json']
for fn in files:
    subprocess.run(["docker", "cp", f"/opt/n8n_data/{fn}", f"n8n:/tmp/{fn}"], check=True)
    res = subprocess.run(["docker", "exec", "-u", "node", "n8n", "n8n", "import:workflow", f"--input=/tmp/{fn}", "--activeState=fromJson"], capture_output=True, text=True)
    print(f"Import {fn}:", res.stdout.strip() or res.stderr.strip())

# Restart n8n to ensure full reload
subprocess.run(["docker", "restart", "n8n"], check=True)
print("ðŸš€ Successfully re-imported all workflows via CLI and restarted n8n!")

