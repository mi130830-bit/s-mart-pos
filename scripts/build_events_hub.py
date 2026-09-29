import json

js_code = """
// 1. ดึงข้อมูลจาก Webhook Payload
const webhookData = $('Webhook Trigger').first()?.json || {};
const body = webhookData.body || webhookData;
const event = String(body.event || '').toLowerCase();
const rawMessage = body.message || '';
const data = body.data || {};
const source = body.source || 'POS_DESKTOP';

// 2. ดึงการตั้งค่าจาก MySQL (system_settings)
const settingRows = $input.all().map(item => item.json);
const settings = {};
for (const row of settingRows) {
  if (row.setting_key) {
    settings[row.setting_key] = String(row.setting_value).toLowerCase() === 'true' || row.setting_value === '1' || row.setting_value === 1;
  }
}

// กำหนด Bot Token และ Chat ID กลาง
const NOTIFY_BOT_TOKEN = '7839145001:AAGYNOWwm1qCZBGpVxXpGza_RhF6pvBtdy8';
const NOTIFY_CHAT_ID = '-5576020223';
const GPS_BOT_TOKEN = '8410912861:AAF70xuj0NglZcXo55E3tuLIJBRSdj0Uu-8';
const GPS_CHAT_ID = '-5507041706';

function escapeHtml(text) {
  if (!text) return '';
  return String(text)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

function formatMarkdownToHtml(md) {
  if (!md) return '';
  let str = String(md);
  str = str.replace(/\\*(.*?)\\*/g, '<b>$1</b>');
  str = str.replace(/_(.*?)_/g, '<i>$1</i>');
  str = str.replace(/`(.*?)`/g, '<code>$1</code>');
  return str;
}

// 3. ตรวจสอบสวิตช์ On/Off ตาม Event

// 3.1 ทดสอบการเชื่อมต่อ (Always allow)
if (event === 'test_connection') {
  return [{
    json: {
      channel: 'telegram',
      text: `🤖 <b>ทดสอบเชื่อมต่อจาก POS Desktop สำเร็จ!</b>\\n━━━━━━━━━━━━━━━━━━\\n✅ ระบบ POS เชื่อมต่อกับ n8n Hub (LXC 105) สมบูรณ์ 100%\\n📅 เวลา: ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\n🤖 <i>ระบบอัตโนมัติ n8n บน Proxmox LXC 105</i>`,
      botToken: NOTIFY_BOT_TOKEN,
      targetChatId: NOTIFY_CHAT_ID
    }
  }];
}

// 3.2 ลบบิล / ยกเลิกบิล (telegram_notify_delete_bill)
if (event === 'delete_bill' || event === 'void_bill' || event === 'void_order') {
  if (!settings['telegram_notify_delete_bill']) return [];
  const billId = data.orderId || data.billId || body.orderId || '-';
  const reason = data.reason || body.reason || 'ไม่ระบุสาเหตุ';
  const cashier = data.cashier || body.cashier || data.userName || 'พนักงานหน้าร้าน';
  const amount = Number(data.totalAmount || data.grandTotal || body.totalAmount || 0);
  const amtStr = amount > 0 ? `\\n💰 <b>มูลค่าบิล:</b> ฿${amount.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}` : '';
  
  const text = `🚫 <b>แจ้งเตือนการยกเลิกบิล (Void Bill)</b>\\n━━━━━━━━━━━━━━━━━━\\n🧾 <b>บิล:</b> #${billId}${amtStr}\\n👤 <b>ผู้ยกเลิก:</b> ${escapeHtml(cashier)}\\n📝 <b>เหตุผล:</b> ${escapeHtml(reason)}\\n📅 <b>เวลา:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\n━━━━━━━━━━━━━━━━━━\\n🤖 <i>ระบบอัตโนมัติ n8n บน Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.3 แก้ไขบิล (telegram_notify_delete_bill)
if (event === 'edit_bill' || event === 'update_bill') {
  if (!settings['telegram_notify_delete_bill']) return [];
  const billId = data.orderId || data.billId || body.orderId || '-';
  const cashier = data.cashier || body.cashier || 'พนักงานหน้าร้าน';
  const oldAmt = Number(data.oldAmount || 0);
  const newAmt = Number(data.newAmount || 0);
  const reason = data.reason || 'แก้ไขรายการสินค้า';
  
  const text = `🔄 <b>แจ้งเตือนแก้ไขบิล</b>\\n━━━━━━━━━━━━━━━━━━\\n🧾 <b>บิล:</b> #${billId}\\n💰 <b>ยอดเดิม:</b> ฿${oldAmt.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}\\n💵 <b>ยอดใหม่:</b> ฿${newAmt.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}\\n👤 <b>ผู้แก้ไข:</b> ${escapeHtml(cashier)}\\n📝 <b>เหตุผล:</b> ${escapeHtml(reason)}\\n━━━━━━━━━━━━━━━━━━\\n🤖 <i>ระบบอัตโนมัติ n8n บน Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.4 ลูกหนี้ / ชำระหนี้ / ลงบัญชี (telegram_notify_debt)
if (event === 'debt' || event === 'debt_payment' || event === 'credit_sale') {
  if (!settings['telegram_notify_debt']) return [];
  const isPay = event === 'debt_payment' || data.type === 'PAYMENT';
  const cname = data.customerName || body.customerName || 'ลูกค้า';
  const amt = Number(data.amount || data.paidAmount || data.grandTotal || body.amount || 0);
  const remain = data.remainingDebt != null ? Number(data.remainingDebt) : null;
  const cashier = data.cashier || body.cashier || 'พนักงานหน้าร้าน';
  
  let title = isPay ? '💵 <b>แจ้งเตือนการชำระหนี้ (Debt Payment)</b>' : '📝 <b>แจ้งเตือนลูกค้าลงบัญชี (Credit Sale)</b>';
  let remainStr = remain != null ? `\\n💳 <b>หนี้คงเหลือ:</b> ฿${remain.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}` : '';
  
  const text = `${title}\\n━━━━━━━━━━━━━━━━━━\\n👤 <b>ลูกค้า:</b> ${escapeHtml(cname)}\\n💰 <b>ยอดเงิน:</b> ฿${amt.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}${remainStr}\\n👷 <b>ผู้ทำรายการ:</b> ${escapeHtml(cashier)}\\n📅 <b>เวลา:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\n━━━━━━━━━━━━━━━━━━\\n🤖 <i>ระบบอัตโนมัติ n8n บน Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.5 ปิดกะลิ้นชัก (telegram_notify_shift_close)
if (event === 'shift_close') {
  if (!settings['telegram_notify_shift_close']) return [];
  const shiftId = data.shiftId || body.shiftId || '-';
  const cashier = data.cashier || body.cashier || 'พนักงานหน้าร้าน';
  const totalSales = Number(data.totalSales || body.totalSales || 0);
  const expectedCash = Number(data.expectedCash || body.expectedCash || 0);
  const actualCash = Number(data.actualCash || body.actualCash || 0);
  const diff = actualCash - expectedCash;
  const diffStr = diff === 0 ? '🟢 ตรงเป๊ะ' : (diff > 0 ? `🔺 เกิน ฿${diff.toFixed(2)}` : `🔻 ขาด ฿${Math.abs(diff).toFixed(2)}`);
  
  const text = `🔒 <b>แจ้งเตือนปิดกะลิ้นชัก (Shift Closed)</b>\\n━━━━━━━━━━━━━━━━━━\\n🏷️ <b>กะที่:</b> #${shiftId}\\n👤 <b>ผู้ปิดกะ:</b> ${escapeHtml(cashier)}\\n💰 <b>ยอดขายรวม:</b> ฿${totalSales.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}\\n💵 <b>เงินสดในลิ้นชัก:</b> ฿${actualCash.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}\\n📊 <b>ผลต่าง:</b> ${diffStr}\\n📅 <b>เวลา:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\n━━━━━━━━━━━━━━━━━━\\n🤖 <i>ระบบอัตโนมัติ n8n บน Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.6 ปรับสต็อกสินค้า (telegram_notify_stock_adjust)
if (event === 'stock_adjust') {
  if (!settings['telegram_notify_stock_adjust']) return [];
  const pname = data.productName || body.productName || 'สินค้า';
  const changeQty = Number(data.changeQuantity || data.quantity || body.quantity || 0);
  const remainQty = Number(data.remainingQuantity || data.stockQuantity || body.stockQuantity || 0);
  const reason = data.reason || body.reason || 'ปรับสต็อกหน้าร้าน';
  const user = data.user || body.user || 'พนักงาน';
  const changePrefix = changeQty >= 0 ? `+${changeQty}` : `${changeQty}`;
  
  const text = `⚖️ <b>แจ้งเตือนปรับสต็อกสินค้า (Stock Adjust)</b>\\n━━━━━━━━━━━━━━━━━━\\n📦 <b>สินค้า:</b> ${escapeHtml(pname)}\\n🔄 <b>ปรับเปลี่ยน:</b> <code>${changePrefix}</code> ชิ้น\\n📊 <b>คงเหลือใหม่:</b> <code>${remainQty}</code> ชิ้น\\n📝 <b>เหตุผล:</b> ${escapeHtml(reason)}\\n👤 <b>ผู้ปรับ:</b> ${escapeHtml(user)}\\n━━━━━━━━━━━━━━━━━━\\n🤖 <i>ระบบอัตโนมัติ n8n บน Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.7 ลบสินค้า (telegram_notify_delete_product)
if (event === 'delete_product') {
  if (!settings['telegram_notify_delete_product']) return [];
  const pname = data.productName || body.productName || 'สินค้า';
  const barcode = data.barcode || body.barcode || '-';
  const user = data.user || body.user || 'ผู้ดูแลระบบ';
  
  const text = `🗑️ <b>แจ้งเตือนลบสินค้า (Delete Product)</b>\\n━━━━━━━━━━━━━━━━━━\\n📦 <b>สินค้า:</b> ${escapeHtml(pname)}\\n🏷️ <b>บาร์โค้ด:</b> <code>${escapeHtml(barcode)}</code>\\n👤 <b>ผู้ลบ:</b> ${escapeHtml(user)}\\n📅 <b>เวลา:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\n━━━━━━━━━━━━━━━━━━\\n🤖 <i>ระบบอัตโนมัติ n8n บน Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.8 สำรองฐานข้อมูล (telegram_notify_backup)
if (event === 'backup') {
  if (!settings['telegram_notify_backup']) return [];
  const status = data.status || body.status || 'SUCCESS';
  const filename = data.filename || body.filename || 'backup.sql';
  const size = data.size || body.size || '-';
  const icon = status === 'SUCCESS' ? '💾' : '⚠️';
  const title = status === 'SUCCESS' ? 'สำรองฐานข้อมูลสำเร็จ' : 'สำรองฐานข้อมูลล้มเหลว';
  
  const text = `${icon} <b>${title} (Database Backup)</b>\\n━━━━━━━━━━━━━━━━━━\\n📁 <b>ไฟล์:</b> <code>${escapeHtml(filename)}</code>\\n📊 <b>ขนาด:</b> ${escapeHtml(size)}\\n📅 <b>เวลา:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\n━━━━━━━━━━━━━━━━━━\\n🤖 <i>ระบบอัตโนมัติ n8n บน Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.9 เปิดแอปพลิเคชัน (telegram_notify_app_open)
if (event === 'app_open') {
  if (!settings['telegram_notify_app_open']) return [];
  const machine = data.machine || body.machine || 'เครื่องแคชเชียร์';
  const version = data.version || body.version || '';
  
  const text = `📱 <b>เปิดแอปพลิเคชัน POS (App Open)</b>\\n━━━━━━━━━━━━━━━━━━\\n🖥️ <b>เครื่อง:</b> ${escapeHtml(machine)} ${version ? `(v${version})` : ''}\\n📅 <b>เวลา:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\n━━━━━━━━━━━━━━━━━━\\n🤖 <i>ระบบอัตโนมัติ n8n บน Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.10 คิดเงินทุกบิล (telegram_notify_payment)
if (event === 'sale' || event === 'payment') {
  if (!settings['telegram_notify_payment']) return [];
  const oid = data.orderId || body.orderId || '-';
  const total = Number(data.grandTotal || body.grandTotal || 0);
  const method = data.paymentMethod || body.paymentMethod || 'เงินสด';
  const cname = data.customerName || body.customerName || 'ลูกค้าทั่วไป';
  
  const text = `💰 <b>แจ้งเตือนการขาย (New Sale)</b>\\n━━━━━━━━━━━━━━━━━━\\n🧾 <b>บิล:</b> #${oid}\\n💵 <b>ยอดสุทธิ:</b> ฿${total.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}\\n💳 <b>ชำระโดย:</b> ${escapeHtml(method)}\\n👤 <b>ลูกค้า:</b> ${escapeHtml(cname)}\\n📅 <b>เวลา:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\n━━━━━━━━━━━━━━━━━━\\n🤖 <i>ระบบอัตโนมัติ n8n บน Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.11 งานจัดส่งสินค้า: ปล่อยรถ (telegram_notify_delivery)
if (event === 'delivery_departure') {
  if (!settings['telegram_notify_delivery']) return [];
  const oid = body.orderId || data.orderId || '-';
  const cname = body.customerName || data.customerName || '-';
  const driver = body.driver || data.driver || '-';
  const vehicle = body.vehicle || data.vehicle || '-';
  const phone = body.customerPhone || data.customerPhone;
  const addr = body.address || data.address;
  const amt = Number(body.totalAmount || data.totalAmount || 0);
  const collectedCod = body.collectedCod != null ? Number(body.collectedCod) : null;
  const isCodCollected = collectedCod !== null && collectedCod > 0;
  
  let paymentText = '';
  if (isCodCollected) {
    paymentText = `\\n💰 <b>การชำระเงิน:</b> 💵 <b>เก็บเงินปลายทาง COD ฿${collectedCod.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})}</b>`;
  } else if (amt > 0) {
    paymentText = `\\n💰 <b>การชำระเงิน:</b> 📝 <b>ลูกค้าลงบัญชี (ยอดหนี้ ฿${amt.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})})</b>`;
  }

  const phoneStr = phone ? `\\n📞 <b>เบอร์โทร:</b> ${escapeHtml(phone)}` : '';
  const addrStr = addr ? `\\n🏠 <b>ไปส่งที่:</b> ${escapeHtml(addr)}` : '';
  const destStr = body.destinationUrl ? `\\n📍 <b>พิกัดปลายทาง:</b> ${body.destinationUrl}` : '';
  const track = body.trackingUrl ? `\\n🗺️ <b>ลิงก์ติดตามรถสด:</b> ${body.trackingUrl}` : '';

  const text = `🚚 <b>ปล่อยรถจัดส่งสินค้า</b> (Out for Delivery)\\n━━━━━━━━━━━━━━━━━━\\n🚛 <b>รถ:</b> ${escapeHtml(vehicle)}\\n🔖 <b>บิล:</b> #${oid}\\n👤 <b>ลูกค้า:</b> ${escapeHtml(cname)}${phoneStr}${addrStr}\\n👷 <b>พนักงานส่ง:</b> ${escapeHtml(driver)}${paymentText}${destStr}${track}\\n━━━━━━━━━━━━━━━━━━\\n🤖 <i>แจ้งเตือนผ่าน n8n Hub (LXC 105)</i>`;

  return [
    { json: { channel: 'telegram', text, botToken: GPS_BOT_TOKEN, targetChatId: GPS_CHAT_ID } },
    { json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }
  ];
}

// 3.12 งานจัดส่งสินค้า: ส่งสำเร็จ (telegram_notify_delivery)
if (event === 'delivery_completed') {
  if (!settings['telegram_notify_delivery']) return [];
  const oid = body.orderId || data.orderId || '-';
  const cname = body.customerName || data.customerName || '-';
  const driver = body.driver || data.driver || '-';
  const vehicle = body.vehicle || data.vehicle || '-';
  const amt = Number(body.totalAmount || data.totalAmount || 0);
  const collectedCod = body.collectedCod != null ? Number(body.collectedCod) : null;
  const isCodCollected = collectedCod !== null && collectedCod > 0;
  
  let paymentText = '';
  if (isCodCollected) {
    paymentText = `\\n💰 <b>การชำระเงิน:</b> 💵 <b>เก็บเงิน COD สำเร็จ ฿${collectedCod.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})}</b> (เงินอยู่ที่ ${escapeHtml(driver)})`;
  } else if (amt > 0) {
    paymentText = `\\n💰 <b>การชำระเงิน:</b> 📝 <b>ลูกค้าลงบัญชี (ยอดหนี้ ฿${amt.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})})</b>`;
  } else {
    paymentText = `\\n💰 <b>การชำระเงิน:</b> 🟢 <b>ชำระเงินแล้ว</b>`;
  }

  const loc = body.locationUrl ? `\\n📍 <b>พิกัดส่งของ:</b> ${body.locationUrl}` : '';
  const notifyText = `✅ <b>ส่งสินค้าเรียบร้อย</b> (Delivered)\\n━━━━━━━━━━━━━━━━━━\\n🔖 <b>บิล:</b> #${oid}\\n👤 <b>ลูกค้า:</b> ${escapeHtml(cname)}\\n👨‍✈️ <b>คนขับ:</b> ${escapeHtml(driver)}\\n🚛 <b>รถ:</b> ${escapeHtml(vehicle)}${paymentText}${loc}\\n━━━━━━━━━━━━━━━━━━\\n🤖 <i>แจ้งเตือนผ่าน n8n Hub (LXC 105)</i>`;
  const gpsText = `🏁 <b>รถส่งสินค้าเสร็จสิ้น</b>\\n━━━━━━━━━━━━━━━━━━\\n🔖 <b>บิล:</b> #${oid}\\n🚛 <b>รถ:</b> ${escapeHtml(vehicle)} (กำลังเดินทางกลับร้าน)\\n👨‍✈️ <b>คนขับ:</b> ${escapeHtml(driver)}\\n━━━━━━━━━━━━━━━━━━\\n🤖 <i>แจ้งเตือนผ่าน n8n Hub (LXC 105)</i>`;
  
  return [
    { json: { channel: 'telegram', text: notifyText, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } },
    { json: { channel: 'telegram', text: gpsText, botToken: GPS_BOT_TOKEN, targetChatId: GPS_CHAT_ID } }
  ];
}

// 3.13 Fallback rawMessage
if (rawMessage && typeof rawMessage === 'string') {
  const isGps = body.target === 'gps' || body.bot === 'gps';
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
"""

