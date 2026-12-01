/* ==============================================================================
   ESP32-2432S028R (CYD 2.8" HW-458) — Compact POS Companion v2
   Landscape Edition (320x240) — Dedicated Station: M1 (Cashier)
   Features:
   1. QR PromptPay Generator:
      - หน้าแรก Standby แสดง Static QR (062-238-8730) สแกนจ่ายใส่ยอดเองได้ทันที
      - ปุ่มใหญ่ [ SET AMOUNT ] แตะเพื่อเปิด Numpad ล็อคยอดชำระ
      - หน้า QR ล็อคยอด แสดง QR พร้อมยอดเงินชัดเจน พร้อมปุ่มเสร็จสิ้น/กลับหน้าหลัก
      - โหมดประหยัดพลังงาน: ดับหน้าจออัตโนมัติเมื่อไม่ได้ใช้งาน 2 นาที (แตะเพื่อปลุกจอ)
   2. Digital Signature Pad (Auto-Popup):
      - ดักฟังบิลเงินเชื่อจาก POS Machine 1 (Cashier) ผ่าน API /cashier-feed/status/1
      - หน้าต่างเซ็นชื่อแนวนอนกว้าง 320x150 พิกเซล พร้อมเส้นประไกด์
      - ส่ง Base64 BMP 1-bit กลับเข้า POS ที่ /cashier-feed/signature (machineId: 1)
   ============================================================================== */

#include <WiFi.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>
#include <Preferences.h>
#include <TFT_eSPI.h>
#include <XPT2046_Touchscreen.h>
#include "qrcode.h"

// --- Configuration ---
const char* WIFI_SSID     = "Kankanda_2.4G";
const char* WIFI_PASSWORD = "0318066064";
const char* BACKEND_HOST  = "http://192.168.1.202:8080";
const String STORE_PROMPTPAY = "0622388730";
int activeStation = 1; // Default M1 (Cashier), persisted via Preferences (tap station card to toggle M1/M2)

// --- Hardware Pins (CYD 2.8" HW-458) ---
#define XPT2046_MOSI  32
#define XPT2046_MISO  39
#define XPT2046_CLK   25
#define XPT2046_CS    33
#define TFT_BL_PIN    21
#define BUZZER_PIN    26
#define AUDIO_PWM_RES  8

// --- Display & Touch Config (Landscape 320x240) ---
const int SCR_W = 320;
const int SCR_H = 240;

// Landscape Calibrated Touch Constants (Rotation = 1)
#define LAND_CAL_RX_TOP     384   // rawX at screenX=0   (ซ้ายสุด)
#define LAND_CAL_RX_BOTTOM 3675   // rawX at screenX=320 (ขวาสุด)
#define LAND_CAL_RY_LEFT    597   // rawY at screenY=0   (บนสุด)
#define LAND_CAL_RY_RIGHT  3656   // rawY at screenY=240 (ล่างสุด)

SPIClass myTouchSpi(VSPI);
XPT2046_Touchscreen ts(XPT2046_CS);
TFT_eSPI tft = TFT_eSPI();
Preferences prefs;

// --- Terminal Modes ---
enum TerminalMode {
  MODE_STANDBY,       // หน้าหลัก Static PromptPay QR + ปุ่มใส่ยอดเงิน + สถานะ M2
  MODE_QR_INPUT,      // Numpad ใส่ยอดเงิน
  MODE_QR_SHOW,       // แสดง QR Code PromptPay ล็อคยอด
  MODE_SIGNATURE      // หน้าจอเซ็นชื่อดิจิทัล (Auto-popup จาก POS Machine 2)
};
TerminalMode currentMode = MODE_STANDBY;

// --- Power Management / Screen Off ---
unsigned long lastActivityTime = 0;
const unsigned long SCREEN_OFF_TIMEOUT = 120000; // ดับจอหลังไม่มีการใช้งาน 2 นาที (120 วิ)
bool isScreenOff = false;

// --- Quick QR State ---
String quickAmountStr = "";
float  quickAmount    = 0.0;

// --- POS Data & Signature State ---
float totalAmount   = 0.0;
String customerName = "-";
bool lastSigReqState = false;
unsigned long signStartTime = 0;
unsigned long lastPollTime = 0;
unsigned long lastWifiRetryTime = 0;
const unsigned long POLL_INTERVAL = 2000;
const unsigned long WIFI_RETRY_INTERVAL = 15000;

// --- 1-bit Monochrome BMP Buffer for Landscape (320x150) ---
#define SIG_BMP_W 320
#define SIG_BMP_H 150
#define SIG_ROW_BYTES 40               // 320 bits / 8 = 40 bytes (divisible by 4, no pad needed)
#define SIG_DATA_SIZE (SIG_BMP_H * SIG_ROW_BYTES) // 150 * 40 = 6000 bytes
#define SIG_BMP_TOTAL_SIZE (62 + SIG_DATA_SIZE)   // 6062 bytes

