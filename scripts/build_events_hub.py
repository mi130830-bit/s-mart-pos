import json

js_code = """
// 1. à¸”à¸¶à¸‡à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ˆà¸²à¸ Webhook Payload
const webhookData = $('Webhook Trigger').first()?.json || {};
const body = webhookData.body || webhookData;
const event = String(body.event || '').toLowerCase();
const rawMessage = body.message || '';
const data = body.data || {};
const source = body.source || 'POS_DESKTOP';

// 2. à¸”à¸¶à¸‡à¸à¸²à¸£à¸•à¸±à¹‰à¸‡à¸„à¹ˆà¸²à¸ˆà¸²à¸ MySQL (system_settings)
const settingRows = $input.all().map(item => item.json);
const settings = {};
for (const row of settingRows) {
  if (row.setting_key) {
    settings[row.setting_key] = String(row.setting_value).toLowerCase() === 'true' || row.setting_value === '1' || row.setting_value === 1;
  }
}

// à¸à¸³à¸«à¸™à¸” Bot Token à¹à¸¥à¸° Chat ID à¸à¸¥à¸²à¸‡
const NOTIFY_BOT_TOKEN = '7839145001:AAGYNOWwm1qCZBGpVxXpGza_RhF6pvBtdy8';
const NOTIFY_CHAT_ID = '-5576020223';
const GPS_BOT_TOKEN = '8410912861:AAHbx46faZGY4_P__oz9j7CvS6YTCQP3FWg';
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

// 3. à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸ªà¸§à¸´à¸•à¸Šà¹Œ On/Off à¸•à¸²à¸¡ Event

// 3.1 à¸—à¸”à¸ªà¸­à¸šà¸à¸²à¸£à¹€à¸Šà¸·à¹ˆà¸­à¸¡à¸•à¹ˆà¸­ (Always allow)
if (event === 'test_connection') {
  return [{
    json: {
      channel: 'telegram',
      text: `ðŸ¤– <b>à¸—à¸”à¸ªà¸­à¸šà¹€à¸Šà¸·à¹ˆà¸­à¸¡à¸•à¹ˆà¸­à¸ˆà¸²à¸ POS Desktop à¸ªà¸³à¹€à¸£à¹‡à¸ˆ!</b>\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nâœ… à¸£à¸°à¸šà¸š POS à¹€à¸Šà¸·à¹ˆà¸­à¸¡à¸•à¹ˆà¸­à¸à¸±à¸š n8n Hub (LXC 105) à¸ªà¸¡à¸šà¸¹à¸£à¸“à¹Œ 100%\\nðŸ“… à¹€à¸§à¸¥à¸²: ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`,
      botToken: NOTIFY_BOT_TOKEN,
      targetChatId: NOTIFY_CHAT_ID
    }
  }];
}

// 3.2 à¸¥à¸šà¸šà¸´à¸¥ / à¸¢à¸à¹€à¸¥à¸´à¸à¸šà¸´à¸¥ (telegram_notify_delete_bill)
if (event === 'delete_bill' || event === 'void_bill' || event === 'void_order') {
  if (!settings['telegram_notify_delete_bill']) return [];
  const billId = data.orderId || data.billId || body.orderId || '-';
  const reason = data.reason || body.reason || 'à¹„à¸¡à¹ˆà¸£à¸°à¸šà¸¸à¸ªà¸²à¹€à¸«à¸•à¸¸';
  const cashier = data.cashier || body.cashier || data.userName || 'à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™';
  const amount = Number(data.totalAmount || data.grandTotal || body.totalAmount || 0);
  const amtStr = amount > 0 ? `\\nðŸ’° <b>à¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¸šà¸´à¸¥:</b> à¸¿${amount.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}` : '';
  
  const text = `ðŸš« <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸à¸²à¸£à¸¢à¸à¹€à¸¥à¸´à¸à¸šà¸´à¸¥ (Void Bill)</b>\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ§¾ <b>à¸šà¸´à¸¥:</b> #${billId}${amtStr}\\nðŸ‘¤ <b>à¸œà¸¹à¹‰à¸¢à¸à¹€à¸¥à¸´à¸:</b> ${escapeHtml(cashier)}\\nðŸ“ <b>à¹€à¸«à¸•à¸¸à¸œà¸¥:</b> ${escapeHtml(reason)}\\nðŸ“… <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.3 à¹à¸à¹‰à¹„à¸‚à¸šà¸´à¸¥ (telegram_notify_delete_bill)
if (event === 'edit_bill' || event === 'update_bill') {
  if (!settings['telegram_notify_delete_bill']) return [];
  const billId = data.orderId || data.billId || body.orderId || '-';
  const cashier = data.cashier || body.cashier || 'à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™';
  const oldAmt = Number(data.oldAmount || 0);
  const newAmt = Number(data.newAmount || 0);
  const reason = data.reason || 'à¹à¸à¹‰à¹„à¸‚à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸²';
  
  const text = `ðŸ”„ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¹à¸à¹‰à¹„à¸‚à¸šà¸´à¸¥</b>\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ§¾ <b>à¸šà¸´à¸¥:</b> #${billId}\\nðŸ’° <b>à¸¢à¸­à¸”à¹€à¸”à¸´à¸¡:</b> à¸¿${oldAmt.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}\\nðŸ’µ <b>à¸¢à¸­à¸”à¹ƒà¸«à¸¡à¹ˆ:</b> à¸¿${newAmt.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}\\nðŸ‘¤ <b>à¸œà¸¹à¹‰à¹à¸à¹‰à¹„à¸‚:</b> ${escapeHtml(cashier)}\\nðŸ“ <b>à¹€à¸«à¸•à¸¸à¸œà¸¥:</b> ${escapeHtml(reason)}\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.4 à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰ / à¸Šà¸³à¸£à¸°à¸«à¸™à¸µà¹‰ / à¸¥à¸‡à¸šà¸±à¸à¸Šà¸µ (telegram_notify_debt)
if (event === 'debt' || event === 'debt_payment' || event === 'credit_sale') {
  if (!settings['telegram_notify_debt']) return [];
  const isPay = event === 'debt_payment' || data.type === 'PAYMENT';
  const cname = data.customerName || body.customerName || 'à¸¥à¸¹à¸à¸„à¹‰à¸²';
  const amt = Number(data.amount || data.paidAmount || data.grandTotal || body.amount || 0);
  const remain = data.remainingDebt != null ? Number(data.remainingDebt) : null;
  const cashier = data.cashier || body.cashier || 'à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™';
  
  let title = isPay ? 'ðŸ’µ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¸«à¸™à¸µà¹‰ (Debt Payment)</b>' : 'ðŸ“ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸¥à¸¹à¸à¸„à¹‰à¸²à¸¥à¸‡à¸šà¸±à¸à¸Šà¸µ (Credit Sale)</b>';
  let remainStr = remain != null ? `\\nðŸ’³ <b>à¸«à¸™à¸µà¹‰à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­:</b> à¸¿${remain.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}` : '';
  
  const text = `${title}\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ‘¤ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²:</b> ${escapeHtml(cname)}\\nðŸ’° <b>à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™:</b> à¸¿${amt.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}${remainStr}\\nðŸ‘· <b>à¸œà¸¹à¹‰à¸—à¸³à¸£à¸²à¸¢à¸à¸²à¸£:</b> ${escapeHtml(cashier)}\\nðŸ“… <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.5 à¸›à¸´à¸”à¸à¸°à¸¥à¸´à¹‰à¸™à¸Šà¸±à¸ (telegram_notify_shift_close)
if (event === 'shift_close') {
  if (!settings['telegram_notify_shift_close']) return [];
  const shiftId = data.shiftId || body.shiftId || '-';
  const cashier = data.cashier || body.cashier || 'à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™';
  const totalSales = Number(data.totalSales || body.totalSales || 0);
  const expectedCash = Number(data.expectedCash || body.expectedCash || 0);
  const actualCash = Number(data.actualCash || body.actualCash || 0);
  const diff = actualCash - expectedCash;
  const diffStr = diff === 0 ? 'ðŸŸ¢ à¸•à¸£à¸‡à¹€à¸›à¹Šà¸°' : (diff > 0 ? `ðŸ”º à¹€à¸à¸´à¸™ à¸¿${diff.toFixed(2)}` : `ðŸ”» à¸‚à¸²à¸” à¸¿${Math.abs(diff).toFixed(2)}`);
  
  const text = `ðŸ”’ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸›à¸´à¸”à¸à¸°à¸¥à¸´à¹‰à¸™à¸Šà¸±à¸ (Shift Closed)</b>\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ·ï¸ <b>à¸à¸°à¸—à¸µà¹ˆ:</b> #${shiftId}\\nðŸ‘¤ <b>à¸œà¸¹à¹‰à¸›à¸´à¸”à¸à¸°:</b> ${escapeHtml(cashier)}\\nðŸ’° <b>à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸£à¸§à¸¡:</b> à¸¿${totalSales.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}\\nðŸ’µ <b>à¹€à¸‡à¸´à¸™à¸ªà¸”à¹ƒà¸™à¸¥à¸´à¹‰à¸™à¸Šà¸±à¸:</b> à¸¿${actualCash.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}\\nðŸ“Š <b>à¸œà¸¥à¸•à¹ˆà¸²à¸‡:</b> ${diffStr}\\nðŸ“… <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.6 à¸›à¸£à¸±à¸šà¸ªà¸•à¹‡à¸­à¸à¸ªà¸´à¸™à¸„à¹‰à¸² (telegram_notify_stock_adjust)
if (event === 'stock_adjust') {
  if (!settings['telegram_notify_stock_adjust']) return [];
  const pname = data.productName || body.productName || 'à¸ªà¸´à¸™à¸„à¹‰à¸²';
  const changeQty = Number(data.changeQuantity || data.quantity || body.quantity || 0);
  const remainQty = Number(data.remainingQuantity || data.stockQuantity || body.stockQuantity || 0);
  const reason = data.reason || body.reason || 'à¸›à¸£à¸±à¸šà¸ªà¸•à¹‡à¸­à¸à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™';
  const user = data.user || body.user || 'à¸žà¸™à¸±à¸à¸‡à¸²à¸™';
  const changePrefix = changeQty >= 0 ? `+${changeQty}` : `${changeQty}`;
  
  const text = `âš–ï¸ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸›à¸£à¸±à¸šà¸ªà¸•à¹‡à¸­à¸à¸ªà¸´à¸™à¸„à¹‰à¸² (Stock Adjust)</b>\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ“¦ <b>à¸ªà¸´à¸™à¸„à¹‰à¸²:</b> ${escapeHtml(pname)}\\nðŸ”„ <b>à¸›à¸£à¸±à¸šà¹€à¸›à¸¥à¸µà¹ˆà¸¢à¸™:</b> <code>${changePrefix}</code> à¸Šà¸´à¹‰à¸™\\nðŸ“Š <b>à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­à¹ƒà¸«à¸¡à¹ˆ:</b> <code>${remainQty}</code> à¸Šà¸´à¹‰à¸™\\nðŸ“ <b>à¹€à¸«à¸•à¸¸à¸œà¸¥:</b> ${escapeHtml(reason)}\\nðŸ‘¤ <b>à¸œà¸¹à¹‰à¸›à¸£à¸±à¸š:</b> ${escapeHtml(user)}\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.7 à¸¥à¸šà¸ªà¸´à¸™à¸„à¹‰à¸² (telegram_notify_delete_product)
if (event === 'delete_product') {
  if (!settings['telegram_notify_delete_product']) return [];
  const pname = data.productName || body.productName || 'à¸ªà¸´à¸™à¸„à¹‰à¸²';
  const barcode = data.barcode || body.barcode || '-';
  const user = data.user || body.user || 'à¸œà¸¹à¹‰à¸”à¸¹à¹à¸¥à¸£à¸°à¸šà¸š';
  
  const text = `ðŸ—‘ï¸ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸¥à¸šà¸ªà¸´à¸™à¸„à¹‰à¸² (Delete Product)</b>\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ“¦ <b>à¸ªà¸´à¸™à¸„à¹‰à¸²:</b> ${escapeHtml(pname)}\\nðŸ·ï¸ <b>à¸šà¸²à¸£à¹Œà¹‚à¸„à¹‰à¸”:</b> <code>${escapeHtml(barcode)}</code>\\nðŸ‘¤ <b>à¸œà¸¹à¹‰à¸¥à¸š:</b> ${escapeHtml(user)}\\nðŸ“… <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.8 à¸ªà¸³à¸£à¸­à¸‡à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥ (telegram_notify_backup)
if (event === 'backup') {
  if (!settings['telegram_notify_backup']) return [];
  const status = data.status || body.status || 'SUCCESS';
  const filename = data.filename || body.filename || 'backup.sql';
  const size = data.size || body.size || '-';
  const icon = status === 'SUCCESS' ? 'ðŸ’¾' : 'âš ï¸';
  const title = status === 'SUCCESS' ? 'à¸ªà¸³à¸£à¸­à¸‡à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ªà¸³à¹€à¸£à¹‡à¸ˆ' : 'à¸ªà¸³à¸£à¸­à¸‡à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¹‰à¸¡à¹€à¸«à¸¥à¸§';
  
  const text = `${icon} <b>${title} (Database Backup)</b>\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ“ <b>à¹„à¸Ÿà¸¥à¹Œ:</b> <code>${escapeHtml(filename)}</code>\\nðŸ“Š <b>à¸‚à¸™à¸²à¸”:</b> ${escapeHtml(size)}\\nðŸ“… <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.9 à¹€à¸›à¸´à¸”à¹à¸­à¸›à¸žà¸¥à¸´à¹€à¸„à¸Šà¸±à¸™ (telegram_notify_app_open)
if (event === 'app_open') {
  if (!settings['telegram_notify_app_open']) return [];
  const machine = data.machine || body.machine || 'à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¹à¸„à¸Šà¹€à¸Šà¸µà¸¢à¸£à¹Œ';
  const version = data.version || body.version || '';
  
  const text = `ðŸ“± <b>à¹€à¸›à¸´à¸”à¹à¸­à¸›à¸žà¸¥à¸´à¹€à¸„à¸Šà¸±à¸™ POS (App Open)</b>\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ–¥ï¸ <b>à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡:</b> ${escapeHtml(machine)} ${version ? `(v${version})` : ''}\\nðŸ“… <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.10 à¸„à¸´à¸”à¹€à¸‡à¸´à¸™à¸—à¸¸à¸à¸šà¸´à¸¥ (telegram_notify_payment)
if (event === 'sale' || event === 'payment') {
  if (!settings['telegram_notify_payment']) return [];
  const oid = data.orderId || body.orderId || '-';
  const total = Number(data.grandTotal || body.grandTotal || 0);
  const method = data.paymentMethod || body.paymentMethod || 'à¹€à¸‡à¸´à¸™à¸ªà¸”';
  const cname = data.customerName || body.customerName || 'à¸¥à¸¹à¸à¸„à¹‰à¸²à¸—à¸±à¹ˆà¸§à¹„à¸›';
  
  const text = `ðŸ’° <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸à¸²à¸£à¸‚à¸²à¸¢ (New Sale)</b>\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ§¾ <b>à¸šà¸´à¸¥:</b> #${oid}\\nðŸ’µ <b>à¸¢à¸­à¸”à¸ªà¸¸à¸—à¸˜à¸´:</b> à¸¿${total.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}\\nðŸ’³ <b>à¸Šà¸³à¸£à¸°à¹‚à¸”à¸¢:</b> ${escapeHtml(method)}\\nðŸ‘¤ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²:</b> ${escapeHtml(cname)}\\nðŸ“… <b>à¹€à¸§à¸¥à¸²:</b> ${new Date().toLocaleString('th-TH', { timeZone: 'Asia/Bangkok' })}\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ¤– <i>à¸£à¸°à¸šà¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´ n8n à¸šà¸™ Proxmox LXC 105</i>`;
  return [{ json: { channel: 'telegram', text, botToken: NOTIFY_BOT_TOKEN, targetChatId: NOTIFY_CHAT_ID } }];
}

// 3.11 à¸‡à¸²à¸™à¸ˆà¸±à¸”à¸ªà¹ˆà¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²: à¸›à¸¥à¹ˆà¸­à¸¢à¸£à¸– (telegram_notify_delivery) -> PosGPS à¹€à¸—à¹ˆà¸²à¸™à¸±à¹‰à¸™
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
    paymentText = `\\nðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸ’µ <b>à¹€à¸à¹‡à¸šà¹€à¸‡à¸´à¸™à¸›à¸¥à¸²à¸¢à¸—à¸²à¸‡ COD à¸¿${collectedCod.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})}</b>`;
  } else if (amt > 0) {
    paymentText = `\\nðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸ“ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²à¸¥à¸‡à¸šà¸±à¸à¸Šà¸µ (à¸¢à¸­à¸”à¸«à¸™à¸µà¹‰ à¸¿${amt.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})})</b>`;
  }

  const phoneStr = phone ? `\\nðŸ“ž <b>à¹€à¸šà¸­à¸£à¹Œà¹‚à¸—à¸£:</b> ${escapeHtml(phone)}` : '';
  const addrStr = addr ? `\\nðŸ  <b>à¹„à¸›à¸ªà¹ˆà¸‡à¸—à¸µà¹ˆ:</b> ${escapeHtml(addr)}` : '';
  const destStr = body.destinationUrl ? `\\nðŸ“ <b>à¸žà¸´à¸à¸±à¸”à¸›à¸¥à¸²à¸¢à¸—à¸²à¸‡:</b> ${body.destinationUrl}` : '';
  const track = body.trackingUrl ? `\\nðŸ—ºï¸ <b>à¸¥à¸´à¸‡à¸à¹Œà¸•à¸´à¸”à¸•à¸²à¸¡à¸£à¸–à¸ªà¸”:</b> ${body.trackingUrl}` : '';

  const text = `ðŸšš <b>à¸›à¸¥à¹ˆà¸­à¸¢à¸£à¸–à¸ˆà¸±à¸”à¸ªà¹ˆà¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²</b> (Out for Delivery)\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸš› <b>à¸£à¸–:</b> ${escapeHtml(vehicle)}\\nðŸ”– <b>à¸šà¸´à¸¥:</b> #${oid}\\nðŸ‘¤ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²:</b> ${escapeHtml(cname)}${phoneStr}${addrStr}\\nðŸ‘· <b>à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸ªà¹ˆà¸‡:</b> ${escapeHtml(driver)}${paymentText}${destStr}${track}\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ¤– <i>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸à¸­à¸‡à¸£à¸–à¸œà¹ˆà¸²à¸™ n8n Hub (LXC 105)</i>`;

  return [
    { json: { channel: 'telegram', text, botToken: GPS_BOT_TOKEN, targetChatId: GPS_CHAT_ID } }
  ];
}

// 3.12 à¸‡à¸²à¸™à¸ˆà¸±à¸”à¸ªà¹ˆà¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²: à¸ªà¹ˆà¸‡à¸ªà¸³à¹€à¸£à¹‡à¸ˆ (telegram_notify_delivery) -> PosGPS à¹€à¸—à¹ˆà¸²à¸™à¸±à¹‰à¸™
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
    paymentText = `\\nðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸ’µ <b>à¹€à¸à¹‡à¸šà¹€à¸‡à¸´à¸™ COD à¸ªà¸³à¹€à¸£à¹‡à¸ˆ à¸¿${collectedCod.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})}</b> (à¹€à¸‡à¸´à¸™à¸­à¸¢à¸¹à¹ˆà¸—à¸µà¹ˆ ${escapeHtml(driver)})`;
  } else if (amt > 0) {
    paymentText = `\\nðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸ“ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²à¸¥à¸‡à¸šà¸±à¸à¸Šà¸µ (à¸¢à¸­à¸”à¸«à¸™à¸µà¹‰ à¸¿${amt.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})})</b>`;
  } else {
    paymentText = `\\nðŸ’° <b>à¸à¸²à¸£à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™:</b> ðŸŸ¢ <b>à¸Šà¸³à¸£à¸°à¹€à¸‡à¸´à¸™à¹à¸¥à¹‰à¸§</b>`;
  }

  const loc = body.locationUrl ? `\\nðŸ“ <b>à¸žà¸´à¸à¸±à¸”à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡:</b> ${body.locationUrl}` : '';
  const text = `ðŸ <b>à¸£à¸–à¸ªà¹ˆà¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²à¹€à¸ªà¸£à¹‡à¸ˆà¸ªà¸´à¹‰à¸™</b> (Delivered)\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ”– <b>à¸šà¸´à¸¥:</b> #${oid}\\nðŸš› <b>à¸£à¸–:</b> ${escapeHtml(vehicle)} (à¸à¸³à¸¥à¸±à¸‡à¹€à¸”à¸´à¸™à¸—à¸²à¸‡à¸à¸¥à¸±à¸šà¸£à¹‰à¸²à¸™)\\nðŸ‘¤ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²:</b> ${escapeHtml(cname)}\\nðŸ‘¨â€âœˆï¸ <b>à¸„à¸™à¸‚à¸±à¸š:</b> ${escapeHtml(driver)}${paymentText}${loc}\\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\nðŸ¤– <i>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸à¸­à¸‡à¸£à¸–à¸œà¹ˆà¸²à¸™ n8n Hub (LXC 105)</i>`;
  
  return [
    { json: { channel: 'telegram', text, botToken: GPS_BOT_TOKEN, targetChatId: GPS_CHAT_ID } }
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