workflow = [
  {
    "id": "pos_events_hub_01",
    "name": "pos_events_hub_01",
    "active": True,
    "nodes": [
      {
        "parameters": {
          "httpMethod": "POST",
          "path": "pos-notify",
          "responseMode": "onReceived",
          "responseData": "allEntries",
          "options": {}
        },
        "id": "33333333-0001-0001-0001-000000000001",
        "name": "Webhook Trigger",
        "type": "n8n-nodes-base.webhook",
        "typeVersion": 2,
        "position": [220, 300],
        "webhookId": "pos-notify"
      },
      {
        "parameters": {
          "operation": "executeQuery",
          "query": "SELECT setting_key, setting_value FROM system_settings WHERE setting_key LIKE 'telegram_notify%';"
        },
        "id": "33333333-0001-0001-0001-000000000006",
        "name": "Fetch System Settings",
        "type": "n8n-nodes-base.mySql",
        "typeVersion": 2.4,
        "position": [440, 300],
        "credentials": {
          "mySql": {
            "id": "c111111111111111",
            "name": "POS MySQL Master"
          }
        }
      },
      {
        "parameters": {
          "jsCode": js_code
        },
        "id": "33333333-0001-0001-0001-000000000002",
        "name": "Process Message and Check Settings",
        "type": "n8n-nodes-base.code",
        "typeVersion": 2,
        "position": [660, 300]
      },
      {
        "parameters": {
          "conditions": {
            "options": {
              "caseSensitive": True,
              "leftValue": "",
              "typeValidation": "strict"
            },
            "conditions": [
              {
                "id": "channel_is_line",
                "leftValue": "={{ $json.channel }}",
                "rightValue": "line",
                "operator": {
                  "type": "string",
                  "operation": "equals"
                }
              }
            ],
            "combinator": "and"
          }
        },
        "id": "33333333-0001-0001-0001-000000000004",
        "name": "Check Channel",
        "type": "n8n-nodes-base.if",
        "typeVersion": 2.2,
        "position": [900, 300]
      },
      {
        "parameters": {
          "method": "POST",
          "url": "=https://api.telegram.org/bot{{ $json.botToken }}/sendMessage",
          "sendBody": True,
          "bodyParameters": {
            "parameters": [
              {
                "name": "chat_id",
                "value": "={{ $json.targetChatId }}"
              },
              {
                "name": "text",
                "value": "={{ $json.text }}"
              },
              {
                "name": "parse_mode",
                "value": "HTML"
              }
            ]
          },
          "options": {}
        },
        "id": "33333333-0001-0001-0001-000000000003",
        "name": "Send to Telegram API",
        "type": "n8n-nodes-base.httpRequest",
        "typeVersion": 4.2,
        "position": [1140, 420]
      },
      {
        "parameters": {
          "method": "POST",
          "url": "https://api.line.me/v2/bot/message/push",
          "sendHeaders": True,
          "headerParameters": {
            "parameters": [
              {
                "name": "Authorization",
                "value": "=Bearer {{ $json.lineToken }}"
              },
              {
                "name": "Content-Type",
                "value": "application/json"
              }
            ]
          },
          "sendBody": True,
          "specifyBody": "json",
          "jsonBody": "={{ JSON.stringify({ to: $json.to, messages: $json.messages }) }}",
          "options": {
            "response": {
              "response": {
                "neverError": True
              }
            }
          }
        },
        "onError": "continueRegularOutput",
        "id": "33333333-0001-0001-0001-000000000005",
        "name": "Send to LINE API",
        "type": "n8n-nodes-base.httpRequest",
        "typeVersion": 4.2,
        "position": [1140, 200]
      }
    ],
    "connections": {
      "Webhook Trigger": {
        "main": [
          [
            {
              "node": "Fetch System Settings",
              "type": "main",
              "index": 0
            }
          ]
        ]
      },
      "Fetch System Settings": {
        "main": [
          [
            {
              "node": "Process Message and Check Settings",
              "type": "main",
              "index": 0
            }
          ]
        ]
      },
      "Process Message and Check Settings": {
        "main": [
          [
            {
              "node": "Check Channel",
              "type": "main",
              "index": 0
            }
          ]
        ]
      },
      "Check Channel": {
        "main": [
          [
            {
              "node": "Send to LINE API",
              "type": "main",
              "index": 0
            }
          ],
          [
            {
              "node": "Send to Telegram API",
              "type": "main",
              "index": 0
            }
          ]
        ]
      }
    },
    "settings": {
      "executionOrder": "v1",
      "timezone": "Asia/Bangkok"
    }
  }
]

with open("/tmp/pos_events_hub.json", "w", encoding="utf-8") as f:
    json.dump(workflow, f, ensure_ascii=False, indent=2)

print("Generated /tmp/pos_events_hub.json successfully")