uint8_t sigBitmap[SIG_DATA_SIZE];
int sigPrevX = -1;
int sigPrevY = -1;
int sigPrevBmpX = -1;
int sigPrevBmpY = -1;
int sigPixelCount = 0;

String wifiIp = "Connecting...";

// --- Forward Declarations ---
void renderStandbyScreen();
void renderQrInputScreen();
void renderQrShowScreen();
void renderSignaturePad();
void renderSignatureFrame();
void redrawSignatureFromBitmap();
void fetchPosStatus();
void sendSignatureToPOS();
void drawQrCode(String payload, int x0, int y0, int scale);
String generatePromptPayPayload(String target, float amount);
bool readTouch(int &sx, int &sy);
void setBacklight(bool on);
void wakeScreen();

// ===== Audio Feedback Helper (LEDC PWM -> SC8002B on GPIO 26) =====
void playBeep(int freq, int durationMs) {
  ledcAttach(BUZZER_PIN, freq, AUDIO_PWM_RES);
  ledcWrite(BUZZER_PIN, 128);
  delay(durationMs);
  ledcWrite(BUZZER_PIN, 0);
  ledcDetach(BUZZER_PIN);
  pinMode(BUZZER_PIN, OUTPUT);
  digitalWrite(BUZZER_PIN, LOW);
}
void beepTap()     { playBeep(2200, 25); }
void beepAlert()   { playBeep(1200, 70); }
void beepSuccess() { playBeep(1800, 70); delay(45); playBeep(2600, 100); }

// ===== Power / Backlight Control =====
void setBacklight(bool on) {
  if (!on) {
    pinMode(TFT_BL_PIN, OUTPUT);
    digitalWrite(TFT_BL_PIN, LOW); // ดับไฟ Backlight สนิท
    tft.writecommand(0x28);        // ILI9341 DISPOFF
  } else {
    tft.writecommand(0x29);        // ILI9341 DISPON
    pinMode(TFT_BL_PIN, OUTPUT);
    digitalWrite(TFT_BL_PIN, HIGH);// เปิดไฟ Backlight 100%
  }
}

void wakeScreen() {
  lastActivityTime = millis();
  if (isScreenOff) {
    isScreenOff = false;
    setBacklight(true);
  }
}

// ===== Touch Reading (Landscape Rotation = 1) =====
bool readTouch(int &sx, int &sy) {
  if (!ts.touched()) return false;
  TS_Point p = ts.getPoint();
  if (p.z < 250) return false;

  // Landscape rotation=1: rawX -> screenX, rawY -> screenY
  sx = map(p.x, LAND_CAL_RX_TOP,  LAND_CAL_RX_BOTTOM, 0, SCR_W);
  sy = map(p.y, LAND_CAL_RY_LEFT, LAND_CAL_RY_RIGHT,  0, SCR_H);

  sx = constrain(sx, 0, SCR_W - 1);
  sy = constrain(sy, 0, SCR_H - 1);
  return true;
}

// ===== PromptPay Payload Generator (EMVCo) =====
uint16_t crc16(const char* data, int len) {
  uint16_t crc = 0xFFFF;
  for (int i = 0; i < len; i++) {
    crc ^= (uint16_t)data[i] << 8;
    for (int j = 0; j < 8; j++)
      crc = (crc & 0x8000) ? (crc << 1) ^ 0x1021 : crc << 1;
  }
  return crc;
}

String generatePromptPayPayload(String target, float amount) {
  String t = target; t.replace("-",""); t.trim();
  String tag = (t.length()==10 && t.startsWith("0")) ? "01130066"+t.substring(1)
             : (t.length()==13) ? "0213"+t : "01130066"+t;
  String mi = "0016A000000677010111" + tag;
  char buf[8]; sprintf(buf, "%02d", (int)mi.length());
  String tag29 = "29" + String(buf) + mi;
  String pAmt = "";
  if (amount > 0.001) {
    char ab[16]; sprintf(ab, "%.2f", amount);
    String as2 = String(ab);
    sprintf(buf, "%02d", (int)as2.length());
    pAmt = "54" + String(buf) + as2;
  }
  String raw = "000201010212" + tag29 + "5303764" + pAmt + "5802TH6304";
  char hex[5]; sprintf(hex, "%04X", crc16(raw.c_str(), raw.length()));
  return raw + String(hex);
}

// ===== QR Code Drawer =====
void drawQrCode(String payload, int x0, int y0, int scale) {
  QRCode qr;
  uint8_t buf[qrcode_getBufferSize(5)];
  qrcode_initText(&qr, buf, 5, 1, payload.c_str());

  tft.fillRect(x0 - 4, y0 - 4, qr.size * scale + 8, qr.size * scale + 8, TFT_WHITE);
  for (uint8_t r = 0; r < qr.size; r++) {
    for (uint8_t c = 0; c < qr.size; c++) {
      tft.fillRect(x0 + c * scale, y0 + r * scale, scale, scale,
                   qrcode_getModule(&qr, c, r) ? TFT_BLACK : TFT_WHITE);
    }
  }
}

