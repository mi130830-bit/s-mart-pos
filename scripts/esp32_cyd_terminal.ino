/* ==============================================================================
   ESP32-2432S028R (CYD 2.8") Hybrid POS Terminal & Quick PromptPay Generator
   ==============================================================================
   อุปกรณ์: บอร์ด ESP32 จอ 2.8 นิ้ว สัมผัส (Touch XPT2046 + ILI9341 320x240)
   ความสามารถ:
   1. สลับดูยอดแคชเชียร์ เครื่อง 1 / เครื่อง 2 แบบ Real-time
   2. โหมดโอนเงิน -> ขึ้น Dynamic PromptPay QR Code ล็อคยอดทันที
   3. โหมดลงบัญชี -> ขึ้น Canvas ให้ช่างเซ็นชื่อกำกับบิลด้วยปากกา Stylus
   4. โหมดสร้าง QR ด่วน (⚡ Quick QR) -> แป้นตัวเลข Numpad + ปุ่มลัดยอดฮิต (20, 35, 45, 50, 100)
      สร้าง QR พร้อมยอดใน 2 วินาที สำหรับลูกค้าส่งพัสดุ / บริการนอกระบบ POS
   ============================================================================== */

#include <WiFi.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>
#include <TFT_eSPI.h>      // กราฟิกและฟอนต์ (ILI9341 320x240)
#include <XPT2046_Touchscreen.h>
#include <qrcode.h>        // คลังสร้าง QR Code ขาวดำความเร็วสูง

// --- Wi-Fi & Backend Server Configuration ---
const char* WIFI_SSID     = "SMARTPOS_WIFI";
const char* WIFI_PASSWORD = "your_wifi_password";
const char* BACKEND_HOST  = "http://192.168.1.202:8080"; // LXC 101 LAN IP
const char* STORE_PROMPTPAY = "0812345678";              // เบอร์พร้อมเพย์ร้าน หรือ Tax ID 13 หลัก

// --- Hardware Pins (ESP32-2432S028R / CYD) ---
#define XPT2046_IRQ   36
#define XPT2046_MOSI  32
#define XPT2046_MISO  39
#define XPT2046_CLK   25
#define XPT2046_CS    33

SPIClass mySpi = SPIClass(VSPI);
XPT2046_Touchscreen ts(XPT2046_CS, XPT2046_IRQ);
TFT_eSPI tft = TFT_eSPI();

// --- Application State ---
enum TerminalMode {
  MODE_MONITOR_M1,     // ดูยอดเครื่อง 1
  MODE_MONITOR_M2,     // ดูยอดเครื่อง 2
  MODE_SIGNATURE,      // หน้าจอให้ลูกค้า/ช่างเซ็นชื่อ
  MODE_QUICK_QR_INPUT, // แป้นพิมพ์ตัวเลขสร้าง QR ด่วน (พัสดุ)
  MODE_QUICK_QR_SHOW   // แสดง QR พัสดุพร้อมยอด
};

TerminalMode currentMode = MODE_MONITOR_M1;
int activeStation = 1;

// ข้อมูลสถานะเครื่องคิดเงินปัจจุบัน
float totalAmount = 0.0;
float receivedAmount = 0.0;
float changeAmount = 0.0;
int itemCount = 0;
String paymentType = "NONE"; // CASH, PROMPTPAY, CREDIT
String customerName = "-";
String serverQrPayload = "";

// ข้อมูล Quick QR ด่วน
String quickAmountStr = "";
float quickAmount = 0.0;

unsigned long lastPollTime = 0;
const unsigned long POLL_INTERVAL = 1000; // Poll backend ทุก 1 วินาที (หรือใช้ SSE)

// --- ฟังก์ชันคำนวณ CRC16-CCITT สำหรับ PromptPay EMVCo Standard ---
uint16_t crc16(const char* data, int length) {
  uint16_t crc = 0xFFFF;
  for (int i = 0; i < length; i++) {
    crc ^= (uint16_t)data[i] << 8;
    for (int j = 0; j < 8; j++) {
      if (crc & 0x8000) {
        crc = (crc << 1) ^ 0x1021;
      } else {
        crc <<= 1;
      }
    }
  }
  return crc;
}

