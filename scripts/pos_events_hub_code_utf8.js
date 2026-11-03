const item = $input.item.json;
const body = item.body || item;
const event = body.event || 'general';
const rawMessage = body.message || body.text || '';
const data = body.data || {};

const NOTIFY_BOT_TOKEN = '7839145001:AAGSrmwxZFj9yj_AH042hTOetu-bsq_h_ak';
const NOTIFY_CHAT_ID = '-5576020223';

const GPS_BOT_TOKEN = '8410912861:AAF70xuj0NglZcXo55E3tuLIJBRSdj0Uu-8';
const GPS_CHAT_ID = '-5507041706';

const DEFAULT_LINE_TOKEN = 'AMfjNIIHGqjpGoDnwXvJpOICWRJwekvmHr/TD3eIdGjG5D/ti/de+1H7hG1CYa78JFUdgrHJMZCq0wznkxCosr3B6QUHIvKuPSIO/BFVzs61MewKv8Xxmn1RYFczOKSra6HwFDQ65cCrhIcIcmlPuwdB04t89/1O/w1cDnyilFU=';

// 🛑 QUIET HOURS GUARD (17:01 - 07:00 น.)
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
    formatted += '\n\n🤖 <i>แจ้งเตือนผ่าน n8n Hub (LXC 105)</i>';
  }
  return formatted;
}

