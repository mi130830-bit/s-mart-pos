import sqlite3
import json
import shutil
import datetime

db_path = '/opt/n8n_data/database.sqlite'
bak_path = f"/opt/n8n_data/database.sqlite.bak_{datetime.datetime.now().strftime('%Y%m%d_%H%M%S')}"
shutil.copy2(db_path, bak_path)
print(f"Created backup: {bak_path}")

conn = sqlite3.connect(db_path)
cur = conn.cursor()

# -------------------------------------------------------------
# 1. Update pos_events_hub_01
# -------------------------------------------------------------
cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_events_hub_01'")
row = cur.fetchone()
if not row:
    print("Error: pos_events_hub_01 not found!")
    exit(1)

nodes = json.loads(row[0])

# Clean JS Code for à¹à¸›à¸¥à¸‡à¸Ÿà¸­à¸£à¹Œà¹à¸¡à¸•à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡
clean_js_code = r'''const item = $input.item.json;
const body = item.body || item;
const event = body.event || 'general';
const rawMessage = body.message || body.text || '';
const data = body.data || {};

const NOTIFY_BOT_TOKEN = '7839145001:AAGYNOWwm1qCZBGpVxXpGza_RhF6pvBtdy8';
const NOTIFY_CHAT_ID = '-5576020223';

const GPS_BOT_TOKEN = '8410912861:AAHbx46faZGY4_P__oz9j7CvS6YTCQP3FWg';
const GPS_CHAT_ID = '-5507041706';

const DEFAULT_LINE_TOKEN = 'AMfjNIIHGqjpGoDnwXvJpOICWRJwekvmHr/TD3eIdGjG5D/ti/de+1H7hG1CYa78JFUdgrHJMZCq0wznkxCosr3B6QUHIvKuPSIO/BFVzs61MewKv8Xxmn1RYFczOKSra6HwFDQ65cCrhIcIcmlPuwdB04t89/1O/w1cDnyilFU=';

// ðŸ›‘ QUIET HOURS GUARD (17:01 - 07:00 à¸™.)
const now = new Date();
const bangkokHour = parseInt(new Intl.DateTimeFormat('en-US', { timeZone: 'Asia/Bangkok', hour: 'numeric', hour12: false }).format(now), 10);
const bangkokMinute = parseInt(new Intl.DateTimeFormat('en-US', { timeZone: 'Asia/Bangkok', minute: 'numeric' }).format(now), 10);
const timeNum = bangkokHour * 100 + bangkokMinute;
const isQuietHours = (timeNum > 1701 || timeNum < 700);

if (isQuietHours) {
  if (event === 'db_backup' || event === 'backup_success' || event === 'low_stock') {
    return [];
  }
}

const results = [];

function escapeHtml(str) {
  if (!str) return '';
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

function formatMarkdownToHtml(text) {
  let formatted = escapeHtml(text)
    .replace(/\*(.*?)\*/g, '<b>$1</b>')
    .replace(/`(.*?)`/g, '<code>$1</code>');
  if (!formatted.includes('n8n Hub')) {
    formatted += '\n\nðŸ¤– <i>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸œà¹ˆà¸²à¸™ n8n Hub (LXC 105)</i>';
  }
  return formatted;
}

// ðŸŸ¢ LINE OA Direct Events
if (event === 'line_push_message') {
  const to = body.to || body.userId || data.to || data.userId;
  const text = body.text || data.text || '';
  if (to && text) {
    results.push({
      json: {
        channel: 'line',
        to: to,
        lineToken: body.lineToken || DEFAULT_LINE_TOKEN,
        messages: [{ type: 'text', text: text }]
      }
    });
  }
} else if (event === 'line_push_image') {
  const to = body.to || body.userId || data.to || data.userId;
  const imageUrl = body.imageUrl || data.imageUrl;
  const previewUrl = body.previewUrl || data.previewUrl || imageUrl;
  if (to && imageUrl) {
    results.push({
      json: {
        channel: 'line',
        to: to,
        lineToken: body.lineToken || DEFAULT_LINE_TOKEN,
        messages: [{
          type: 'image',
          originalContentUrl: imageUrl,
          previewImageUrl: previewUrl
        }]
      }
    });
  }
} else if (event === 'line_push_flex') {
  const to = body.to || body.userId || data.to || data.userId;
  const altText = body.altText || data.altText || 'à¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆ / à¸£à¸²à¸¢à¸à¸²à¸£à¸ˆà¸²à¸à¸£à¹‰à¸²à¸™ S-Mart';
  const contents = body.contents || data.contents;
  if (to && contents) {
    results.push({
      json: {
        channel: 'line',
        to: to,
        lineToken: body.lineToken || DEFAULT_LINE_TOKEN,
        messages: [{
          type: 'flex',
          altText: altText,
          contents: contents
        }]
      }
    });
  }
} else if (event === 'gps_engine' || event === 'gps_status') {
  const vehicle = body.vehicle || data.vehicle || 'à¸£à¸–à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡';
  const status = body.status || data.status || '';
  let text = '';
  if (rawMessage) {
    text = formatMarkdownToHtml(rawMessage);
  } else if (status === 'online' || status === 'started') {
    text = `ðŸŸ¢ <b>${escapeHtml(vehicle)} à¸ªà¸•à¸²à¸£à¹Œà¸—à¸£à¸–à¹à¸¥à¹‰à¸§!</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ“¡ à¸£à¸°à¸šà¸š GPS à¸­à¸­à¸™à¹„à¸¥à¸™à¹Œà¹à¸¥à¸°à¸à¸³à¸¥à¸±à¸‡à¸ªà¹ˆà¸‡à¸ªà¸±à¸à¸à¸²à¸“\nâ° <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', {timeZone: 'Asia/Bangkok'})}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸•à¸´à¸”à¸•à¸²à¸¡à¸à¸­à¸‡à¸£à¸– S-Mart Logistics</i>`;
  } else {
    text = `ðŸ›‘ <b>${escapeHtml(vehicle)} à¸”à¸±à¸šà¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡!</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nâš ï¸ à¸ªà¸±à¸à¸à¸²à¸“ GPS à¸‚à¸²à¸”à¸«à¸²à¸¢ à¸«à¸£à¸·à¸­à¸”à¸±à¸šà¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸¢à¸™à¸•à¹Œà¹€à¸à¸´à¸™ 2 à¸™à¸²à¸—à¸µ\nâ° <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', {timeZone: 'Asia/Bangkok'})}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸•à¸´à¸”à¸•à¸²à¸¡à¸à¸­à¸‡à¸£à¸– S-Mart Logistics</i>`;
  }
  // ðŸšš GPS events go strictly to POS-GPS
  results.push({
    json: {
      channel: 'telegram',
      text,
      botToken: GPS_BOT_TOKEN,
      targetChatId: GPS_CHAT_ID
    }
  });
} else if (event === 'delivery_departure') {
  const oid = body.orderId || data.orderId || '-';
  const vehicle = body.vehicle || data.vehicle || 'à¸£à¸–à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡';
  const cname = body.customerName || data.customerName || '-';
  const phone = body.customerPhone || data.customerPhone || '';
  const addr = body.customerAddress || data.customerAddress || '';
  const driver = body.driver || data.driver || '-';
  const amt = Number(body.price || body.totalAmount || data.price || 0);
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

  const timeStr = new Intl.DateTimeFormat('th-TH', {
    timeZone: 'Asia/Bangkok',
    hour: '2-digit',
    minute: '2-digit',
    day: 'numeric',
    month: 'short'
  }).format(now);

  const text = `ðŸšš <b>à¸›à¸¥à¹ˆà¸­à¸¢à¸£à¸–à¸ˆà¸±à¸”à¸ªà¹ˆà¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²</b> (Out for Delivery)\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸš› <b>à¸£à¸–:</b> <code>${escapeHtml(vehicle)}</code>\nðŸ”– <b>à¸šà¸´à¸¥:</b> #${oid}\nâ° <b>à¹€à¸§à¸¥à¸²:</b> ${timeStr} à¸™.\nðŸ‘¤ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²:</b> <b>${escapeHtml(cname)}</b>${phoneStr}${addrStr}\nðŸ‘· <b>à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸ªà¹ˆà¸‡:</b> ${escapeHtml(driver)}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n${paymentText}${destStr}${track}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸œà¹ˆà¸²à¸™ n8n Hub (LXC 105)</i>`;

  // ðŸšš Delivery Departure: Go EXCLUSIVELY to POS-GPS (NEVER send to POS notfy)
  results.push({
    json: {
      channel: 'telegram',
      text,
      botToken: GPS_BOT_TOKEN,
      targetChatId: GPS_CHAT_ID
    }
  });
} else if (event === 'delivery_arrived') {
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

  const timeStr = new Intl.DateTimeFormat('th-TH', {
    timeZone: 'Asia/Bangkok',
    hour: '2-digit',
    minute: '2-digit'
  }).format(now);

  const text = `ðŸ“ <b>[${escapeHtml(vehicle)}] à¸–à¸¶à¸‡à¸ˆà¸¸à¸”à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡à¹à¸¥à¹‰à¸§!</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ”– <b>à¸šà¸´à¸¥:</b> <b>#${oid}</b>\nâ° <b>à¹€à¸§à¸¥à¸²à¸–à¸¶à¸‡:</b> ${timeStr} à¸™.\nðŸ‘¤ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²:</b> <b>${escapeHtml(cname)}</b>${phoneStr}${addrStr}\nðŸ‘· <b>à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸ªà¹ˆà¸‡:</b> ${escapeHtml(driver)}${paymentText}${locStr}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸•à¸´à¸”à¸•à¸²à¸¡à¸à¸­à¸‡à¸£à¸– S-Mart Logistics</i>`;

  // ðŸšš Delivery Arrived: Go EXCLUSIVELY to POS-GPS
  results.push({
    json: {
      channel: 'telegram',
      text,
      botToken: GPS_BOT_TOKEN,
      targetChatId: GPS_CHAT_ID
    }
  });
} else if (event === 'delivery_completed') {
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

  const timeStr = new Intl.DateTimeFormat('th-TH', {
    timeZone: 'Asia/Bangkok',
    hour: '2-digit',
    minute: '2-digit'
  }).format(now);

  const loc = body.locationUrl ? `\nðŸ“ <b>à¸žà¸´à¸à¸±à¸”à¸›à¸´à¸”à¸‡à¸²à¸™à¸ˆà¸£à¸´à¸‡:</b> <a href="${body.locationUrl}">à¸”à¸¹à¸•à¸³à¹à¸«à¸™à¹ˆà¸‡à¸šà¸™ Maps</a>` : '';
  const noteStr = body.note ? `\nðŸ“ <b>à¸«à¸¡à¸²à¸¢à¹€à¸«à¸•à¸¸:</b> ${escapeHtml(body.note)}` : '';

  const gpsText = `ðŸ <b>à¸£à¸–à¸ªà¹ˆà¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²à¹€à¸ªà¸£à¹‡à¸ˆà¸ªà¸´à¹‰à¸™ & à¸à¸³à¸¥à¸±à¸‡à¸à¸¥à¸±à¸šà¸£à¹‰à¸²à¸™</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ”– <b>à¸šà¸´à¸¥:</b> #${oid}\nðŸš› <b>à¸£à¸–:</b> <code>${escapeHtml(vehicle)}</code>\nðŸ‘¨â€âœˆï¸ <b>à¸„à¸™à¸‚à¸±à¸š:</b> ${escapeHtml(driver)}\nðŸ‘¤ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²:</b> ${escapeHtml(cname)}\nâ° <b>à¹€à¸§à¸¥à¸²à¸›à¸´à¸”à¸‡à¸²à¸™:</b> ${timeStr} à¸™.${paymentText}${noteStr}${loc}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸œà¹ˆà¸²à¸™ n8n Hub (LXC 105)</i>`;

  // ðŸšš Delivery Completed: Go EXCLUSIVELY to POS-GPS (NEVER send duplicate to POS notfy)
  results.push({
    json: {
      channel: 'telegram',
      text: gpsText,
      botToken: GPS_BOT_TOKEN,
      targetChatId: GPS_CHAT_ID
    }
  });
} else if (event === 'db_backup' || event === 'backup_success' || event === 'backup_failed') {
  const isSuccess = body.status === 'success' || event === 'backup_success';
  const dbName = body.database || data.database || 'sorborikan';
  const fileName = body.file || data.file || '-';
  const fileSize = body.size || data.size || '-';
  const duration = body.duration || data.duration || '';
  const errorMsg = body.error || data.error || '';
  let text = '';
  if (isSuccess) {
    text = `ðŸ’¾ <b>à¸ªà¸³à¸£à¸­à¸‡à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ªà¸³à¹€à¸£à¹‡à¸ˆ</b> (Database Backup)\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ—„ï¸ <b>à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥:</b> ${escapeHtml(dbName)}\nðŸ“¦ <b>à¹„à¸Ÿà¸¥à¹Œ:</b> <code>${escapeHtml(fileName)}</code>\nðŸ“Š <b>à¸‚à¸™à¸²à¸”:</b> ${escapeHtml(fileSize)}${duration ? `\nâ±ï¸ <b>à¹€à¸§à¸¥à¸²à¸—à¸µà¹ˆà¹ƒà¸Šà¹‰:</b> ${escapeHtml(duration)}` : ''}\nâ° <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', {timeZone: 'Asia/Bangkok'})}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  } else {
    text = `ðŸš¨ <b>à¸ªà¸³à¸£à¸­à¸‡à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¹‰à¸¡à¹€à¸«à¸¥à¸§!</b> (Backup Failed)\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ—„ï¸ <b>à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥:</b> ${escapeHtml(dbName)}\nâŒ <b>à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”:</b> ${escapeHtml(errorMsg || 'à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”à¹ƒà¸™à¸à¸²à¸£ dump')}\nâ° <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', {timeZone: 'Asia/Bangkok'})}\nâš ï¸ à¹‚à¸›à¸£à¸”à¹€à¸‚à¹‰à¸²à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¹€à¸‹à¸´à¸£à¹Œà¸Ÿà¹€à¸§à¸­à¸£à¹Œà¸”à¹ˆà¸§à¸™!\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  }
  results.push({
    json: {
      channel: 'telegram',
      text,
      botToken: NOTIFY_BOT_TOKEN,
      targetChatId: NOTIFY_CHAT_ID
    }
  });
} else if (rawMessage && typeof rawMessage === 'string') {
  const isGps = body.target === 'gps' || body.bot === 'gps';
  results.push({
    json: {
      channel: 'telegram',
      text: formatMarkdownToHtml(rawMessage),
      botToken: isGps ? GPS_BOT_TOKEN : NOTIFY_BOT_TOKEN,
      targetChatId: isGps ? GPS_CHAT_ID : NOTIFY_CHAT_ID
    }
  });
} else {
  const text = `ðŸ”” <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸ˆà¸²à¸à¸£à¸°à¸šà¸š POS (${escapeHtml(event)})</b>\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n${escapeHtml(JSON.stringify(data || body, null, 2))}\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\nðŸ¤– <i>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸œà¹ˆà¸²à¸™ n8n Hub (LXC 105)</i>`;
  results.push({
    json: {
      channel: 'telegram',
      text,
      botToken: NOTIFY_BOT_TOKEN,
      targetChatId: NOTIFY_CHAT_ID
    }
  });
}

return results;''';