// สร้าง EMVCo PromptPay Payload พร้อมล็อคยอดเงิน
String generatePromptPayPayload(String target, float amount) {
  String targetClean = target;
  targetClean.replace("-", "");
  targetClean.trim();

  // กำหนด Type ของ Target (01 = เบอร์มือถือขึ้นต้น 66, 02 = เลขบัตร/Tax ID 13 หลัก)
  String targetTag = "";
  if (targetClean.length() == 10 && targetClean.startsWith("0")) {
    targetTag = "01130066" + targetClean.substring(1);
  } else if (targetClean.length() == 13) {
    targetTag = "0213" + targetClean;
  } else {
    targetTag = "01130066" + targetClean;
  }

  String merchantInfo = "0016A000000677010111" + targetTag;
  char buf[16];
  sprintf(buf, "%02d", merchantInfo.length());
  String tag29 = "29" + String(buf) + merchantInfo;

  String pAmount = "";
  if (amount > 0.001) {
    char amtBuf[16];
    sprintf(amtBuf, "%.2f", amount);
    String amtStr = String(amtBuf);
    sprintf(buf, "%02d", amtStr.length());
    pAmount = "54" + String(buf) + amtStr;
  }

  String raw = "000201010212" + tag29 + "5303764" + pAmount + "5802TH6304";
  uint16_t checksum = crc16(raw.c_str(), raw.length());

  char hexCrc[5];
  sprintf(hexCrc, "%04X", checksum);
  return raw + String(hexCrc);
}

// --- ฟังก์ชันวาด QR Code บนจอ TFT ---
void drawQrCode(String payload, int xOffset, int yOffset, int scale = 3) {
  QRCode qrcode;
  uint8_t qrcodeData[qrcode_getBufferSize(3)];
  qrcode_initText(&qrcode, qrcodeData, 3, 0, payload.c_str());

  int qrSize = qrcode.size * scale;
  tft.fillRect(xOffset - 6, yOffset - 6, qrSize + 12, qrSize + 12, TFT_WHITE);

  for (uint8_t y = 0; y < qrcode.size; y++) {
    for (uint8_t x = 0; x < qrcode.size; x++) {
      if (qrcode_getModule(&qrcode, x, y)) {
        tft.fillRect(xOffset + (x * scale), yOffset + (y * scale), scale, scale, TFT_BLACK);
      } else {
        tft.fillRect(xOffset + (x * scale), yOffset + (y * scale), scale, scale, TFT_WHITE);
      }
    }
  }
}

// --- UI Header & Navigation Bar ---
void drawTopNavbar() {
  tft.fillRect(0, 0, 320, 32, 0x1207); // Dark Green Slate
  
  // Tab 1: เครื่อง 1
  if (currentMode == MODE_MONITOR_M1) {
    tft.fillRoundRect(4, 3, 94, 26, 6, 0x052A); // Active Green
    tft.setTextColor(TFT_WHITE);
  } else {
    tft.fillRoundRect(4, 3, 94, 26, 6, 0x2124);
    tft.setTextColor(0xBDF7);
  }
  tft.setTextDatum(MC_DATUM);
  tft.drawString("เครื่อง 1", 51, 16, 2);

  // Tab 2: เครื่อง 2
  if (currentMode == MODE_MONITOR_M2) {
    tft.fillRoundRect(102, 3, 94, 26, 6, 0x052A);
    tft.setTextColor(TFT_WHITE);
  } else {
    tft.fillRoundRect(102, 3, 94, 26, 6, 0x2124);
    tft.setTextColor(0xBDF7);
  }
  tft.drawString("เครื่อง 2", 149, 16, 2);

  // Tab 3: สร้าง QR ด่วน (⚡ Quick QR)
  if (currentMode == MODE_QUICK_QR_INPUT || currentMode == MODE_QUICK_QR_SHOW) {
    tft.fillRoundRect(200, 3, 116, 26, 6, 0xD400); // Amber Orange Active
    tft.setTextColor(TFT_WHITE);
  } else {
    tft.fillRoundRect(200, 3, 116, 26, 6, 0x5240);
    tft.setTextColor(0xFD20);
  }
  tft.drawString("⚡ QR พัสดุด่วน", 258, 16, 2);
}