// ===== Bitmap & Base64 Helpers =====
void clearSignatureBitmap() {
  memset(sigBitmap, 0x00, sizeof(sigBitmap));
  sigPrevX = -1;
  sigPrevY = -1;
  sigPrevBmpX = -1;
  sigPrevBmpY = -1;
  sigPixelCount = 0;
}

void markSignaturePixel(int x, int y) {
  for (int dy = 0; dy <= 1; dy++) {
    for (int dx = 0; dx <= 1; dx++) {
      int px = x + dx;
      int py = y + dy;
      if (px >= 0 && px < SIG_BMP_W && py >= 0 && py < SIG_BMP_H) {
        int row = (SIG_BMP_H - 1) - py; // Bottom-to-top BMP raster
        int byteIdx = row * SIG_ROW_BYTES + (px / 8);
        sigBitmap[byteIdx] |= (0x80 >> (px % 8));
        sigPixelCount++;
      }
    }
  }
}

void drawBmpLine(int x0, int y0, int x1, int y1) {
  int dx = abs(x1 - x0), sx = x0 < x1 ? 1 : -1;
  int dy = -abs(y1 - y0), sy = y0 < y1 ? 1 : -1;
  int err = dx + dy, e2;
  while (true) {
    markSignaturePixel(x0, y0);
    if (x0 == x1 && y0 == y1) break;
    e2 = 2 * err;
    if (e2 >= dy) { err += dy; x0 += sx; }
    if (e2 <= dx) { err += dx; y0 += sy; }
  }
}