// 🟢 LINE OA Direct Events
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
  const altText = body.altText || data.altText || 'ใบเสร็จ / รายการจากร้าน S-Mart';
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
  const vehicle = body.vehicle || data.vehicle || 'รถส่งของ';
  const status = body.status || data.status || '';
  let text = '';
  if (rawMessage) {
    text = formatMarkdownToHtml(rawMessage);
  } else if (status === 'online' || status === 'started') {
    text = `🟢 <b>${escapeHtml(vehicle)} สตาร์ทรถแล้ว!</b>\n━━━━━━━━━━━━━━━━━━\n📡 ระบบ GPS ออนไลน์และกำลังส่งสัญญาณ\n⏰ <b>เวลา:</b> ${new Date().toLocaleString('th-TH', {timeZone: 'Asia/Bangkok'})}\n━━━━━━━━━━━━━━━━━━\n🤖 <i>ระบบติดตามกองรถ S-Mart Logistics</i>`;
  } else {
    text = `🛑 <b>${escapeHtml(vehicle)} ดับเครื่อง!</b>\n━━━━━━━━━━━━━━━━━━\n⚠️ สัญญาณ GPS ขาดหาย หรือดับเครื่องยนต์เกิน 2 นาที\n⏰ <b>เวลา:</b> ${new Date().toLocaleString('th-TH', {timeZone: 'Asia/Bangkok'})}\n━━━━━━━━━━━━━━━━━━\n🤖 <i>ระบบติดตามกองรถ S-Mart Logistics</i>`;
  }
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
  const vehicle = body.vehicle || data.vehicle || 'รถส่งของ';
  const cname = body.customerName || data.customerName || '-';
  const phone = body.customerPhone || data.customerPhone || '';
  const addr = body.customerAddress || data.customerAddress || '';
  const driver = body.driver || data.driver || '-';
  const amt = Number(body.price || body.totalAmount || data.price || 0);
  const isCod = body.isCod === true || body.paymentMethod === 'cod';
  const isPaid = body.paymentMethod === 'paid';
  
  let paymentText = '';
  if (isPaid) {
    paymentText = '💰 <b>การชำระเงิน:</b> 🟢 <b>ชำระเงินแล้ว (ไม่ต้องเก็บเงิน)</b>';
  } else if (isCod) {
    paymentText = `💰 <b>การชำระเงิน:</b> 🔴 <b>เก็บเงินปลายทาง (COD) ฿${amt.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})}</b>`;
  } else if (amt > 0) {
    paymentText = `💰 <b>การชำระเงิน:</b> 📝 <b>ลูกค้าลงบัญชี/ขายเชื่อ (ยอด ฿${amt.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})})</b>`;
  } else {
    paymentText = '💰 <b>การชำระเงิน:</b> 🟢 <b>ชำระเงินเรียบร้อยแล้ว</b>';
  }

  const phoneStr = phone ? `\n📞 <b>เบอร์โทร:</b> <code>${escapeHtml(phone)}</code>` : '';
  const addrStr = addr ? `\n🏠 <b>สถานที่ส่ง:</b> ${escapeHtml(addr)}` : '';
  const destStr = body.destinationUrl ? `\n📍 <a href="${body.destinationUrl}">🗺️ นำทางด้วย Google Maps</a>` : '';
  const track = body.trackingUrl ? `\n🌐 <a href="${body.trackingUrl}">📡 ติดตามตำแหน่งรถสด</a>` : '';

  const timeStr = new Intl.DateTimeFormat('th-TH', {
    timeZone: 'Asia/Bangkok',
    hour: '2-digit',
    minute: '2-digit',
    day: 'numeric',
    month: 'short'
  }).format(now);

  const text = `🚚 <b>ปล่อยรถจัดส่งสินค้า</b> (Out for Delivery)\n━━━━━━━━━━━━━━━━━━\n🚛 <b>ยานพาหนะ:</b> <code>${escapeHtml(vehicle)}</code>\n🔖 <b>เลขที่บิล:</b> <b>#${oid}</b>\n⏰ <b>เวลาออกรถ:</b> ${timeStr} น.\n━━━━━━━━━━━━━━━━━━\n👤 <b>ลูกค้า:</b> <b>${escapeHtml(cname)}</b>${phoneStr}${addrStr}\n👷 <b>ทีมงานจัดส่ง:</b> ${escapeHtml(driver)}\n━━━━━━━━━━━━━━━━━━\n${paymentText}\n━━━━━━━━━━━━━━━━━━${destStr}${track}\n🤖 <i>ระบบติดตามกองรถ S-Mart Logistics</i>`;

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
  const vehicle = body.vehicle || data.vehicle || 'รถส่งของ';
  const driver = body.driver || data.driver || '-';
  const amt = Number(body.price || data.price || 0);
  const isCod = body.isCod === true || data.isCod === true;
  const payMethod = String(body.paymentMethod || data.paymentMethod || '').toLowerCase();
  
  let paymentText = '';
  if (isCod || payMethod === 'cod') {
    paymentText = `\n💰 <b>การชำระเงิน:</b> 🔴 <b>เก็บเงินปลายทาง (COD) ฿${amt.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})}</b>`;
  } else if (payMethod.includes('credit') || payMethod.includes('เชื่อ') || payMethod.includes('ลงบัญชี')) {
    paymentText = `\n💰 <b>การชำระเงิน:</b> 📝 <b>ลงบัญชี/ขายเชื่อ (เซ็นรับของ)</b>`;
  } else {
    paymentText = `\n💰 <b>การชำระเงิน:</b> 🟢 <b>ชำระเงินแล้ว (ไม่ต้องเก็บเงิน)</b>`;
  }

  const phoneStr = phone ? `\n📞 <b>เบอร์โทร:</b> <code>${escapeHtml(phone)}</code>` : '';
  const addrStr = addr ? `\n🏠 <b>สถานที่ส่ง:</b> ${escapeHtml(addr)}` : '';
  const locStr = body.locationUrl ? `\n📍 <a href="${body.locationUrl}">🗺️ ดูตำแหน่งที่จอดรถจริง</a>` : '';

  const timeStr = new Intl.DateTimeFormat('th-TH', {
    timeZone: 'Asia/Bangkok',
    hour: '2-digit',
    minute: '2-digit'
  }).format(now);

  const text = `📍 <b>[${escapeHtml(vehicle)}] ถึงจุดส่งของแล้ว!</b>\n━━━━━━━━━━━━━━━━━━\n🔖 <b>บิล:</b> <b>#${oid}</b>\n⏰ <b>เวลาถึง:</b> ${timeStr} น.\n👤 <b>ลูกค้า:</b> <b>${escapeHtml(cname)}</b>${phoneStr}${addrStr}\n👷 <b>พนักงานส่ง:</b> ${escapeHtml(driver)}${paymentText}${locStr}\n━━━━━━━━━━━━━━━━━━\n🤖 <i>ระบบติดตามกองรถ S-Mart Logistics</i>`;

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
    paymentText = `\n💰 <b>การชำระเงิน:</b> 💵 <b>เก็บเงิน COD สำเร็จ ฿${collectedCod.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})}</b> (เงินอยู่ที่ ${escapeHtml(driver)})`;
  } else if (amt > 0) {
    paymentText = `\n💰 <b>การชำระเงิน:</b> 📝 <b>ลูกค้าลงบัญชี (ยอดหนี้ ฿${amt.toLocaleString('th-TH', {minimumFractionDigits: 2, maximumFractionDigits: 2})})</b>`;
  } else {
    paymentText = `\n💰 <b>การชำระเงิน:</b> 🟢 <b>ส่งมอบสินค้าเรียบร้อย (ชำระแล้ว)</b>`;
  }

  const timeStr = new Intl.DateTimeFormat('th-TH', {
    timeZone: 'Asia/Bangkok',
    hour: '2-digit',
    minute: '2-digit'
  }).format(now);

  const loc = body.locationUrl ? `\n📍 <a href="${body.locationUrl}">🗺️ พิกัดปิดงานจริง</a>` : '';
  const noteStr = body.note ? `\n📝 <b>หมายเหตุ:</b> ${escapeHtml(body.note)}` : '';

  const gpsText = `🏁 <b>จัดส่งสำเร็จ & กำลังกลับร้าน</b>\n━━━━━━━━━━━━━━━━━━\n🔖 <b>บิล:</b> <b>#${oid}</b>\n🚛 <b>รถ:</b> <code>${escapeHtml(vehicle)}</code>\n👨‍✈️ <b>คนขับ:</b> ${escapeHtml(driver)}\n👤 <b>ลูกค้า:</b> ${escapeHtml(cname)}\n⏰ <b>เวลาปิดงาน:</b> ${timeStr} น.${paymentText}${noteStr}${loc}\n━━━━━━━━━━━━━━━━━━\n🤖 <i>ระบบติดตามกองรถ S-Mart Logistics</i>`;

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
    text = `💾 <b>สำรองฐานข้อมูลสำเร็จ</b> (Database Backup)\n━━━━━━━━━━━━━━━━━━\n🗄️ <b>ฐานข้อมูล:</b> ${escapeHtml(dbName)}\n📦 <b>ไฟล์:</b> <code>${escapeHtml(fileName)}</code>\n📊 <b>ขนาด:</b> ${escapeHtml(fileSize)}${duration ? `\n⏱️ <b>เวลาที่ใช้:</b> ${escapeHtml(duration)}` : ''}\n⏰ <b>เวลา:</b> ${new Date().toLocaleString('th-TH', {timeZone: 'Asia/Bangkok'})}\n━━━━━━━━━━━━━━━━━━\n🤖 <i>ระบบอัตโนมัติ n8n บน Proxmox LXC 105</i>`;
  } else {
    text = `🚨 <b>สำรองฐานข้อมูลล้มเหลว!</b> (Backup Failed)\n━━━━━━━━━━━━━━━━━━\n🗄️ <b>ฐานข้อมูล:</b> ${escapeHtml(dbName)}\n❌ <b>ข้อผิดพลาด:</b> ${escapeHtml(errorMsg || 'เกิดข้อผิดพลาดในการ dump')}\n⏰ <b>เวลา:</b> ${new Date().toLocaleString('th-TH', {timeZone: 'Asia/Bangkok'})}\n⚠️ โปรดเข้าตรวจสอบเครื่องเซิร์ฟเวอร์ด่วน!\n━━━━━━━━━━━━━━━━━━\n🤖 <i>ระบบอัตโนมัติ n8n บน Proxmox LXC 105</i>`;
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
  const text = `🔔 <b>แจ้งเตือนจากระบบ POS (${escapeHtml(event)})</b>\n━━━━━━━━━━━━━━━━━━\n${escapeHtml(JSON.stringify(data || body, null, 2))}\n━━━━━━━━━━━━━━━━━━\n🤖 <i>แจ้งเตือนผ่าน n8n Hub (LXC 105)</i>`;
  results.push({
    json: {
      channel: 'telegram',
      text,
      botToken: NOTIFY_BOT_TOKEN,
      targetChatId: NOTIFY_CHAT_ID
    }
  });
}

return results;