// --- 1. หน้าจอแสดงยอด / แคชเชียร์ (Monitor Mode) ---
void renderMonitorScreen() {
  tft.fillRect(0, 32, 320, 208, 0xF7BE); // Background Warm Light Gray
  drawTopNavbar();

  // กล่องหัวบิล
  tft.fillRoundRect(8, 38, 304, 36, 8, TFT_WHITE);
  tft.setTextColor(0x4208);
  tft.drawString("ลูกค้า: " + customerName, 18, 48, 2);
  tft.drawString("รายการ: " + String(itemCount) + " ชิ้น", 240, 48, 2);

  if (paymentType == "PROMPTPAY" && serverQrPayload.length() > 0) {
    // โหมดโอนเงิน -> วาด PromptPay QR Code
    tft.fillRoundRect(8, 78, 304, 154, 8, TFT_WHITE);
    drawQrCode(serverQrPayload, 18, 86, 3);

    tft.setTextColor(0x03E0); // Emerald Green
    tft.drawString("สแกนจ่ายพร้อมเพย์", 215, 96, 2);
    tft.setTextColor(TFT_BLACK);
    tft.drawString("ยอดเงิน:", 215, 122, 2);
    tft.drawString("B" + String(totalAmount, 2), 215, 150, 4);

    tft.setTextColor(0x7BEF);
    tft.drawString("ชื่อร้าน: ส.มาทวัสดุ", 215, 180, 1);
    tft.drawString("(ตรวจสอบยอดเงินเข้า)", 215, 194, 1);
  } else {
    // โหมดคิดเงินปกติ / รับเงินสด
    tft.fillRoundRect(8, 78, 304, 110, 8, TFT_WHITE);
    tft.setTextColor(0x2104);
    tft.drawString("ยอดรวมทั้งสิ้น", 20, 94, 2);
    tft.setTextColor(0x03E0);
    tft.drawString("B " + String(totalAmount, 2), 160, 134, 6);

    // แถบเงินสด & เงินทอน
    tft.fillRoundRect(8, 192, 148, 42, 6, 0xE71C);
    tft.setTextColor(0x31A6);
    tft.drawString("รับเงิน: B" + String(receivedAmount, 2), 74, 213, 2);

    tft.fillRoundRect(164, 192, 148, 42, 6, 0xFD68);
    tft.setTextColor(0xD000);
    tft.drawString("ทอน: B" + String(changeAmount, 2), 238, 213, 2);
  }
}

// --- 2. หน้าจอสร้าง QR ด่วน (Quick PromptPay Numpad) ---
void renderQuickQrNumpad() {
  tft.fillRect(0, 32, 320, 208, 0x18C3); // Slate Navy Dark
  drawTopNavbar();

  // ช่องแสดงยอดเงินที่กด
  tft.fillRoundRect(8, 36, 304, 38, 8, TFT_BLACK);
  tft.setTextColor(0x07E0); // Bright Green LED
  tft.drawString(quickAmountStr.length() > 0 ? "B " + quickAmountStr : "B 0.00", 295, 47, 4);

  // ปุ่มยอดฮิต Preset (20, 35, 45, 50, 100)
  int presets[] = {20, 35, 45, 50, 100};
  for (int i = 0; i < 5; i++) {
    int px = 8 + (i * 62);
    tft.fillRoundRect(px, 78, 58, 26, 6, 0x2A69);
    tft.setTextColor(TFT_WHITE);
    tft.drawString("+" + String(presets[i]), px + 29, 91, 2);
  }

  // แป้น Numpad (1-9, C, 0, ตกลง)
  const char* keys[4][3] = {
    {"1", "2", "3"},
    {"4", "5", "6"},
    {"7", "8", "9"},
    {"C", "0", "OK"}
  };

  for (int r = 0; r < 4; r++) {
    for (int c = 0; c < 3; c++) {
      int kx = 8 + (c * 103);
      int ky = 108 + (r * 31);
      uint16_t btnColor = 0x39E7;
      if (String(keys[r][c]) == "C") btnColor = 0xA800; // Red Clear
      if (String(keys[r][c]) == "OK") btnColor = 0x0460; // Green OK

      tft.fillRoundRect(kx, ky, 98, 28, 6, btnColor);
      tft.setTextColor(TFT_WHITE);
      tft.drawString(keys[r][c], kx + 49, ky + 14, 2);
    }
  }
}

