import sqlite3
import json
import shutil
import datetime

db_path = '/opt/n8n_data/database.sqlite'
bak_path = f"/opt/n8n_data/database.sqlite.bak_fix_encoding_{datetime.datetime.now().strftime('%Y%m%d_%H%M%S')}"
shutil.copy2(db_path, bak_path)
print(f"âœ… Created backup: {bak_path}")

conn = sqlite3.connect(db_path)
cur = conn.cursor()

# ==============================================================================
# 1. FIX pos_hourly_sales_01 (à¸à¸¹à¹‰à¸„à¸·à¸™à¸ à¸²à¸©à¸²à¹„à¸—à¸¢à¸ªà¸¡à¸šà¸¹à¸£à¸“à¹Œ + à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸š isEnabled à¸ˆà¸²à¸ MySQL)
# ==============================================================================
hourly_js_code = r'''const data = $input.first().json;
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

return [{ json: { text } }];''';

cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_hourly_sales_01'")
row = cur.fetchone()
if row:
    nodes = json.loads(row[0])
    for n in nodes:
        ntype = n.get('type')
        if ntype == 'n8n-nodes-base.manualTrigger':
            n['name'] = 'à¸à¸”à¸—à¸”à¸ªà¸­à¸šà¸”à¹‰à¸§à¸¢à¸¡à¸·à¸­ (Manual)'
        elif ntype == 'n8n-nodes-base.scheduleTrigger':
            n['name'] = 'à¸•à¸±à¹‰à¸‡à¹€à¸§à¸¥à¸²à¸•à¸²à¸¡à¹€à¸›à¸´à¸”à¸£à¹‰à¸²à¸™ (08-17 à¸™. à¸ˆà¸±à¸™à¸—à¸£à¹Œ-à¹€à¸ªà¸²à¸£à¹Œ)'
            n['parameters'] = {
                "rule": {
                    "interval": [
                        {
                            "field": "cronExpression",
                            "expression": "0 8-17 * * 1-6"
                        }
                    ]
                }
            }
        elif ntype == 'n8n-nodes-base.webhook':
            n['name'] = 'à¹€à¸£à¸µà¸¢à¸à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸”à¹ˆà¸§à¸™ (Webhook)'
        elif ntype == 'n8n-nodes-base.mySql':
            n['name'] = 'à¸”à¸¶à¸‡à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸ˆà¸²à¸ MySQL'
            n['parameters']['query'] = "SELECT (SELECT setting_value FROM system_settings WHERE setting_key = 'telegram_notify_hourly_sales' LIMIT 1) as isEnabled, COUNT(*) as totalBills, COALESCE(SUM(grandTotal), 0) as totalSales, SUM(CASE WHEN createdAt >= NOW() - INTERVAL 1 HOUR THEN 1 ELSE 0 END) as hourlyBills, COALESCE(SUM(CASE WHEN createdAt >= NOW() - INTERVAL 1 HOUR THEN grandTotal ELSE 0 END), 0) as hourlySales FROM `order` WHERE status = 'COMPLETED' AND createdAt >= CURDATE();"
        elif ntype == 'n8n-nodes-base.code':
            n['name'] = 'à¸ˆà¸±à¸”à¸Ÿà¸­à¸£à¹Œà¹à¸¡à¸•à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¸ªà¸£à¸¸à¸›'
            n['parameters']['jsCode'] = hourly_js_code
        elif ntype == 'n8n-nodes-base.httpRequest' or ntype == 'n8n-nodes-base.telegram':
            n['name'] = 'à¸ªà¹ˆà¸‡à¹€à¸‚à¹‰à¸² Telegram POS notify'
    
    wf_name = 'â° à¸£à¸²à¸¢à¸‡à¸²à¸™à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸£à¸²à¸¢à¸Šà¸±à¹ˆà¸§à¹‚à¸¡à¸‡ (Hourly Sales)'
    cur.execute("UPDATE workflow_entity SET name=?, nodes=?, updatedAt=CURRENT_TIMESTAMP WHERE id='pos_hourly_sales_01'",
                (wf_name, json.dumps(nodes, ensure_ascii=False)))
    print("âœ… Successfully restored pos_hourly_sales_01 Thai text and names!")