# Update node in nodes list
for n in nodes:
    if n.get('name') == 'à¹à¸›à¸¥à¸‡à¸Ÿà¸­à¸£à¹Œà¹à¸¡à¸•à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡':
        n['parameters']['jsCode'] = clean_js_code
        print("Updated code in 'à¹à¸›à¸¥à¸‡à¸Ÿà¸­à¸£à¹Œà¹à¸¡à¸•à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡' node")

cur.execute("UPDATE workflow_entity SET nodes=?, updatedAt=CURRENT_TIMESTAMP WHERE id='pos_events_hub_01'", (json.dumps(nodes),))
print("Updated pos_events_hub_01 in database.sqlite")

# -------------------------------------------------------------
# 2. Update pos_oil_price_alert_01 (19:05 Bangkok time)
# -------------------------------------------------------------
cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_oil_price_alert_01'")
row = cur.fetchone()
if row:
    oil_nodes = json.loads(row[0])
    for n in oil_nodes:
        if n.get('type') == 'n8n-nodes-base.scheduleTrigger':
            # Set to 19:05 (5 19 * * *)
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
            n['name'] = "à¸•à¸£à¸§à¸ˆà¹€à¸Šà¹‡à¸„à¹€à¸§à¸¥à¸² 19:05 à¸™. à¸—à¸¸à¸à¸§à¸±à¸™"
            print("Updated schedule for pos_oil_price_alert_01 to 19:05 (5 19 * * *)")
    cur.execute("UPDATE workflow_entity SET nodes=?, updatedAt=CURRENT_TIMESTAMP WHERE id='pos_oil_price_alert_01'", (json.dumps(oil_nodes),))
    print("Updated pos_oil_price_alert_01 in database.sqlite")

conn.commit()
conn.close()
print("All workflow updates committed successfully!")