// --- 3. หน้าจอแสดงผล Quick PromptPay ที่สร้างเสร็จ ---
void renderQuickQrShow() {
  tft.fillRect(0, 32, 320, 208, TFT_WHITE);
  drawTopNavbar();

  String payload = generatePromptPayPayload(STORE_PROMPTPAY, quickAmount);
  drawQrCode(payload, 20, 48, 4); // QR ใหญ่คมชัด

  tft.setTextColor(0x0460);
  tft.drawString("สแกนจ่ายพัสดุ", 225, 60, 2);
  tft.setTextColor(TFT_BLACK);
  tft.drawString("ยอดเงินโอน:", 225, 90, 2);
  tft.setTextColor(0xD000); // Red highlight
  tft.drawString("B" + String(quickAmount, 2), 225, 120, 4);

  // ปุ่มกดปิดกลับหน้าเดิม
  tft.fillRoundRect(165, 175, 145, 45, 10, 0x052A);
  tft.setTextColor(TFT_WHITE);
  tft.drawString("เสร็จสิ้น / ปิด", 237, 197, 2);
}

// --- 4. หน้าจอเซ็นชื่อ Stylus Canvas ---
void renderSignaturePad() {
  tft.fillRect(0, 32, 320, 208, TFT_WHITE);
  drawTopNavbar();

  tft.setTextColor(0x4208);
  tft.drawString("เซ็นชื่อกำกับบิล: " + customerName + " (ยอด B" + String(totalAmount, 2) + ")", 10, 38, 2);
  tft.drawFastHLine(10, 56, 300, 0xBDD7);

  // ปุ่มด้านล่าง
  tft.fillRoundRect(10, 198, 90, 34, 6, 0xD800);
  tft.setTextColor(TFT_WHITE);
  tft.drawString("ล้าง", 55, 215, 2);

  tft.fillRoundRect(220, 198, 90, 34, 6, 0x052A);
  tft.drawString("ยืนยัน", 265, 215, 2);
}

// --- ตรวจสอบและดึงข้อมูลจาก Backend ---
void fetchCashierStatus() {
  if (WiFi.status() != WL_CONNECTED) return;

  HTTPClient http;
  String url = String(BACKEND_HOST) + "/api/v1/cashier-feed/status/" + String(activeStation);
  http.begin(url);
  http.setTimeout(1500);

  int httpCode = http.GET();
  if (httpCode == 200) {
    String payload = http.getString();
    DynamicJsonDocument doc(1024);
    deserializeJson(doc, payload);

    float newTotal = doc["total"] | 0.0;
    float newRec = doc["received"] | 0.0;
    float newChg = doc["change"] | 0.0;
    String newPayType = doc["paymentType"] | "NONE";
    String newCust = doc["customerName"] | "-";
    String newQr = doc["qrPayload"] | "";
    bool sigReq = doc["signatureRequired"] | false;

    // ถ้ามีการเปลี่ยนแปลงยอดเงิน หรือเปลี่ยนวิธีชำระเงิน ให้รีเฟรชหน้าจอ
    if (newTotal != totalAmount || newPayType != paymentType || newRec != receivedAmount) {
      totalAmount = newTotal;
      receivedAmount = newRec;
      changeAmount = newChg;
      paymentType = newPayType;
      customerName = newCust;
      serverQrPayload = newQr;
      itemCount = doc["itemCount"] | 0;

      if (sigReq && currentMode != MODE_SIGNATURE) {
        currentMode = MODE_SIGNATURE;
        renderSignaturePad();
      } else if (currentMode == MODE_MONITOR_M1 || currentMode == MODE_MONITOR_M2) {
        renderMonitorScreen();
      }
    }
  }
  http.end();
}

// --- Setup ---
void setup() {
  Serial.begin(115200);

  // เริ่มต้นหน้าจอ TFT
  tft.init();
  tft.setRotation(1); // แนวนอน 320x240
  tft.fillScreen(TFT_BLACK);

  // เริ่มต้น Touch Screen
  mySpi.begin(XPT2046_CLK, XPT2046_MISO, XPT2046_MOSI, XPT2046_CS);
  ts.begin(mySpi);
  ts.setRotation(1);

  // ข้อความเชื่อมต่อ
  tft.setTextColor(TFT_WHITE);
  tft.drawString("Connecting Wi-Fi...", 100, 110, 2);

  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  int retry = 0;
  while (WiFi.status() != WL_CONNECTED && retry < 20) {
    delay(300);
    Serial.print(".");
    retry++;
  }

  renderMonitorScreen();
}