# ==============================================================================
# 2. FIX pos_low_stock_01 (à¸à¸¹à¹‰à¸„à¸·à¸™à¸ à¸²à¸©à¸²à¹„à¸—à¸¢à¸ªà¸¡à¸šà¸¹à¸£à¸“à¹Œ)
# ==============================================================================
low_stock_js_code = r'''const now = new Date();
const bangkokHour = parseInt(new Intl.DateTimeFormat('en-US', { timeZone: 'Asia/Bangkok', hour: 'numeric', hour12: false }).format(now), 10);
const bangkokMinute = parseInt(new Intl.DateTimeFormat('en-US', { timeZone: 'Asia/Bangkok', minute: 'numeric' }).format(now), 10);
const timeNum = bangkokHour * 100 + bangkokMinute;

// ðŸ›‘ Quiet Hours: à¸‡à¸”à¸ªà¹ˆà¸‡à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¹€à¸”à¹‡à¸”à¸‚à¸²à¸”à¸«à¸¥à¸±à¸‡ 17:01 à¸™. à¸–à¸¶à¸‡ 07:00 à¸™.
if (timeNum > 1701 || timeNum < 700) {
  return []; // à¸•à¸±à¸”à¸ˆà¸šà¹€à¸‡à¸µà¸¢à¸šà¸ªà¸™à¸´à¸— à¹„à¸¡à¹ˆà¸ªà¹ˆà¸‡à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¹€à¸‚à¹‰à¸² Telegram
}

const items = $input.all().map(i => i.json);
if (!items || items.length === 0) {
  return [{ json: { text: 'âœ… <b>à¸£à¸²à¸¢à¸‡à¸²à¸™à¸ªà¸•à¹‡à¸­à¸à¸ªà¸´à¸™à¸„à¹‰à¸²:</b> à¹„à¸¡à¹ˆà¸¡à¸µà¸ªà¸´à¸™à¸„à¹‰à¸²à¸‚à¸²à¸¢à¸”à¸µà¸—à¸µà¹ˆà¸ªà¸•à¹‡à¸­à¸à¸•à¹ˆà¸³à¸à¸§à¹ˆà¸²à¸ˆà¸¸à¸”à¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¹ƒà¸™à¸‚à¸“à¸°à¸™à¸µà¹‰\n\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>' } }];
}

let lines = [];
for (const item of items) {
  const qty = Number(item.stockQuantity).toFixed(0);
  const min = Number(item.reorderPoint).toFixed(0);
  const sold = Number(item.soldQtyIn30Days || 0).toFixed(0);
  const unit = item.unitName ? ` ${item.unitName}` : '';
  lines.push(`â€¢ <b>${item.name}</b>\n  â”” à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­: <code>${qty}</code>${unit} (à¸ªà¸±à¹ˆà¸‡à¹€à¸žà¸´à¹ˆà¸¡à¹€à¸¡à¸·à¹ˆà¸­: ${min}) | ðŸ”¥ <i>à¸‚à¸²à¸¢ 30 à¸§à¸±à¸™: ${sold}${unit}</i>`);
}

const text = `âš ï¸ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸ªà¸´à¸™à¸„à¹‰à¸²à¸‚à¸²à¸¢à¸”à¸µà¸ªà¸•à¹‡à¸­à¸à¸•à¹ˆà¸³ / à¸–à¸¶à¸‡à¸ˆà¸¸à¸”à¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­ (Active Low Stock)</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nà¸„à¸±à¸”à¹€à¸‰à¸žà¸²à¸°à¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸µà¹ˆà¸¡à¸µà¸à¸²à¸£à¸‚à¸²à¸¢à¹ƒà¸™à¸£à¸­à¸š 30 à¸§à¸±à¸™à¸—à¸µà¹ˆà¸ªà¸•à¹‡à¸­à¸à¹ƒà¸à¸¥à¹‰à¸«à¸¡à¸” (Top ${items.length}):\n\n${lines.join('\n')}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ’¡ <i>à¸„à¸³à¹à¸™à¸°à¸™à¸³: à¸žà¸´à¸ˆà¸²à¸£à¸“à¸²à¹€à¸›à¸´à¸”à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­ (PO) à¹€à¸•à¸´à¸¡à¸ªà¸•à¹‡à¸­à¸à¸ªà¸´à¸™à¸„à¹‰à¸²à¸‚à¸²à¸¢à¸”à¸µ</i>\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;

return [{ json: { text } }];''';

cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_low_stock_01'")
row = cur.fetchone()
if row:
    nodes = json.loads(row[0])
    for n in nodes:
        ntype = n.get('type')
        if ntype == 'n8n-nodes-base.manualTrigger':
            n['name'] = 'à¸à¸”à¸—à¸”à¸ªà¸­à¸šà¸”à¹‰à¸§à¸¢à¸¡à¸·à¸­ (Manual)'
        elif ntype == 'n8n-nodes-base.scheduleTrigger':
            n['name'] = 'à¸•à¸±à¹‰à¸‡à¹€à¸§à¸¥à¸²à¸•à¸£à¸§à¸ˆà¹€à¸Šà¹‡à¸„ (9:00 à¹à¸¥à¸° 15:00 à¸™.)'
        elif ntype == 'n8n-nodes-base.webhook':
            n['name'] = 'à¹€à¸£à¸µà¸¢à¸à¸•à¸£à¸§à¸ˆà¸ªà¸•à¹‡à¸­à¸à¸”à¹ˆà¸§à¸™ (Webhook)'
        elif ntype == 'n8n-nodes-base.mySql':
            if 'Check' in n.get('name', ''):
                n['name'] = 'à¸•à¸£à¸§à¸ˆà¸ªà¸§à¸´à¸•à¸Šà¹Œà¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸ªà¸•à¹‡à¸­à¸'
            else:
                n['name'] = 'à¸„à¹‰à¸™à¸«à¸²à¸ªà¸´à¸™à¸„à¹‰à¸²à¹ƒà¸à¸¥à¹‰à¸«à¸¡à¸”à¸ªà¸•à¹‡à¸­à¸'
        elif ntype == 'n8n-nodes-base.code':
            if 'Verify' in n.get('name', ''):
                n['name'] = 'à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹€à¸‡à¸·à¹ˆà¸­à¸™à¹„à¸‚à¸ªà¸§à¸´à¸•à¸Šà¹Œ'
            else:
                n['name'] = 'à¸ˆà¸±à¸”à¸Ÿà¸­à¸£à¹Œà¹à¸¡à¸•à¸£à¸²à¸¢à¸à¸²à¸£à¸‚à¸­à¸‡à¸«à¸¡à¸”'
                n['parameters']['jsCode'] = low_stock_js_code
        elif ntype == 'n8n-nodes-base.httpRequest' or ntype == 'n8n-nodes-base.telegram':
            n['name'] = 'à¸ªà¹ˆà¸‡à¹€à¸‚à¹‰à¸² Telegram POS notify'
            
    wf_name = 'ðŸ“¦ à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸ªà¸´à¸™à¸„à¹‰à¸²à¸ªà¸•à¹‡à¸­à¸à¸•à¹ˆà¸³ (Low Stock Alert)'
    cur.execute("UPDATE workflow_entity SET name=?, nodes=?, updatedAt=CURRENT_TIMESTAMP WHERE id='pos_low_stock_01'",
                (wf_name, json.dumps(nodes, ensure_ascii=False)))
    print("âœ… Successfully restored pos_low_stock_01 Thai text and names!")