String encodeBase64(const uint8_t* data, size_t length) {
  static const char b64_table[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  String out;
  out.reserve(((length + 2) / 3) * 4);
  for (size_t i = 0; i < length; i += 3) {
    uint32_t b = (data[i] << 16);
    if (i + 1 < length) b |= (data[i + 1] << 8);
    if (i + 2 < length) b |= data[i + 2];
    out += b64_table[(b >> 18) & 0x3F];
    out += b64_table[(b >> 12) & 0x3F];
    out += (i + 1 < length) ? b64_table[(b >> 6) & 0x3F] : '=';
    out += (i + 2 < length) ? b64_table[b & 0x3F] : '=';
  }
  return out;
}

String buildBmpBase64() {
  uint8_t header[62];
  memset(header, 0, 62);

  header[0] = 0x42; header[1] = 0x4D; // "BM"
  uint32_t totalSize = SIG_BMP_TOTAL_SIZE;
  memcpy(&header[2], &totalSize, 4);
  uint32_t offset = 62;
  memcpy(&header[10], &offset, 4);

  uint32_t biSize = 40;
  memcpy(&header[14], &biSize, 4);
  int32_t w = SIG_BMP_W;
  memcpy(&header[18], &w, 4);
  int32_t h = SIG_BMP_H;
  memcpy(&header[22], &h, 4);
  uint16_t planes = 1;
  memcpy(&header[26], &planes, 2);
  uint16_t bitCount = 1;
  memcpy(&header[28], &bitCount, 2);
  uint32_t dataSize = SIG_DATA_SIZE;
  memcpy(&header[34], &dataSize, 4);
  int32_t ppm = 2835;
  memcpy(&header[38], &ppm, 4);
  memcpy(&header[42], &ppm, 4);
  uint32_t clrUsed = 2;
  memcpy(&header[46], &clrUsed, 4);

  header[54] = 0xFF; header[55] = 0xFF; header[56] = 0xFF; header[57] = 0x00;
  header[58] = 0x00; header[59] = 0x00; header[60] = 0x00; header[61] = 0x00;

  uint8_t* fullBmp = (uint8_t*)malloc(SIG_BMP_TOTAL_SIZE);
  if (!fullBmp) return "";
  memcpy(fullBmp, header, 62);
  memcpy(fullBmp + 62, sigBitmap, SIG_DATA_SIZE);

  String b64 = encodeBase64(fullBmp, SIG_BMP_TOTAL_SIZE);
  free(fullBmp);
  return "data:image/bmp;base64," + b64;
}

// ==============================================================================
// 1. Screen: STANDBY (Landscape 320x240 — Static PromptPay QR + M2 Info)
// ==============================================================================
void renderStandbyScreen() {
  tft.fillScreen(0x0841); // Dark navy background

  // ── Left Side: Static PromptPay QR Box ──
  tft.fillRoundRect(8, 8, 134, 224, 6, 0x10A2);
  tft.setTextColor(TFT_YELLOW); tft.setTextDatum(MC_DATUM);
  tft.drawString("PROMPTPAY", 75, 20, 2);

  // Static QR Code (Scale 3 = 111px)
  String staticPayload = generatePromptPayPayload(STORE_PROMPTPAY, 0.0);
  tft.fillRoundRect(12, 34, 126, 126, 6, TFT_WHITE);
  drawQrCode(staticPayload, 20, 42, 3);

  // PromptPay Guidance
  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(TFT_WHITE);
  tft.drawString("062-238-8730", 75, 172, 2);
  tft.setTextColor(0x07FF);
  tft.drawString("SCAN TO PAY", 75, 192, 1);
  tft.setTextColor(0xBDF7);
  tft.drawString("(INPUT AMOUNT)", 75, 208, 1);

  // ── Right Side: Top Action Button [ SET AMOUNT ] ──
  tft.fillRoundRect(148, 8, 164, 108, 8, 0x0460); // Forest Green
  tft.drawRoundRect(148, 8, 164, 108, 8, TFT_WHITE);
  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(TFT_WHITE);
  tft.drawString("[ SET AMOUNT ]", 230, 40, 2);
  tft.setTextColor(TFT_YELLOW);
  tft.drawString("ระบุยอดเงินล็อค QR", 230, 64, 1);
  tft.setTextColor(0x07FF);
  tft.drawString("(TAP TO SPECIFY)", 230, 86, 1);

  // ── Right Side: Bottom Status Card (Station M1/M2 info — Tap to toggle) ──
  tft.fillRoundRect(148, 122, 164, 110, 6, 0x18C3);
  tft.drawRoundRect(148, 122, 164, 110, 6, 0x39E7);
  tft.setTextDatum(ML_DATUM);
  tft.setTextColor(TFT_CYAN);
  String stationLabel = (activeStation == 1) ? "Station: M1 (Cashier)" : "Station: M2 (Office)";
  tft.drawString(stationLabel, 156, 140, 2);

  tft.setTextColor(TFT_GREEN);
  tft.drawString("Status: Standby", 156, 162, 2);

  uint16_t wCol = (WiFi.status() == WL_CONNECTED) ? TFT_GREEN : TFT_RED;
  tft.fillCircle(302, 140, 4, wCol);

  tft.setTextColor(0xBDF7);
  tft.drawString("IP: " + wifiIp, 156, 184, 1);
  tft.drawString("WiFi: " + String(WIFI_SSID), 156, 200, 1);
  tft.setTextColor(TFT_YELLOW);
  tft.drawString("[Tap card: Switch M1/M2]", 156, 218, 1);
}

// ==============================================================================
// 2. Screen: QR INPUT (Landscape 320x240 — Numpad & Quick Presets)
// ==============================================================================
void renderQrInputScreen() {
  tft.fillScreen(0x0841);

  // ── Left Side: Amount Display & Controls ──
  // Back button
  tft.fillRoundRect(6, 6, 116, 32, 4, 0x52AA);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("< CANCEL", 64, 22, 2);

  // Display Box
  tft.fillRoundRect(6, 44, 116, 42, 4, TFT_BLACK);
  tft.drawRoundRect(6, 44, 116, 42, 4, 0x4A69);
  tft.setTextColor(0x07E0); tft.setTextDatum(MR_DATUM);
  String dispAmt = (quickAmountStr.length() > 0) ? quickAmountStr : "0.00";
  tft.drawString(dispAmt, 116, 65, 4);

  // Quick Preset Chips (20, 50, 100, 500)
  tft.fillRoundRect(6, 92, 55, 30, 4, 0x2124);
  tft.setTextColor(0x07FF); tft.setTextDatum(MC_DATUM);
  tft.drawString("20", 33, 107, 2);

  tft.fillRoundRect(67, 92, 55, 30, 4, 0x2124);
  tft.setTextColor(0x07FF); tft.setTextDatum(MC_DATUM);
  tft.drawString("50", 94, 107, 2);

  tft.fillRoundRect(6, 128, 55, 30, 4, 0x2124);
  tft.setTextColor(0x07FF); tft.setTextDatum(MC_DATUM);
  tft.drawString("100", 33, 143, 2);

  tft.fillRoundRect(67, 128, 55, 30, 4, 0x2124);
  tft.setTextColor(0x07FF); tft.setTextDatum(MC_DATUM);
  tft.drawString("500", 94, 143, 2);

  // Guidance subtext
  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(0xBDF7);
  tft.drawString("Enter Amount", 64, 185, 2);
  tft.drawString("Press OK to Lock", 64, 210, 1);

  // ── Right Side: 3x4 Numpad (Large touch keys) ──
  const char* keys[4][3] = {
    {"1", "2", "3"},
    {"4", "5", "6"},
    {"7", "8", "9"},
    {"DEL", "0", "OK"}
  };

  int startX = 128;
  int colW = 59;
  int startY = 6;
  int rowH = 54;

  for (int r = 0; r < 4; r++) {
    for (int c = 0; c < 3; c++) {
      int kx = startX + c * (colW + 4);
      int ky = startY + r * (rowH + 4);

      uint16_t col = 0x3186; // Standard key
      if (r == 3 && c == 0) col = 0xA800; // DEL red
      if (r == 3 && c == 2) col = 0x0460; // OK green

      tft.fillRoundRect(kx, ky, colW, rowH, 6, col);
      tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
      tft.drawString(keys[r][c], kx + colW / 2, ky + rowH / 2, 4);
    }
  }
}

void handleNumpadTouch(int tx, int ty) {
  // Check Cancel Button
  if (tx >= 6 && tx <= 122 && ty >= 6 && ty <= 38) {
    quickAmountStr = "";
    quickAmount = 0.0;
    currentMode = MODE_STANDBY;
    renderStandbyScreen();
    delay(200);
    return;
  }

  // Check Quick Presets (Y=92..158)
  if (tx >= 6 && tx <= 122 && ty >= 92 && ty <= 158) {
    int val = 0;
    if (ty <= 122) {
      val = (tx < 64) ? 20 : 50;
    } else {
      val = (tx < 64) ? 100 : 500;
    }
    quickAmount = val;
    quickAmountStr = String(val);
    currentMode = MODE_QR_SHOW;
    renderQrShowScreen();
    delay(250);
    return;
  }

  // Check Numpad (X >= 128, Y >= 6)
  int startX = 128;
  int colW = 59;
  int startY = 6;
  int rowH = 54;

  if (tx >= startX && tx <= 314 && ty >= startY && ty <= 236) {
    int col = (tx - startX) / (colW + 4);
    int row = (ty - startY) / (rowH + 4);
    if (col >= 0 && col < 3 && row >= 0 && row < 4) {
      const char* keys[4][3] = {
        {"1", "2", "3"},
        {"4", "5", "6"},
        {"7", "8", "9"},
        {"DEL", "0", "OK"}
      };
      String k = keys[row][col];
      if (k == "DEL") {
        if (quickAmountStr.length() > 0) {
          quickAmountStr.remove(quickAmountStr.length() - 1);
        }
      } else if (k == "OK") {
        quickAmount = quickAmountStr.toFloat();
        if (quickAmount > 0.001) {
          currentMode = MODE_QR_SHOW;
          renderQrShowScreen();
          delay(250);
          return;
        }
      } else {
        if (quickAmountStr.length() < 7) {
          quickAmountStr += k;
        }
      }

      renderQrInputScreen();
      delay(180);
    }
  }
}

// ==============================================================================
// 3. Screen: QR SHOW (Landscape 320x240 — Locked PromptPay QR)
// ==============================================================================
void renderQrShowScreen() {
  tft.fillScreen(0x0841);

  String payload = generatePromptPayPayload(STORE_PROMPTPAY, quickAmount);

  // ── Left Side: Locked QR Display ──
  tft.fillRoundRect(8, 8, 140, 224, 6, TFT_WHITE);
  drawQrCode(payload, 22, 18, 3); // QR 111px centered inside white box

  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(TFT_BLACK);
  tft.drawString("062-238-8730", 78, 150, 2);
  tft.setTextColor(0x001F);
  tft.drawString("S.MART THA KHAM", 78, 172, 2);
  tft.setTextColor(0x0460);
  tft.drawString("PROMPTPAY (LOCKED)", 78, 196, 1);
  tft.drawString("SCAN VIA MOBILE APP", 78, 212, 1);

  // ── Right Side: Amount & Done Action ──
  // Header
  tft.fillRoundRect(156, 8, 156, 26, 4, 0x10A2);
  tft.setTextColor(0x07FF); tft.setTextDatum(MC_DATUM);
  tft.drawString("PROMPTPAY PAYMENT", 234, 21, 2);

  // Amount Box
  tft.fillRoundRect(156, 38, 156, 56, 6, 0x0210);
  tft.drawRoundRect(156, 38, 156, 56, 6, 0x07E0);
  tft.setTextColor(TFT_YELLOW); tft.setTextDatum(TL_DATUM);
  tft.drawString("TOTAL:", 164, 42, 1);
  tft.setTextColor(0x07E0); tft.setTextDatum(MR_DATUM);
  tft.drawString("B " + String(quickAmount, 2), 304, 68, 4);

  // Big Done / New Transaction Button
  tft.fillRoundRect(156, 102, 156, 64, 6, 0x0460); // Forest Green
  tft.drawRoundRect(156, 102, 156, 64, 6, TFT_WHITE);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("[ DONE / NEW ]", 234, 126, 2);
  tft.setTextColor(TFT_YELLOW);
  tft.drawString("(TAP WHEN FINISHED)", 234, 148, 1);

  // Secondary Return Button
  tft.fillRoundRect(156, 174, 156, 44, 4, 0x52AA);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("< BACK TO HOME", 234, 196, 2);
}

// ==============================================================================
// 4. Screen: SIGNATURE PAD (Landscape 320x240 — Auto-Popup for Credit Bills)
// ==============================================================================
void renderSignatureFrame() {
  tft.fillScreen(TFT_WHITE);

  // Top header bar (Blue banner)
  tft.fillRect(0, 0, SCR_W, 36, 0x10A2);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(ML_DATUM);
  tft.drawString("Sign: " + customerName, 8, 18, 2);
  tft.setTextColor(TFT_YELLOW); tft.setTextDatum(MR_DATUM);
  tft.drawString("Total: B " + String(totalAmount, 2), SCR_W - 8, 18, 2);

  // Canvas drawing guide (dashed line at Y=150)
  for (int x = 16; x < SCR_W - 16; x += 8) {
    tft.drawFastHLine(x, 150, 4, 0xC618);
  }
  tft.setTextColor(0xDEDB); tft.setTextDatum(MC_DATUM);
  tft.drawString("Please sign above the line / กรุณาเซ็นชื่อเหนือเส้น", SCR_W / 2, 168, 1);

  // Bottom action bar (Dark container)
  tft.fillRect(0, 192, SCR_W, 48, 0x10A2);

  // Clear Button (Left)
  tft.fillRoundRect(8, 196, 148, 38, 6, 0xA800); // Red
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("CLEAR (ล้าง)", 82, 215, 2);

  // Confirm Button (Right)
  tft.fillRoundRect(164, 196, 148, 38, 6, 0x052A); // Green
  tft.drawString("CONFIRM (ตกลง)", 238, 215, 2);
}

void renderSignaturePad() {
  clearSignatureBitmap();
  signStartTime = millis();
  renderSignatureFrame();
}

void redrawSignatureFromBitmap() {
  renderSignatureFrame();
  for (int by = 0; by < SIG_BMP_H; by++) {
    int row = (SIG_BMP_H - 1) - by;
    int sy = map(by, 0, SIG_BMP_H - 1, 38, 191);
    for (int bx = 0; bx < SIG_BMP_W; bx++) {
      int byteIdx = row * SIG_ROW_BYTES + (bx / 8);
      if (sigBitmap[byteIdx] & (0x80 >> (bx % 8))) {
        tft.drawPixel(bx, sy, TFT_BLACK);
      }
    }
  }
  signStartTime = millis();
}

void sendSignatureToPOS() {
  // Guard: do not submit a blank white BMP if customer has not signed yet
  if (sigPixelCount < 12) {
    beepAlert();
    tft.fillRect(30, SCR_H / 2 - 25, SCR_W - 60, 50, 0xA800);
    tft.drawRect(30, SCR_H / 2 - 25, SCR_W - 60, 50, TFT_YELLOW);
    tft.setTextDatum(MC_DATUM);
    tft.setTextColor(TFT_WHITE);
    tft.drawString("PLEASE SIGN FIRST!", SCR_W / 2, SCR_H / 2, 2);
    delay(650);
    renderSignaturePad();
    return;
  }

  if (WiFi.status() != WL_CONNECTED) {
    beepAlert();
    tft.fillRect(20, SCR_H / 2 - 25, SCR_W - 40, 50, 0xA800);
    tft.drawRect(20, SCR_H / 2 - 25, SCR_W - 40, 50, TFT_YELLOW);
    tft.setTextDatum(MC_DATUM);
    tft.setTextColor(TFT_WHITE);
    tft.drawString("WIFI OFFLINE - TAP CONFIRM", SCR_W / 2, SCR_H / 2, 2);
    delay(850);
    redrawSignatureFromBitmap();
    return;
  }

  tft.fillRect(30, SCR_H / 2 - 25, SCR_W - 60, 50, TFT_BLACK);
  tft.drawRect(30, SCR_H / 2 - 25, SCR_W - 60, 50, TFT_YELLOW);
  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(TFT_YELLOW);
  tft.drawString("SENDING SIGNATURE...", SCR_W / 2, SCR_H / 2, 2);

  String b64 = buildBmpBase64();
  if (b64.length() == 0) {
    beepAlert();
    redrawSignatureFromBitmap();
    return;
  }

  HTTPClient http;
  http.begin(String(BACKEND_HOST) + "/api/v1/cashier-feed/signature");
  http.addHeader("Content-Type", "application/json");
  http.setTimeout(4000);

  DynamicJsonDocument doc(10240);
  doc["signature"] = b64;
  doc["machineId"] = activeStation;
  doc["customerName"] = customerName;
  String reqBody;
  serializeJson(doc, reqBody);

  int code = http.POST(reqBody);
  http.end();
  Serial.printf("[SIGN] M%d -> HTTP %d (pixels=%d)\n", activeStation, code, sigPixelCount);

  if (code >= 200 && code < 300) {
    beepSuccess();
    tft.fillRect(30, SCR_H / 2 - 25, SCR_W - 60, 50, 0x0460);
    tft.drawRect(30, SCR_H / 2 - 25, SCR_W - 60, 50, TFT_WHITE);
    tft.setTextDatum(MC_DATUM);
    tft.setTextColor(TFT_WHITE);
    tft.drawString("SIGNATURE SAVED!", SCR_W / 2, SCR_H / 2, 2);
    delay(450);

    lastSigReqState = false;
    clearSignatureBitmap();
    currentMode = MODE_STANDBY;
    renderStandbyScreen();
  } else {
    beepAlert();
    tft.fillRect(16, SCR_H / 2 - 25, SCR_W - 32, 50, 0xA800);
    tft.drawRect(16, SCR_H / 2 - 25, SCR_W - 32, 50, TFT_YELLOW);
    tft.setTextDatum(MC_DATUM);
    tft.setTextColor(TFT_WHITE);
    tft.drawString("SEND FAILED - TAP CONFIRM", SCR_W / 2, SCR_H / 2, 2);
    delay(900);
    redrawSignatureFromBitmap();
  }
}

// ==============================================================================
// 5. Backend Status Polling (Auto-popup Signature Pad)
// ==============================================================================
void fetchPosStatus() {
  if (WiFi.status() != WL_CONNECTED) return;

  HTTPClient http;
  String url = String(BACKEND_HOST) + "/api/v1/cashier-feed/status/" + String(activeStation);
  http.begin(url);
  http.setTimeout(1500);
  int code = http.GET();

  if (code == 200) {
    String body = http.getString();

    // Filter only needed fields so 8KB signatureBase64 in status payload never overflows doc(512)
    StaticJsonDocument<128> filter;
    filter["status"] = true;
    filter["signatureRequired"] = true;
    filter["total"] = true;
    filter["customerName"] = true;

    DynamicJsonDocument doc(512);
    DeserializationError err = deserializeJson(doc, body, DeserializationOption::Filter(filter));
    if (!err) {
      String nStatus = doc["status"] | "";
      bool sigReq = (doc["signatureRequired"] | false) || (nStatus == "SIGNING_REQUIRED");
      float nTotal = doc["total"] | 0.0f;
      String nCust = doc["customerName"] | "-";

      // 🚨 Auto-popup Signature Pad
      if (sigReq) {
        if (!lastSigReqState || currentMode != MODE_SIGNATURE) {
          wakeScreen();
          beepAlert();
          lastSigReqState = true;
          totalAmount = nTotal;
          customerName = nCust;
          currentMode = MODE_SIGNATURE;
          renderSignaturePad();
        }
      } else {
        lastSigReqState = false;
        // If POS cancelled or reset bill while in signature mode -> return to standby
        if (currentMode == MODE_SIGNATURE) {
          clearSignatureBitmap();
          currentMode = MODE_STANDBY;
          renderStandbyScreen();
        }
      }
    }
  }
  http.end();
}

// ==============================================================================
// 6. Arduino Setup & Loop
// ==============================================================================
void setup() {
  Serial.begin(115200);
  delay(200);

  // Load persisted station (default M1 Cashier)
  prefs.begin("cyd_v2", false);
  activeStation = prefs.getInt("station", 1);
  if (activeStation != 1 && activeStation != 2) activeStation = 1;

  Serial.printf("\n[POS-CYD v2] Starting Companion Terminal (Landscape M%d)...\n", activeStation);

  // Backlight setup
  setBacklight(true);

  // TFT Display Setup
  tft.init();
  tft.setRotation(1); // Landscape 320x240
  tft.fillScreen(TFT_BLACK);

  // Touch SPI setup
  myTouchSpi.begin(XPT2046_CLK, XPT2046_MISO, XPT2046_MOSI, XPT2046_CS);
  ts.begin(myTouchSpi);

  // Boot Splash
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("S.Mart POS Companion", SCR_W / 2, SCR_H / 2 - 25, 4);
  tft.setTextColor(TFT_YELLOW);
  String splashStation = (activeStation == 1) ? "Station: M1 (Cashier)" : "Station: M2 (Office)";
  tft.drawString(splashStation, SCR_W / 2, SCR_H / 2 + 5, 2);
  tft.setTextColor(TFT_CYAN);
  tft.drawString("Connecting Wi-Fi...", SCR_W / 2, SCR_H / 2 + 30, 2);

  WiFi.mode(WIFI_STA);
  WiFi.persistent(false);
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  int retries = 0;
  while (WiFi.status() != WL_CONNECTED && retries < 25) {
    delay(300);
    Serial.print(".");
    retries++;
  }

  if (WiFi.status() == WL_CONNECTED) {
    wifiIp = WiFi.localIP().toString();
    Serial.println("\n[WiFi] Connected: " + wifiIp);
  } else {
    wifiIp = "Offline";
    Serial.println("\n[WiFi] Connection Failed!");
  }

  lastActivityTime = millis();
  lastWifiRetryTime = millis();
  renderStandbyScreen();
}

void loop() {
  int tx, ty;
  if (readTouch(tx, ty)) {
    bool wasOff = isScreenOff;
    wakeScreen();
    if (wasOff) {
      // แตะเพื่อปลุกจอครั้งแรก จะไม่กดปุ่มใดๆ ข้างใต้
      delay(250);
      return;
    }

    // ── Mode 1: STANDBY ──
    if (currentMode == MODE_STANDBY) {
      // แตะที่ปุ่ม [ SET AMOUNT ] (X: 148..314, Y: 8..116)
      if (tx >= 148 && ty <= 118) {
        beepTap();
        currentMode = MODE_QR_INPUT;
        quickAmountStr = "";
        quickAmount = 0.0;
        renderQrInputScreen();
        delay(200);
      } else if (tx >= 148 && ty >= 122) {
        // แตะการ์ด Station ด้านล่างขวา -> สลับ M1 <-> M2 และบันทึกลง NVS Flash
        activeStation = (activeStation == 1) ? 2 : 1;
        prefs.putInt("station", activeStation);
        lastSigReqState = false;
        beepTap();
        Serial.printf("[STATION] Switched to M%d\n", activeStation);
        renderStandbyScreen();
        delay(300);
      }
    }
    // ── Mode 2: QR INPUT ──
    else if (currentMode == MODE_QR_INPUT) {
      handleNumpadTouch(tx, ty);
    }
    // ── Mode 3: QR SHOW ──
    else if (currentMode == MODE_QR_SHOW) {
      // แตะปุ่มบนขวา [ DONE / NEW ] หรือ [ BACK TO HOME ] (X >= 156, Y >= 102)
      if (tx >= 156 && ty >= 102) {
        quickAmountStr = "";
        quickAmount = 0.0;
        currentMode = MODE_STANDBY;
        renderStandbyScreen();
        delay(200);
      }
    }
    // ── Mode 4: SIGNATURE ──
    else if (currentMode == MODE_SIGNATURE) {
      if (ty >= 194) {
        // Bottom Action Buttons: CLEAR (Left) or CONFIRM (Right)
        sigPrevX = -1; sigPrevY = -1;
        sigPrevBmpX = -1; sigPrevBmpY = -1;
        if (tx < SCR_W / 2) {
          clearSignatureBitmap();
          renderSignaturePad();
        } else {
          sendSignatureToPOS();
        }
        delay(200);
      } else if (ty >= 38 && ty < 192) {
        // Drawing canvas (Y: 38..192 -> BMP: 0..149)
        int bmpX = constrain(tx, 0, SIG_BMP_W - 1);
        int bmpY = map(constrain(ty, 38, 191), 38, 191, 0, SIG_BMP_H - 1);

        bool newStroke = (sigPrevX < 0);
        if (!newStroke) {
          int dx = tx - sigPrevX, dy = ty - sigPrevY;
          if (dx * dx + dy * dy > 3600) newStroke = true;
        }

        if (!newStroke) {
          tft.drawLine(sigPrevX, sigPrevY, tx, ty, TFT_BLACK);
          tft.drawLine(sigPrevX + 1, sigPrevY, tx + 1, ty, TFT_BLACK);
          tft.drawLine(sigPrevX, sigPrevY + 1, tx, ty + 1, TFT_BLACK);
          drawBmpLine(sigPrevBmpX, sigPrevBmpY, bmpX, bmpY);
        } else {
          tft.fillCircle(tx, ty, 1, TFT_BLACK);
          markSignaturePixel(bmpX, bmpY);
        }

        sigPrevX = tx; sigPrevY = ty;
        sigPrevBmpX = bmpX; sigPrevBmpY = bmpY;
      }
    }
  } else {
    // Finger lifted in signature mode
    if (currentMode == MODE_SIGNATURE) {
      sigPrevX = -1;
      sigPrevY = -1;
      sigPrevBmpX = -1;
      sigPrevBmpY = -1;
    }
  }

  // Periodic Backend Polling (for Signature Pad Auto-Popup)
  if (millis() - lastPollTime > POLL_INTERVAL) {
    lastPollTime = millis();
    if (WiFi.status() == WL_CONNECTED) {
      String newIp = WiFi.localIP().toString();
      if (wifiIp != newIp) {
        wifiIp = newIp;
        if (currentMode == MODE_STANDBY && !isScreenOff) {
          renderStandbyScreen();
        }
      }
      fetchPosStatus();
    } else if (millis() - lastWifiRetryTime > WIFI_RETRY_INTERVAL) {
      lastWifiRetryTime = millis();
      if (wifiIp != "Offline") {
        wifiIp = "Offline";
        if (currentMode == MODE_STANDBY && !isScreenOff) {
          renderStandbyScreen();
        }
      }
      Serial.println("[WiFi] Disconnected — retrying...");
      WiFi.disconnect();
      WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
    }
  }

  // 🛡️ Auto Screen-Off Power Saver (2 นาที เมื่อไม่มีการสัมผัส)
  if (!isScreenOff && (millis() - lastActivityTime > SCREEN_OFF_TIMEOUT)) {
    isScreenOff = true;
    setBacklight(false);
    Serial.println("[POWER] Screen turned OFF after 2 min idle");
    if (currentMode == MODE_QR_INPUT || currentMode == MODE_QR_SHOW) {
      currentMode = MODE_STANDBY;
      quickAmountStr = "";
      quickAmount = 0.0;
      renderStandbyScreen();
    }
  }

  // Auto-timeout for signature screen (60s)
  if (currentMode == MODE_SIGNATURE && millis() - signStartTime > 60000) {
    lastSigReqState = false;
    currentMode = MODE_STANDBY;
    clearSignatureBitmap();
    renderStandbyScreen();
  }

  delay(15);
}