// --- Loop ---
void loop() {
  // ตรวจจับการแตะหน้าจอสัมผัส
  if (ts.touched()) {
    TS_Point p = ts.getPoint();
    // แปลงพิกัด Touch เป็นพิกัดหน้าจอ (320x240)
    int tx = map(p.x, 200, 3700, 0, 320);
    int ty = map(p.y, 240, 3800, 0, 240);

    // 1. ตรวจจับการแตะ Navigation Bar ด้านบน (Y < 34)
    if (ty < 34) {
      if (tx < 100) {
        currentMode = MODE_MONITOR_M1;
        activeStation = 1;
        renderMonitorScreen();
      } else if (tx < 200) {
        currentMode = MODE_MONITOR_M2;
        activeStation = 2;
        renderMonitorScreen();
      } else {
        currentMode = MODE_QUICK_QR_INPUT;
        quickAmountStr = "";
        quickAmount = 0.0;
        renderQuickQrNumpad();
      }
      delay(250);
    }
    // 2. จัดการแตะในโหมด Quick QR Numpad
    else if (currentMode == MODE_QUICK_QR_INPUT) {
      // ตรวจจับปุ่ม Preset (20, 35, 45, 50, 100)
      if (ty >= 78 && ty <= 104) {
        int idx = (tx - 8) / 62;
        int presets[] = {20, 35, 45, 50, 100};
        if (idx >= 0 && idx < 5) {
          quickAmount = presets[idx];
          quickAmountStr = String(presets[idx]);
          currentMode = MODE_QUICK_QR_SHOW;
          renderQuickQrShow();
          delay(300);
        }
      }
      // ตรวจจับปุ่ม Numpad
      else if (ty >= 108 && ty <= 232) {
        int col = (tx - 8) / 103;
        int row = (ty - 108) / 31;
        if (col >= 0 && col < 3 && row >= 0 && row < 4) {
          const char* keys[4][3] = {
            {"1", "2", "3"},
            {"4", "5", "6"},
            {"7", "8", "9"},
            {"C", "0", "OK"}
          };
          String k = keys[row][col];
          if (k == "C") {
            quickAmountStr = "";
          } else if (k == "OK") {
            quickAmount = quickAmountStr.toFloat();
            if (quickAmount > 0) {
              currentMode = MODE_QUICK_QR_SHOW;
              renderQuickQrShow();
            }
          } else {
            if (quickAmountStr.length() < 7) {
              quickAmountStr += k;
            }
          }
          if (currentMode == MODE_QUICK_QR_INPUT) renderQuickQrNumpad();
          delay(200);
        }
      }
    }
    // 3. จัดการแตะปิดหน้า Quick QR Show
    else if (currentMode == MODE_QUICK_QR_SHOW) {
      if (tx >= 165 && ty >= 175) {
        currentMode = MODE_MONITOR_M1;
        renderMonitorScreen();
        delay(250);
      }
    }
    // 4. วาดลายเส้นในโหมด Signature
    else if (currentMode == MODE_SIGNATURE) {
      if (tx >= 10 && tx <= 100 && ty >= 198) {
        renderSignaturePad(); // กดล้างลายเซ็น
        delay(200);
      } else if (tx >= 220 && tx <= 310 && ty >= 198) {
        currentMode = (activeStation == 1) ? MODE_MONITOR_M1 : MODE_MONITOR_M2;
        renderMonitorScreen(); // กดยืนยันลายเซ็น
        delay(250);
      } else if (ty > 58 && ty < 195) {
        tft.fillCircle(tx, ty, 2, TFT_BLACK); // ปลายปากกาสไตลัสขีดเขียน
      }
    }
  }

  // ดึงข้อมูลแคชเชียร์สตรีมเมื่ออยู่ในโหมด Monitor
  if (currentMode == MODE_MONITOR_M1 || currentMode == MODE_MONITOR_M2) {
    if (millis() - lastPollTime > POLL_INTERVAL) {
      lastPollTime = millis();
      fetchCashierStatus();
    }
  }

  delay(20);
}