# ==============================================================================
# 3. FIX pos_events_hub_01 (à¸”à¸±à¸ GPS à¸—à¸¸à¸à¹€à¸„à¸ªà¹€à¸‚à¹‰à¸²à¸«à¹‰à¸­à¸‡ POS-GPS à¹€à¸ªà¸¡à¸­ 100%)
# ==============================================================================
cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_events_hub_01'")
row = cur.fetchone()
if row:
    nodes = json.loads(row[0])
    for n in nodes:
        if n.get('name') == 'Process Message and Check Settings' or n.get('type') == 'n8n-nodes-base.code':
            code = n['parameters']['jsCode']
            
            # Check if gps_engine is already properly handled
            # We want to add/ensure explicit handlers for gps_engine and gps_status
            gps_handler = r'''
// 3.0 à¸ªà¸±à¸à¸à¸²à¸“ GPS / à¸ªà¸•à¸²à¸£à¹Œà¸—à¸£à¸– / à¸”à¸±à¸šà¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸¢à¸™à¸•à¹Œ (à¹€à¸‚à¹‰à¸²à¸«à¹‰à¸­à¸‡ PosGPS à¹€à¸—à¹ˆà¸²à¸™à¸±à¹‰à¸™)
if (event === 'gps_engine' || event === 'gps_status' || event.startsWith('gps_')) {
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
  
  return [{
    json: {
      channel: 'telegram',
      text,
      botToken: GPS_BOT_TOKEN,
      targetChatId: GPS_CHAT_ID
    }
  }];
}
'''
            # If gps_engine not handled before 3.1
            if 'event === \'gps_engine\'' not in code:
                insert_pos = code.find('// 3.1')
                if insert_pos != -1:
                    code = code[:insert_pos] + gps_handler + '\n' + code[insert_pos:]
                else:
                    insert_pos = code.find('// 3.')
                    code = code[:insert_pos] + gps_handler + '\n' + code[insert_pos:]

            # Also update fallback 3.13 to safely route ANY GPS message to GPS_BOT_TOKEN
            code = code.replace(
                "const isGps = body.target === 'gps' || body.bot === 'gps';",
                "const isGps = body.target === 'gps' || body.bot === 'gps' || event.includes('gps') || event.includes('delivery') || (typeof rawMessage === 'string' && (rawMessage.includes('GPS') || rawMessage.includes('à¸ªà¸•à¸²à¸£à¹Œà¸—à¸£à¸–') || rawMessage.includes('à¸”à¸±à¸šà¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡')));"
            )

            n['parameters']['jsCode'] = code
            print("âœ… Successfully updated pos_events_hub_01 with strict GPS routing!")

    wf_name = 'ðŸ”” à¸¨à¸¹à¸™à¸¢à¹Œà¸à¸¥à¸²à¸‡à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™ POS Desktop (POS Events Hub)'
    cur.execute("UPDATE workflow_entity SET name=?, nodes=?, updatedAt=CURRENT_TIMESTAMP WHERE id='pos_events_hub_01'",
                (wf_name, json.dumps(nodes, ensure_ascii=False)))

# ==============================================================================
# 4. FIX pos_oil_price_alert_01 (à¸›à¸£à¸±à¸šà¹€à¸§à¸¥à¸²à¹€à¸›à¹‡à¸™ 19:05 à¸™.)
# ==============================================================================
cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_oil_price_alert_01'")
row = cur.fetchone()
if row:
    nodes = json.loads(row[0])
    for n in nodes:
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
            print("âœ… Successfully updated pos_oil_price_alert_01 schedule to 19:05!")
    cur.execute("UPDATE workflow_entity SET nodes=?, updatedAt=CURRENT_TIMESTAMP WHERE id='pos_oil_price_alert_01'",
                (json.dumps(nodes, ensure_ascii=False),))

conn.commit()
conn.close()
print("ðŸŽ‰ All fixes committed to database.sqlite successfully!")

