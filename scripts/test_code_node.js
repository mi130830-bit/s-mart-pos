const fs = require('fs');

const code = fs.readFileSync('/tmp/code_node_exact.js', 'utf8');

const body = {
  event: 'delivery_departure',
  vehicle: 'ดั้มเล็ก',
  orderId: 12283,
  customerName: 'ยู่ยี่ กุฏิพระ',
  customerPhone: '0966691777',
  customerAddress: 'บ้านป้าก่อย กุฏิพระ',
  driver: 'เอ็ม, โก่ย',
  price: 1270,
  isCod: false,
  paymentMethod: 'paid',
  destinationUrl: 'http://test'
};

const $input = {
  item: {
    json: {
      body: body
    }
  }
};

const fn = new Function('$input', code);
const res = fn($input);

console.log('Results length:', res.length);
res.forEach((r, idx) => {
  console.log(`[${idx}] botToken:`, r.json.botToken, 'chatId:', r.json.targetChatId);
});
