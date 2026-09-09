/* ==============================================================================
   ESP32-2432S028R (CYD 2.8" HW-458) Hybrid POS Terminal — Portrait Only
   Calibrated Touch · M1/M2 Live Feed · QR PAY · Signature · Settings
   ============================================================================== */

#include <WiFi.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>
#include <Preferences.h>
#include <TFT_eSPI.h>
#include <XPT2046_Touchscreen.h>
#include "qrcode.h"

// --- Wi-Fi & Backend ---
const char* WIFI_SSID     = "Kankanda_2.4G";
const char* WIFI_PASSWORD = "0318066064";
const char* BACKEND_HOST  = "http://192.168.1.202:8080";

String storePromptPay = "0622388730";

// --- Hardware Pins (CYD HW-458) ---
#define XPT2046_MOSI  32
#define XPT2046_MISO  39
#define XPT2046_CLK   25
#define XPT2046_CS    33
#define TFT_BL_PIN    21   // Backlight PWM pin
#define BUZZER_PIN    26   // Onboard speaker / buzzer pin

// Backlight PWM Channel
#define BL_PWM_CHANNEL  0
#define BL_PWM_FREQ  5000
#define BL_PWM_RES      8
#define BL_BRIGHT_FULL 255
#define BL_BRIGHT_DIM    0   // ปิดหน้าจอสนิท 100% (Turn off backlight completely)

SPIClass myTouchSpi(VSPI);
XPT2046_Touchscreen ts(XPT2046_CS);   // polling, no IRQ
TFT_eSPI tft = TFT_eSPI();
Preferences prefs;

// --- Screen (Landscape 320x240 — CYD หมุนแนวนอน) ---
#define SCR_W 320
#define SCR_H 240
#define NAV_H  34

// Touch Calibration Mode flag (ตั้งเป็น true เพื่อทดสอบ 9 จุด จากนั้น Flash ใหม่กลับเป็น false)
#define CAL_MODE false

// --- Calibrated Touch Constants (Landscape 320x240 — จิ้ม 9 จุด 2026-09-09) ---
// Landscape rotation=1: p.x→screenX, p.y→screenY
#define CAL_RX_TOP     384   // rawX at screenX=0   (ซ้ายสุด)
#define CAL_RX_BOTTOM 3675   // rawX at screenX=320 (ขวาสุด)
#define CAL_RY_LEFT    597   // rawY at screenY=0   (บนสุด)
#define CAL_RY_RIGHT  3656   // rawY at screenY=240 (ล่างสุด)

// --- Modes ---
enum TerminalMode {
  MODE_MONITOR_M1,
  MODE_MONITOR_M2,
  MODE_QUICK_QR_INPUT,
  MODE_QUICK_QR_SHOW,
  MODE_SIGNATURE,
  MODE_SETTINGS,
  MODE_WIFI_SCAN,
  MODE_WIFI_KEYBOARD
};
TerminalMode currentMode = MODE_MONITOR_M1;
int activeStation = 1;

// --- Wi-Fi Configuration Storage ---
String currentSsid     = "Kankanda_2.4G";
String currentPassword = "0318066064";
String selectedSsid    = "";
String inputPassword   = "";
int wifiScanCount      = 0;
int wifiPage           = 0;
const int WIFI_PER_PAGE = 5;

// --- Power Management & Backlight Dimming ---
unsigned long lastActivityTime = 0;
const unsigned long DIM_TIMEOUT = 60000; // 1 นาที (60 วินาที)
bool isScreenDimmed = false;

// --- Audio Feedback Helper ---
void playBeep(int freq, int durationMs) {
  tone(BUZZER_PIN, freq, durationMs);
}
void beepTap() { playBeep(2200, 25); }
void beepSuccess() {
  tone(BUZZER_PIN, 1800, 70); delay(80);
  tone(BUZZER_PIN, 2600, 100);
}
void beepAlert() {
  tone(BUZZER_PIN, 1200, 120);
}

void setBacklight(uint8_t brightness) {
  if (brightness == 0) {
    ledcDetach(TFT_BL_PIN);
    pinMode(TFT_BL_PIN, OUTPUT);
    digitalWrite(TFT_BL_PIN, LOW); // ดับไฟ Backlight สนิท 100%
    tft.writecommand(0x28);        // ILI9341 DISPOFF (ปิดการขับผลึก LCD)
  } else {
    tft.writecommand(0x29);        // ILI9341 DISPON (เปิดการขับผลึก LCD)
    ledcDetach(TFT_BL_PIN);
    pinMode(TFT_BL_PIN, OUTPUT);
    digitalWrite(TFT_BL_PIN, HIGH);// เปิดไฟ Backlight สว่างเต็มที่ 100%
  }
}

void wakeScreen() {
  lastActivityTime = millis();
  if (isScreenDimmed) {
    isScreenDimmed = false;
    setBacklight(BL_BRIGHT_FULL);
  }
}

// --- POS Data ---
float totalAmount    = 0.0;
float receivedAmount = 0.0;
float changeAmount   = 0.0;
int   itemCount      = 0;
String paymentType   = "NONE";
String customerName  = "-";
String serverQrPayload = "";

// --- Quick QR ---
String quickAmountStr = "";
float  quickAmount    = 0.0;

// --- Polling ---
unsigned long lastPollTime = 0;
const unsigned long POLL_INTERVAL = 2000;

// --- Signature stroke & Guard tracking ---
int sigPrevX = -1;
int sigPrevY = -1;
bool lastSigReqState = false;      // Edge trigger: เด้งเฉพาะตอนเปลี่ยนจาก false -> true
unsigned long signStartTime = 0;    // นับเวลาหมดอายุ (Auto-timeout)

// --- Signature Bitmap Buffer (240x120 1-bit Monochrome BMP) ---
#define SIG_BMP_W 240
#define SIG_BMP_H 120
#define SIG_ROW_BYTES 32           // ((240 + 31) / 32) * 4
#define SIG_DATA_SIZE (SIG_BMP_H * SIG_ROW_BYTES)
#define SIG_BMP_TOTAL_SIZE (62 + SIG_DATA_SIZE)

uint8_t sigBitmap[SIG_DATA_SIZE];
int sigPrevBmpX = -1;
int sigPrevBmpY = -1;
int sigPixelCount = 0;

void clearSignatureBitmap() {
  memset(sigBitmap, 0x00, sizeof(sigBitmap)); // 0x00 = Palette 0 (White)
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
        sigBitmap[byteIdx] |= (0x80 >> (px % 8)); // Palette 1 (Black)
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

  // BMP Header (14 bytes)
  header[0] = 0x42; // 'B'
  header[1] = 0x4D; // 'M'
  uint32_t totalSize = SIG_BMP_TOTAL_SIZE;
  memcpy(&header[2], &totalSize, 4);
  uint32_t offset = 62;
  memcpy(&header[10], &offset, 4);

  // DIB Header (40 bytes - BITMAPINFOHEADER)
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

  // Palette: Color 0 = White, Color 1 = Black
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

// --- Status display ---
String wifiStatus = "Connecting...";
String lastError  = "";

void renderMonitorScreen();
void renderQuickQrNumpad();
void renderQuickQrShow();
void renderSignaturePad();
void renderSettingsScreen();
void renderWifiScanScreen();
void renderWifiKeyboardScreen();
void renderIdleDashboard();
void drawTopNavbar();
void syncPromptPayFromPOS();
void fetchCashierStatus();
void fetchTickerData();
void sendPaymentConfirmation();
void startWifiScan();
void connectToSavedWifi();

// --- Ticker Data (Gold + Weather + AI Quota) ---
float goldPrice = 0.0;
float weatherTemp = 0.0;
int weatherHumidity = 0;
String weatherEmoji = "☀️";
String weatherLoc = "ท่าข้าม";
unsigned long lastTickerPollTime = 0;
const unsigned long TICKER_INTERVAL = 10000; // 10 วินาที
bool isPaymentConfirmed = false;
  
// ===== 9-Point Touch Calibration Mode (CAL_MODE) =====
// เมื่อ CAL_MODE = true บอร์ดจะแสดง 9 จุด ให้กดแล้วอ่านค่าดิบ p.x/p.y ใน Serial Monitor
// นำค่าที่ได้ไปใส่ใน CAL_RX_TOP, CAL_RX_BOTTOM, CAL_RY_LEFT, CAL_RY_RIGHT แล้ว Flash ใหม่

#if CAL_MODE
// จุดเป้า 9 จุด (col, row) บน grid 3x3 ในหน้าจอ 320x240
struct CalPoint { int screenX; int screenY; int rawX; int rawY; bool done; };
CalPoint calPts[9];
int calIdx = 0;
bool calComplete = false;
int calSampleCount = 0;
long calRawXSum = 0, calRawYSum = 0;

void initCalibrationPoints() {
  int xs[3] = { 20, SCR_W/2, SCR_W - 20 };
  int ys[3] = { 20, SCR_H/2, SCR_H - 20 };
  int idx = 0;
  for (int r = 0; r < 3; r++)
    for (int c = 0; c < 3; c++) {
      calPts[idx] = {xs[c], ys[r], 0, 0, false};
      idx++;
    }
}

void drawCalTarget(int idx) {
  tft.fillScreen(TFT_BLACK);
  int tx = calPts[idx].screenX;
  int ty = calPts[idx].screenY;
  // Draw crosshair
  tft.drawFastHLine(tx - 15, ty, 30, TFT_YELLOW);
  tft.drawFastVLine(tx, ty - 15, 30, TFT_YELLOW);
  tft.fillCircle(tx, ty, 5, TFT_RED);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("LANDSCAPE CAL: " + String(idx + 1) + "/9", SCR_W/2, 12, 2);
  tft.drawString(">>> กด/จิ้ม จุดนี้ <<<", SCR_W/2, SCR_H - 12, 2);
  calSampleCount = 0; calRawXSum = 0; calRawYSum = 0;
}

void runCalibrationMode() {
  if (calComplete) {
    // แสดงผล summary และปริ้นค่าออก Serial
    if (millis() % 2000 < 50) {
      tft.fillScreen(TFT_BLACK);
      tft.setTextColor(TFT_GREEN); tft.setTextDatum(MC_DATUM);
      tft.drawString("CAL COMPLETE!", SCR_W/2, 20, 2);
      tft.setTextColor(TFT_WHITE);
      // คำนวณขอบ
      int minX = 9999, maxX = 0, minY = 9999, maxY = 0;
      for (int i = 0; i < 9; i++) {
        if (calPts[i].rawX < minX) minX = calPts[i].rawX;
        if (calPts[i].rawX > maxX) maxX = calPts[i].rawX;
        if (calPts[i].rawY < minY) minY = calPts[i].rawY;
        if (calPts[i].rawY > maxY) maxY = calPts[i].rawY;
      }
      Serial.printf("[CAL] Done! minX=%d maxX=%d minY=%d maxY=%d\n", minX, maxX, minY, maxY);
      Serial.printf("[CAL] Copy these values to your #define:\n");
      Serial.printf("  CAL_RX_TOP    = %d  (rawX at screenX=0)\n", minX);
      Serial.printf("  CAL_RX_BOTTOM = %d  (rawX at screenX=320)\n", maxX);
      Serial.printf("  CAL_RY_LEFT   = %d  (rawY at screenY=0)\n", minY);
      Serial.printf("  CAL_RY_RIGHT  = %d  (rawY at screenY=240)\n", maxY);
      tft.drawString("RX: " + String(minX) + " ~ " + String(maxX), SCR_W/2, 60, 2);
      tft.drawString("RY: " + String(minY) + " ~ " + String(maxY), SCR_W/2, 90, 2);
      tft.setTextColor(TFT_CYAN);
      tft.drawString("ดู Serial Monitor ครับ!", SCR_W/2, 130, 2);
      tft.drawString("Flash ใหม่ด้วย CAL_MODE false", SCR_W/2, 160, 2);
    }
    return;
  }

  // อ่านค่าดิบ
  int rx, ry, rz;
  if (readTouchRaw(rx, ry, rz)) {
    calRawXSum += rx;
    calRawYSum += ry;
    calSampleCount++;
    // กดค้างสัก 8 samples แล้วค่อยบันทึก
    if (calSampleCount >= 8) {
      calPts[calIdx].rawX = calRawXSum / calSampleCount;
      calPts[calIdx].rawY = calRawYSum / calSampleCount;
      calPts[calIdx].done = true;
      Serial.printf("[CAL] Point %d: screenX=%d screenY=%d → rawX=%d rawY=%d\n",
        calIdx+1, calPts[calIdx].screenX, calPts[calIdx].screenY,
        calPts[calIdx].rawX, calPts[calIdx].rawY);
      // ยืนยันจุดด้วยสีเขียว
      tft.fillCircle(calPts[calIdx].screenX, calPts[calIdx].screenY, 7, TFT_GREEN);
      delay(400);
      calIdx++;
      if (calIdx >= 9) {
        calComplete = true;
      } else {
        drawCalTarget(calIdx);
      }
    }
  }
}
#endif // CAL_MODE

// ===== Touch: Calibrated =====
bool readTouch(int &sx, int &sy) {
    if (!ts.touched()) return false;
    TS_Point p = ts.getPoint();
    if (p.z < 250) return false;
    // Landscape rotation=1: p.x→screenX (inverted), p.y→screenY
    sx = map(p.x, CAL_RX_TOP, CAL_RX_BOTTOM, 0, SCR_W);
    sy = map(p.y, CAL_RY_LEFT, CAL_RY_RIGHT, 0, SCR_H);
    sx = constrain(sx, 0, SCR_W - 1);
    sy = constrain(sy, 0, SCR_H - 1);
    return true;
  }

  // Raw touch reader สำหรับ Calibration Mode (อ่านค่าดิบ p.x, p.y ตรงๆ)
  bool readTouchRaw(int &rx, int &ry, int &rz) {
    if (!ts.touched()) return false;
    TS_Point p = ts.getPoint();
    if (p.z < 200) return false;
    rx = p.x; ry = p.y; rz = p.z;
    return true;
  }

// ===== PromptPay Generator =====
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

void drawQrCode(String payload, int x0, int y0, int scale) {
  QRCode qr; uint8_t buf[qrcode_getBufferSize(3)];
  qrcode_initText(&qr, buf, 3, 0, payload.c_str());
  tft.fillRect(x0-4, y0-4, qr.size*scale+8, qr.size*scale+8, TFT_WHITE);
  for (uint8_t r = 0; r < qr.size; r++)
    for (uint8_t c = 0; c < qr.size; c++)
      tft.fillRect(x0+c*scale, y0+r*scale, scale, scale,
                   qrcode_getModule(&qr, c, r) ? TFT_BLACK : TFT_WHITE);
}

// ===== Navbar =====
void drawTopNavbar() {
  tft.fillRect(0, 0, SCR_W, NAV_H, 0x1207);
  const char* labels[] = {"M1","M2","QR","SIGN","SET"};
  uint16_t activeColors[]   = {0x052A, 0x052A, 0xD400, 0x001F, 0x7BEF};
  uint16_t inactiveColors[] = {0x2124, 0x2124, 0x4220, 0x2110, 0x3186};
  bool active[] = {
    currentMode==MODE_MONITOR_M1,
    currentMode==MODE_MONITOR_M2,
    currentMode==MODE_QUICK_QR_INPUT || currentMode==MODE_QUICK_QR_SHOW,
    currentMode==MODE_SIGNATURE,
    currentMode==MODE_SETTINGS
  };
  int gap=3, tabW=(SCR_W - gap*6)/5;
  for (int i=0; i<5; i++) {
    int x = gap + i*(tabW+gap);
    tft.fillRoundRect(x, 4, tabW, 26, 4, active[i] ? activeColors[i] : inactiveColors[i]);
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawString(labels[i], x+tabW/2, 17, 2);
  }
}

int hitNavbar(int tx, int ty) {
  if (ty >= NAV_H) return -1;
  int gap=3, tabW=(SCR_W - gap*6)/5;
  for (int i=0; i<5; i++) {
    int x = gap + i*(tabW+gap);
    if (tx >= x && tx <= x+tabW) return i;
  }
  return -1;
}

// ===== 1. Monitor Screen =====
void renderMonitorScreen() {
  // ถ้าไม่มีการขาย (total == 0) และไม่ใช่สถานะที่กำลังทำรายการ ให้โชว์ Idle Dashboard ทันที!
  if (totalAmount <= 0.001 && paymentType == "NONE") {
    renderIdleDashboard();
    return;
  }

  tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, 0x0841);
  drawTopNavbar();

  // ─── 1. โหมด PROMPTPAY: แนวนอน 4:1 (ซ้าย QR+รายละเอียด, ขวาปุ่มยืนยันเงินเข้า) ───
  if (paymentType == "PROMPTPAY" && serverQrPayload.length() > 0) {
    // Left Card (4/5 width: X=4..248, W=244, H=198)
    tft.fillRoundRect(4, 38, 244, 198, 6, TFT_WHITE);
    // Draw QR Code on left inside card (scale 4 = 116px)
    drawQrCode(serverQrPayload, 14, 46, 4);
    
    // Details to the right of QR (X=138..244)
    tft.setTextDatum(ML_DATUM);
    tft.setTextColor(0x03E0);
    tft.drawString("PROMPTPAY", 138, 52, 2);
    tft.setTextColor(0x4208);
    String cName = customerName.length() > 11 ? customerName.substring(0, 10) + ".." : customerName;
    tft.drawString("Cust: " + cName, 138, 74, 2);
    tft.drawString("Items: " + String(itemCount) + " pcs", 138, 96, 2);
    tft.setTextColor(0x7BEF);
    tft.drawString("ID: " + storePromptPay, 138, 118, 1);
    tft.setTextColor(0x052A);
    tft.drawString("Station M" + String(activeStation), 138, 138, 2);

    // Bottom banner across left card (Y=166..232, H=66)
    tft.fillRoundRect(6, 166, 240, 66, 4, 0x0210);
    tft.setTextColor(TFT_YELLOW); tft.setTextDatum(ML_DATUM);
    tft.drawString("TOTAL AMOUNT:", 14, 178, 2);
    tft.setTextColor(0x07E0);
    tft.drawString("B " + String(totalAmount, 2), 14, 206, 4);

    // Right Column (1/5 width: X=252..316, W=64, H=198)
    // 🟢 Big Green Button: [ ยืนยันเงินเข้า ] สำหรับพี่ติกดยืนยัน
    tft.fillRoundRect(252, 38, 64, 136, 6, 0x052A);
    tft.drawRoundRect(252, 38, 64, 136, 6, TFT_WHITE);
    tft.setTextDatum(MC_DATUM);
    tft.setTextColor(TFT_WHITE);
    tft.drawString("OK", 284, 56, 4);
    tft.drawString("ยืนยัน", 284, 86, 2);
    tft.drawString("เงินเข้า", 284, 108, 2);
    tft.setTextColor(TFT_YELLOW);
    tft.drawString("TAP", 284, 140, 2);

    // Cancel Button
    tft.fillRoundRect(252, 180, 64, 56, 6, 0x52AA);
    tft.setTextColor(TFT_WHITE);
    tft.drawString("BACK", 284, 208, 2);
  }
  // ─── 2. โหมดปกติ (เงินสด หรือกำลังสแกนสินค้า) ───────────────────────────
  else {
    // Left Column (X=4..158, W=154, H=198)
    tft.fillRoundRect(4, 38, 154, 198, 6, 0x2124);
    tft.setTextColor(activeStation==1 ? 0x07FF : 0xFD20);
    tft.setTextDatum(ML_DATUM);
    tft.drawString("Station M" + String(activeStation), 12, 52, 2);
    uint16_t wCol = (WiFi.status()==WL_CONNECTED) ? TFT_GREEN : TFT_RED;
    tft.fillCircle(144, 52, 5, wCol);

    tft.drawFastHLine(10, 68, 142, 0x4228);
    tft.setTextColor(0xBDF7);
    String cName = customerName.length() > 12 ? customerName.substring(0, 11) + ".." : customerName;
    tft.drawString("Cust: " + cName, 12, 84, 2);
    tft.drawString("Items: " + String(itemCount) + " pcs", 12, 108, 2);
    tft.drawString("Pay: " + paymentType, 12, 132, 2);
    
    if (lastError.length() > 0) {
      tft.setTextColor(TFT_RED);
      tft.drawString(lastError, 12, 168, 1);
    }

    // Right Column (X=162..316, W=154, H=198)
    // Total Card (Y=38, H=106)
    tft.fillRoundRect(162, 38, 154, 106, 6, 0x10A2);
    tft.setTextColor(0xBDF7); tft.setTextDatum(ML_DATUM);
    tft.drawString("TOTAL AMOUNT", 170, 50, 2);
    tft.setTextDatum(MC_DATUM);
    tft.setTextColor(0x07E0);
    int fs = (totalAmount >= 100000) ? 4 : (totalAmount >= 10000) ? 5 : 6;
    tft.drawString("B " + String(totalAmount, 2), 239, 92, fs);

    // Recv / Change Card (Y=148, H=88)
    tft.fillRoundRect(162, 148, 154, 88, 6, 0x2946);
    tft.setTextColor(0x97FF); tft.setTextDatum(ML_DATUM);
    tft.drawString("RECV:  B" + String(receivedAmount, 2), 170, 168, 2);
    tft.setTextColor(TFT_YELLOW);
    tft.drawString("CHANGE: B" + String(changeAmount, 2), 170, 204, 2);
  }
}

// ===== Idle Dashboard (Clock + Weather + Gold XAU/USD + AI Quota) =====
void renderIdleDashboard() {
  tft.fillRect(0, NAV_H, SCR_W, SCR_H - NAV_H, 0x0841);
  drawTopNavbar();

  // ─── Left Column (X=4..158, W=154) ──────────────────────────────────────
  // Card 1: Clock & Date
  tft.fillRoundRect(4, 38, 154, 106, 6, 0x10A2);
  tft.setTextColor(0xBDF7); tft.setTextDatum(ML_DATUM);
  tft.drawString("NTP Clock", 12, 48, 1);
  
  struct tm timeinfo;
  char timeStr[16] = "--:--:--";
  char dateStr[64] = "S.Mart Tha Kham";
  if (getLocalTime(&timeinfo)) {
    sprintf(timeStr, "%02d:%02d:%02d", timeinfo.tm_hour, timeinfo.tm_min, timeinfo.tm_sec);
    sprintf(dateStr, "%02d/%02d/%04d", timeinfo.tm_mday, timeinfo.tm_mon + 1, timeinfo.tm_year + 1900);
  }
  tft.setTextColor(0x07FF); tft.setTextDatum(MC_DATUM);
  tft.drawString(timeStr, 81, 78, 6);
  tft.setTextColor(TFT_YELLOW);
  tft.drawString(dateStr, 81, 120, 2);

  // Card 2: Weather ท่าข้าม
  tft.fillRoundRect(4, 148, 154, 88, 6, 0x18C3);
  tft.setTextColor(TFT_CYAN); tft.setTextDatum(ML_DATUM);
  tft.drawString("Weather " + weatherLoc, 12, 158, 2);
  tft.setTextColor(0x07E0); tft.setTextDatum(MC_DATUM);
  tft.drawString(String(weatherTemp, 1) + " C", 52, 192, 4);
  tft.setTextColor(TFT_WHITE);
  tft.drawString(weatherEmoji, 120, 192, 4);
  tft.setTextColor(0xBDF7); tft.setTextDatum(ML_DATUM);
  tft.drawString("ความชื้น: " + String(weatherHumidity) + "%", 12, 222, 2);

  // ─── Right Column (X=162..316, W=154) ───────────────────────────────────
  // Card 3: XAU/USD Gold Spot
  tft.fillRoundRect(162, 38, 154, 106, 6, 0x2124);
  tft.setTextColor(0xFD20); tft.setTextDatum(ML_DATUM);
  tft.drawString("XAU/USD Gold", 170, 48, 2);
  tft.setTextColor(TFT_GREEN); tft.setTextDatum(MR_DATUM);
  tft.drawString("LIVE", 308, 48, 2);
  
  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(TFT_YELLOW);
  if (goldPrice > 0) {
    tft.drawString("$" + String(goldPrice, 2), 239, 82, 4);
  } else {
    tft.drawString("Connecting...", 239, 82, 4);
  }
  tft.setTextColor(0xBDF7);
  tft.drawString("Forex Spot Gold", 239, 120, 2);

  // Card 4: AI & Station
  tft.fillRoundRect(162, 148, 154, 88, 6, 0x2946);
  tft.setTextColor(0xF81F); tft.setTextDatum(ML_DATUM);
  tft.drawString("Bob AI Copilot", 170, 158, 2);
  tft.setTextColor(0x07E0);
  tft.drawString("Ready (LXC 104)", 170, 180, 2);
  tft.setTextColor(TFT_WHITE);
  tft.drawString("Terminal M" + String(activeStation) + " Online", 170, 202, 2);
  tft.setTextColor(0x97FF);
  tft.drawString("Standby for orders", 170, 222, 1);
}

// ─── ฟังก์ชันส่งยืนยันเงินเข้าเมื่อพี่ติกดยืนยันบนจอ ─────────────────────────
void sendPaymentConfirmation() {
  if (WiFi.status() != WL_CONNECTED) {
    beepAlert();
    return;
  }
  HTTPClient http;
  http.begin(String(BACKEND_HOST) + "/api/v1/cashier-feed/confirm-payment");
  http.addHeader("Content-Type", "application/json");
  http.setTimeout(2500);
  String payload = "{\"machineId\":" + String(activeStation) + ",\"amount\":" + String(totalAmount, 2) + "}";
  int code = http.POST(payload);
  Serial.printf("[CONFIRM_PAY] Result HTTP %d\n", code);
  http.end();

  isPaymentConfirmed = true;
  // แสดงผลยืนยันบนฝั่งซ้ายของจอ
  tft.fillRoundRect(4, 38, 244, 198, 6, 0x0320); // Dark Green
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("CONFIRMED!", 126, 75, 4);
  tft.setTextColor(TFT_YELLOW);
  tft.drawString("B " + String(totalAmount, 2), 126, 115, 4);
  tft.setTextColor(0x07E0);
  tft.drawString("เงินเข้าเรียบร้อยแล้ว", 126, 155, 2);
  tft.drawString("กำลังพิมพ์สลิปที่แคชเชียร์...", 126, 185, 2);
}

// ─── ฟังก์ชันดึง Ticker (ราคาทอง + อากาศ) ──────────────────────────────────
void fetchTickerData() {
  if (WiFi.status() != WL_CONNECTED) return;
  HTTPClient http;
  http.begin(String(BACKEND_HOST) + "/api/v1/cashier-feed/ticker");
  http.setTimeout(2500);
  int code = http.GET();
  if (code == 200) {
    DynamicJsonDocument doc(1024);
    DeserializationError err = deserializeJson(doc, http.getString());
    if (!err) {
      goldPrice = doc["gold"]["price"] | 0.0f;
      weatherTemp = doc["weather"]["temp"] | 0.0f;
      weatherHumidity = doc["weather"]["humidity"] | 0;
      const char* em = doc["weather"]["emoji"] | "☀️";
      weatherEmoji = String(em);
      const char* loc = doc["weather"]["location"] | "ท่าข้าม";
      weatherLoc = String(loc);
      Serial.printf("[TICKER] Gold=%.1f Temp=%.1f Hum=%d\n", goldPrice, weatherTemp, weatherHumidity);
    }
  }
  http.end();
}


// ===== 2. Quick QR Numpad =====
void renderQuickQrNumpad() {
  tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, 0x18C3);
  drawTopNavbar();
  int cx = SCR_W/2;

  // Display
  tft.fillRoundRect(6, NAV_H+6, SCR_W-12, 38, 6, TFT_BLACK);
  tft.setTextColor(0x07E0); tft.setTextDatum(MR_DATUM);
  tft.drawString(quickAmountStr.length()>0 ? "B "+quickAmountStr : "B 0.00",
                 SCR_W-12, NAV_H+25, 4);

  // Presets
  int presets[] = {20,35,45,50,100};
  int pw = (SCR_W-12-16)/5;
  int py = NAV_H+50;
  for (int i=0; i<5; i++) {
    int px = 6 + i*(pw+4);
    tft.fillRoundRect(px, py, pw, 26, 4, 0x2A69);
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawString(String(presets[i]), px+pw/2, py+13, 2);
  }

  // Numpad
  const char* keys[4][3]={{"1","2","3"},{"4","5","6"},{"7","8","9"},{"CLR","0","GEN"}};
  int padTop = py+32, avail = SCR_H-padTop-4;
  int bh=(avail-12)/4, bw=(SCR_W-12-8)/3;
  for (int r=0; r<4; r++) for (int c=0; c<3; c++) {
    int kx=6+c*(bw+4), ky=padTop+r*(bh+4);
    uint16_t col = (r==3&&c==0)?0xA800:(r==3&&c==2)?0x0460:0x39E7;
    tft.fillRoundRect(kx,ky,bw,bh,6,col);
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawString(keys[r][c], kx+bw/2, ky+bh/2, 4);
  }
}

void handleNumpadTouch(int tx, int ty) {
  int presets[] = {20,35,45,50,100};
  int pw=(SCR_W-12-16)/5, py=NAV_H+50;
  if (ty>=py && ty<=py+26) {
    int idx=(tx-6)/(pw+4);
    if (idx>=0&&idx<5) {
      quickAmount=presets[idx]; quickAmountStr=String(presets[idx]);
      currentMode=MODE_QUICK_QR_SHOW; renderQuickQrShow(); delay(300); return;
    }
  }
  int padTop=py+32, avail=SCR_H-padTop-4;
  int bh=(avail-12)/4, bw=(SCR_W-12-8)/3;
  if (ty>=padTop) {
    int col=(tx-6)/(bw+4), row=(ty-padTop)/(bh+4);
    if (col>=0&&col<3&&row>=0&&row<4) {
      const char* keys[4][3]={{"1","2","3"},{"4","5","6"},{"7","8","9"},{"CLR","0","GEN"}};
      String k=keys[row][col];
      if (k=="CLR") { quickAmountStr=""; }
      else if (k=="GEN") {
        quickAmount=quickAmountStr.toFloat();
        if (quickAmount>0){currentMode=MODE_QUICK_QR_SHOW;renderQuickQrShow();delay(180);return;}
      } else if (quickAmountStr.length()<7) quickAmountStr+=k;
      if (currentMode==MODE_QUICK_QR_INPUT) renderQuickQrNumpad();
      delay(180);
    }
  }
}

// ===== 3. Quick QR Show =====
void renderQuickQrShow() {
  tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, 0x0841);
  drawTopNavbar();

  String payload = generatePromptPayPayload(storePromptPay, quickAmount);

  // Left Card (4/5 width: X=4..248, W=244, H=198)
  tft.fillRoundRect(4, 38, 244, 198, 6, TFT_WHITE);
  drawQrCode(payload, 14, 46, 4);

  // Details to right of QR (X=138..244)
  tft.setTextDatum(ML_DATUM);
  tft.setTextColor(0x0460);
  tft.drawString("SCAN TO PAY", 138, 56, 2);
  tft.setTextColor(0x4208);
  tft.drawString("PROMPTPAY", 138, 80, 2);
  tft.setTextColor(0x7BEF);
  tft.drawString("ID: " + storePromptPay, 138, 108, 1);

  // Bottom banner (Y=166..232, H=66)
  tft.fillRoundRect(6, 166, 240, 66, 4, 0x0210);
  tft.setTextColor(TFT_YELLOW); tft.setTextDatum(ML_DATUM);
  tft.drawString("AMOUNT:", 14, 178, 2);
  tft.setTextColor(0x07E0);
  tft.drawString("B " + String(quickAmount, 2), 14, 206, 4);

  // Right Column (1/5 width: X=252..316, W=64, H=198)
  tft.fillRoundRect(252, 38, 64, 198, 6, 0x052A);
  tft.drawRoundRect(252, 38, 64, 198, 6, TFT_WHITE);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("DONE", 284, 110, 4);
  tft.setTextColor(TFT_YELLOW);
  tft.drawString("CLOSE", 284, 150, 2);
}

// ===== 4. Signature Pad =====
void renderSignaturePad() {
  clearSignatureBitmap();
  signStartTime = millis();        // เริ่มนับเวลา timeout
  tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, TFT_WHITE);
  drawTopNavbar();
  tft.setTextColor(0x4208); tft.setTextDatum(ML_DATUM);
  tft.drawString("Sign: "+customerName, 8, NAV_H+12, 2);
  tft.drawString("Total: B"+String(totalAmount,2), 8, NAV_H+28, 2);
  tft.drawFastHLine(8, NAV_H+40, SCR_W-16, 0xBDD7);

  // ✍️ เส้นประแนวนอนเป็นไกด์ไลน์ให้รู้ว่าเซ็นตรงไหน (สีเทาอ่อน เส้นประ)
  int guideY = SCR_H - 90;  // เส้นไกด์อยู่เหนือปุ่มประมาณ 44px
  for (int x = 16; x < SCR_W - 16; x += 8) {
    tft.drawFastHLine(x, guideY, 4, 0xC618);  // สีเทาอ่อน เส้นประ 4px เว้น 4px
  }

  int by=SCR_H-46, hw=(SCR_W-20)/2;
  tft.fillRoundRect(8,by,hw,40,6,0xD800);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("CLEAR",8+hw/2,by+20,2);
  tft.fillRoundRect(SCR_W/2+2,by,hw,40,6,0x052A);
  tft.drawString("CONFIRM",SCR_W/2+2+hw/2,by+20,2);
}

// ===== 5. Settings Screen =====
void renderSettingsScreen() {
  tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, 0x18C3);
  drawTopNavbar();

  // ─── Layout Landscape 320x240: 2 คอลัมน์ ─────────────────────────────────
  // ซ้าย (x=0..155): Wi-Fi Info + ปุ่ม SCAN
  // ขวา (x=165..319): PromptPay + ปุ่ม SYNC + SET + BACK
  const int colR = 165;            // เริ่มคอลัมน์ขวา
  const int colW = SCR_W - colR - 4; // ความกว้างคอลัมน์ขวา
  const int colLW = colR - 8;     // ความกว้างคอลัมน์ซ้าย
  const int y0 = NAV_H + 4;

  // ─── ซ้าย: Wi-Fi Status ──────────────────────────────────────────────────
  tft.fillRoundRect(4, y0, colLW, 58, 5, 0x2124);
  tft.setTextColor(TFT_YELLOW); tft.setTextDatum(ML_DATUM);
  tft.drawString("Wi-Fi", 10, y0+10, 2);
  tft.setTextColor(0xBDF7);
  String ssidShort = currentSsid.length() > 14 ? currentSsid.substring(0,13)+"~" : currentSsid;
  tft.drawString(ssidShort, 10, y0+26, 2);
  tft.setTextColor(WiFi.status()==WL_CONNECTED ? TFT_GREEN : TFT_RED);
  String ipShort = WiFi.status()==WL_CONNECTED ? WiFi.localIP().toString() : "Disconnected";
  tft.drawString(ipShort, 10, y0+44, 2);

  // ─── ซ้าย: ปุ่ม SELECT WIFI ──────────────────────────────────────────────
  int byL1 = y0 + 66;
  tft.fillRoundRect(4, byL1, colLW, 36, 6, 0x053F);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("SCAN WIFI", 4+colLW/2, byL1+18, 2);

  // ─── ซ้าย: PromptPay display ─────────────────────────────────────────────
  int byL2 = byL1 + 44;
  tft.fillRoundRect(4, byL2, colLW, 42, 5, 0x10A2);
  tft.setTextColor(TFT_YELLOW); tft.setTextDatum(ML_DATUM);
  tft.drawString("PromptPay:", 10, byL2+10, 2);
  tft.setTextColor(TFT_WHITE);
  tft.drawString(storePromptPay, 10, byL2+28, 2);

  // ─── ขวา: ปุ่ม SYNC PROMPTPAY ────────────────────────────────────────────
  int byR1 = y0;
  tft.fillRoundRect(colR, byR1, colW, 36, 6, 0x0460);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("SYNC PP", colR+colW/2, byR1+18, 2);

  // ─── ขวา: ปุ่ม SET DEFAULT ────────────────────────────────────────────────
  int byR2 = byR1 + 44;
  tft.fillRoundRect(colR, byR2, colW, 36, 6, 0xD400);
  tft.drawString("SET DEFAULT", colR+colW/2, byR2+18, 2);

  // ─── ขวา: ปุ่ม ROTATE (สลับ 0°/180°) ────────────────────────────────────
  int byR_rot = byR2 + 44;
  uint8_t curRot = prefs.getUChar("rotation", 1);
  String rotLabel = (curRot == 1) ? "USB\xE2\x86\x90 ROTATE\xE2\x86\xBB" : "USB\xE2\x86\x92 ROTATE\xE2\x86\xBB";
  tft.fillRoundRect(colR, byR_rot, colW, 36, 6, 0x781F); // สีม่วง
  tft.drawString("ROTATE 180", colR+colW/2, byR_rot+18, 2);

  // ─── ขวา: ปุ่ม BACK ───────────────────────────────────────────────────────
  int byR3 = SCR_H - 46;
  tft.fillRoundRect(colR, byR3, colW, 36, 6, 0x7BEF);
  tft.drawString("BACK", colR+colW/2, byR3+18, 2);
}

void handleSettingsTouch(int tx, int ty) {
  const int colR  = 165;
  const int colW  = SCR_W - colR - 4;
  const int colLW = colR - 8;
  const int y0    = NAV_H + 4;
  int byL1 = y0 + 66;
  int byR1 = y0;
  int byR2 = byR1 + 44;
  int byR_rot = byR2 + 44;
  int byR3 = SCR_H - 46;

  if (tx >= 4 && tx <= 4+colLW && ty >= byL1 && ty <= byL1+36) {
    // SCAN WIFI
    beepTap();
    currentMode = MODE_WIFI_SCAN;
    startWifiScan();
  } else if (tx >= colR && tx <= colR+colW && ty >= byR1 && ty <= byR1+36) {
    // SYNC PROMPTPAY
    beepTap();
    tft.setTextDatum(MC_DATUM); tft.setTextColor(TFT_YELLOW);
    tft.drawString("Syncing...", colR+colW/2, byR1+18, 2);
    syncPromptPayFromPOS();
    renderSettingsScreen(); delay(200);
  } else if (tx >= colR && tx <= colR+colW && ty >= byR2 && ty <= byR2+36) {
    // SET DEFAULT PROMPTPAY
    beepTap();
    storePromptPay = "0622388730";
    prefs.putString("promptpay", storePromptPay);
    renderSettingsScreen(); delay(200);
  } else if (tx >= colR && tx <= colR+colW && ty >= byR_rot && ty <= byR_rot+36) {
    // ROTATE 180° — สลับ rotation 1↔3 แล้ว restart
    beepTap();
    uint8_t curRot = prefs.getUChar("rotation", 1);
    uint8_t newRot = (curRot == 1) ? 3 : 1;
    prefs.putUChar("rotation", newRot);
    tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, TFT_BLACK);
    tft.setTextColor(TFT_YELLOW); tft.setTextDatum(MC_DATUM);
    tft.drawString("Rotating...", SCR_W/2, SCR_H/2 - 10, 2);
    tft.drawString("Restarting!", SCR_W/2, SCR_H/2 + 14, 2);
    delay(800);
    ESP.restart();
  } else if (tx >= colR && tx <= colR+colW && ty >= byR3 && ty <= byR3+36) {
    // BACK
    beepTap();
    currentMode = MODE_MONITOR_M1;
    renderMonitorScreen(); delay(200);
  }
}

// ===== 6. Wi-Fi Scanner Screen =====
void startWifiScan() {
  tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, 0x0841);
  drawTopNavbar();
  tft.setTextColor(TFT_YELLOW); tft.setTextDatum(MC_DATUM);
  tft.drawString("Scanning Wi-Fi...", SCR_W/2, SCR_H/2, 4);
  Serial.println("[WIFI] Scanning networks...");

  WiFi.disconnect();
  delay(100);
  wifiScanCount = WiFi.scanNetworks();
  wifiPage = 0;
  Serial.printf("[WIFI] Scan complete: %d networks found\n", wifiScanCount);
  renderWifiScanScreen();
}

void renderWifiScanScreen() {
  tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, 0x0841);
  drawTopNavbar();
  int cx = SCR_W/2;

  tft.setTextColor(TFT_WHITE); tft.setTextDatum(ML_DATUM);
  tft.drawString("Available Wi-Fi:", 12, NAV_H+14, 2);

  int totalPages = (wifiScanCount + WIFI_PER_PAGE - 1) / WIFI_PER_PAGE;
  if (totalPages == 0) totalPages = 1;
  tft.setTextDatum(MR_DATUM);
  tft.drawString(String(wifiPage+1) + "/" + String(totalPages), SCR_W-12, NAV_H+14, 2);

  int startIdx = wifiPage * WIFI_PER_PAGE;
  int rowY = NAV_H + 28;

  if (wifiScanCount == 0) {
    tft.setTextDatum(MC_DATUM); tft.setTextColor(TFT_RED);
    tft.drawString("No Wi-Fi Found", cx, rowY + 50, 4);
  } else {
    for (int i = 0; i < WIFI_PER_PAGE; i++) {
      int idx = startIdx + i;
      if (idx >= wifiScanCount) break;

      String ssid = WiFi.SSID(idx);
      int rssi = WiFi.RSSI(idx);
      bool isCur = (ssid == currentSsid && WiFi.status() == WL_CONNECTED);

      uint16_t boxCol = isCur ? 0x052A : 0x2124;
      tft.fillRoundRect(8, rowY, SCR_W-16, 38, 6, boxCol);

      tft.setTextColor(isCur ? TFT_GREEN : TFT_WHITE); tft.setTextDatum(ML_DATUM);
      String dispSsid = ssid.length() > 14 ? ssid.substring(0, 13) + ".." : ssid;
      tft.drawString(dispSsid, 16, rowY+19, 2);

      // RSSI Indicator
      String sigStr = (rssi > -60) ? "|||" : (rssi > -75) ? "|| " : "|  ";
      uint16_t sigCol = (rssi > -60) ? TFT_GREEN : (rssi > -75) ? TFT_YELLOW : TFT_RED;
      tft.setTextColor(sigCol); tft.setTextDatum(MR_DATUM);
      tft.drawString(sigStr, SCR_W-18, rowY+19, 2);

      rowY += 42;
    }
  }

  // Navigation Bottom Buttons
  int by = SCR_H - 42;
  int bw = (SCR_W - 24) / 3;

  // RESCAN
  tft.fillRoundRect(8, by, bw, 36, 6, 0x0460);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("SCAN", 8 + bw/2, by + 18, 2);

  // NEXT PAGE
  tft.fillRoundRect(12 + bw, by, bw, 36, 6, 0x2A69);
  tft.drawString("NEXT", 12 + bw + bw/2, by + 18, 2);

  // CANCEL
  tft.fillRoundRect(16 + bw*2, by, bw, 36, 6, 0xD800);
  tft.drawString("BACK", 16 + bw*2 + bw/2, by + 18, 2);
}

void handleWifiScanTouch(int tx, int ty) {
  int by = SCR_H - 42;
  int bw = (SCR_W - 24) / 3;

  // Bottom buttons
  if (ty >= by) {
    if (tx >= 8 && tx <= 8 + bw) {
      beepTap();
      startWifiScan();
    } else if (tx >= 12 + bw && tx <= 12 + bw*2) {
      beepTap();
      int totalPages = (wifiScanCount + WIFI_PER_PAGE - 1) / WIFI_PER_PAGE;
      if (totalPages > 1) {
        wifiPage = (wifiPage + 1) % totalPages;
        renderWifiScanScreen();
      }
      delay(200);
    } else if (tx >= 16 + bw*2 && tx <= 16 + bw*3) {
      beepTap();
      currentMode = MODE_SETTINGS;
      renderSettingsScreen();
      delay(200);
    }
    return;
  }

  // Network row selection
  int startIdx = wifiPage * WIFI_PER_PAGE;
  int rowY = NAV_H + 28;
  for (int i = 0; i < WIFI_PER_PAGE; i++) {
    int idx = startIdx + i;
    if (idx >= wifiScanCount) break;

    if (tx >= 8 && tx <= SCR_W-8 && ty >= rowY && ty <= rowY + 38) {
      beepTap();
      selectedSsid = WiFi.SSID(idx);
      inputPassword = "";
      currentMode = MODE_WIFI_KEYBOARD;
      renderWifiKeyboardScreen();
      delay(250);
      return;
    }
    rowY += 42;
  }
}

// ===== 7. Touch Keyboard Screen for Wi-Fi Password =====
bool kbShift = false;
bool kbNumbers = false;

void renderWifiKeyboardScreen() {
  tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, 0x10A2);
  drawTopNavbar();
  int cx = SCR_W/2;

  // Header: SSID name
  tft.setTextColor(0x07FF); tft.setTextDatum(ML_DATUM);
  String disp = "SSID: " + (selectedSsid.length()>16 ? selectedSsid.substring(0,15)+".." : selectedSsid);
  tft.drawString(disp, 8, NAV_H+12, 2);

  // Password Input Field Box
  tft.fillRoundRect(8, NAV_H+24, SCR_W-16, 32, 6, TFT_WHITE);
  tft.setTextColor(TFT_BLACK); tft.setTextDatum(ML_DATUM);
  String masked = inputPassword.length() > 0 ? inputPassword : "(Enter Password)";
  uint16_t txtCol = inputPassword.length() > 0 ? TFT_BLACK : 0x8410;
  tft.setTextColor(txtCol);
  tft.drawString(masked, 14, NAV_H+40, 2);

  // Keyboard Rows definition
  // Row 0: 1 2 3 4 5 6 7 8 9 0
  // Row 1: q w e r t y u i o p
  // Row 2: a s d f g h j k l
  // Row 3: SHIFT z x c v b n m DEL
  // Row 4: 123 SPACE CONNECT BACK

  const char* r0 = "1234567890";
  const char* r1_lower = "qwertyuiop";
  const char* r1_upper = "QWERTYUIOP";
  const char* r2_lower = "asdfghjkl@";
  const char* r2_upper = "ASDFGHJKL#";
  const char* r3_lower = "zxcvbnm._-";
  const char* r3_upper = "ZXCVBNM!$%";

  const char* r1 = kbShift ? r1_upper : r1_lower;
  const char* r2 = kbShift ? r2_upper : r2_lower;
  const char* r3 = kbShift ? r3_upper : r3_lower;

  int ky = NAV_H + 62;
  int kw = 22, kh = 30, gap = 2;

  // Row 0 (Numbers)
  for (int i = 0; i < 10; i++) {
    int kx = 2 + i * (kw + gap);
    tft.fillRoundRect(kx, ky, kw, kh, 4, 0x3186);
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawChar(r0[i], kx + kw/2, ky + kh/2, 2);
  }

  // Row 1
  ky += kh + gap;
  for (int i = 0; i < 10; i++) {
    int kx = 2 + i * (kw + gap);
    tft.fillRoundRect(kx, ky, kw, kh, 4, 0x2124);
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawChar(r1[i], kx + kw/2, ky + kh/2, 2);
  }

  // Row 2
  ky += kh + gap;
  for (int i = 0; i < 10; i++) {
    int kx = 2 + i * (kw + gap);
    tft.fillRoundRect(kx, ky, kw, kh, 4, 0x2124);
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawChar(r2[i], kx + kw/2, ky + kh/2, 2);
  }

  // Row 3 (Shift + Chars + Del)
  ky += kh + gap;
  // Shift button
  tft.fillRoundRect(2, ky, 30, kh, 4, kbShift ? 0x052A : 0x4208);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("SH", 17, ky + kh/2, 2);

  for (int i = 0; i < 7; i++) {
    int kx = 34 + i * (kw + gap);
    tft.fillRoundRect(kx, ky, kw, kh, 4, 0x2124);
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawChar(r3[i], kx + kw/2, ky + kh/2, 2);
  }

  // Backspace button
  int delX = 34 + 7 * (kw + gap);
  tft.fillRoundRect(delX, ky, SCR_W - delX - 2, kh, 4, 0xD800);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("DEL", delX + (SCR_W - delX - 2)/2, ky + kh/2, 2);

  // Row 4 (Space, Connect, Back)
  ky += kh + gap + 4;
  // Space button
  tft.fillRoundRect(8, ky, 80, 36, 6, 0x39E7);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("SPACE", 48, ky + 18, 2);

  // Connect button
  tft.fillRoundRect(94, ky, 84, 36, 6, 0x052A); // Green
  tft.drawString("CONNECT", 94 + 42, ky + 18, 2);

  // Cancel button
  tft.fillRoundRect(184, ky, 48, 36, 6, 0x630C); // Gray
  tft.drawString("X", 184 + 24, ky + 18, 2);
}

void handleWifiKeyboardTouch(int tx, int ty) {
  int kw = 22, kh = 30, gap = 2;
  int ky0 = NAV_H + 62;
  int ky1 = ky0 + kh + gap;
  int ky2 = ky1 + kh + gap;
  int ky3 = ky2 + kh + gap;
  int ky4 = ky3 + kh + gap + 4;

  const char* r0 = "1234567890";
  const char* r1_lower = "qwertyuiop";
  const char* r1_upper = "QWERTYUIOP";
  const char* r2_lower = "asdfghjkl@";
  const char* r2_upper = "ASDFGHJKL#";
  const char* r3_lower = "zxcvbnm._-";
  const char* r3_upper = "ZXCVBNM!$%";

  const char* r1 = kbShift ? r1_upper : r1_lower;
  const char* r2 = kbShift ? r2_upper : r2_lower;
  const char* r3 = kbShift ? r3_upper : r3_lower;

  // Row 0
  if (ty >= ky0 && ty <= ky0 + kh) {
    int idx = (tx - 2) / (kw + gap);
    if (idx >= 0 && idx < 10) {
      beepTap(); inputPassword += r0[idx]; renderWifiKeyboardScreen(); delay(150);
    }
  }
  // Row 1
  else if (ty >= ky1 && ty <= ky1 + kh) {
    int idx = (tx - 2) / (kw + gap);
    if (idx >= 0 && idx < 10) {
      beepTap(); inputPassword += r1[idx]; renderWifiKeyboardScreen(); delay(150);
    }
  }
  // Row 2
  else if (ty >= ky2 && ty <= ky2 + kh) {
    int idx = (tx - 2) / (kw + gap);
    if (idx >= 0 && idx < 10) {
      beepTap(); inputPassword += r2[idx]; renderWifiKeyboardScreen(); delay(150);
    }
  }
  // Row 3
  else if (ty >= ky3 && ty <= ky3 + kh) {
    if (tx <= 32) {
      // Shift toggle
      beepTap(); kbShift = !kbShift; renderWifiKeyboardScreen(); delay(180);
    } else if (tx >= 34 + 7 * (kw + gap)) {
      // Delete
      beepTap();
      if (inputPassword.length() > 0) {
        inputPassword.remove(inputPassword.length() - 1);
        renderWifiKeyboardScreen();
        delay(150);
      }
    } else {
      int idx = (tx - 34) / (kw + gap);
      if (idx >= 0 && idx < 7) {
        beepTap(); inputPassword += r3[idx]; renderWifiKeyboardScreen(); delay(150);
      }
    }
  }
  // Row 4
  else if (ty >= ky4 && ty <= ky4 + 36) {
    if (tx >= 8 && tx <= 88) {
      // Space
      beepTap(); inputPassword += ' '; renderWifiKeyboardScreen(); delay(150);
    } else if (tx >= 94 && tx <= 178) {
      // Connect!
      beepSuccess();
      currentSsid = selectedSsid;
      currentPassword = inputPassword;
      prefs.putString("wifi_ssid", currentSsid);
      prefs.putString("wifi_pass", currentPassword);

      tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, 0x0841);
      drawTopNavbar();
      tft.setTextColor(TFT_YELLOW); tft.setTextDatum(MC_DATUM);
      tft.drawString("Connecting to:", SCR_W/2, SCR_H/2 - 20, 2);
      tft.setTextColor(TFT_WHITE);
      tft.drawString(currentSsid, SCR_W/2, SCR_H/2 + 10, 4);

      WiFi.disconnect();
      WiFi.begin(currentSsid.c_str(), currentPassword.c_str());
      int retry = 0;
      while (WiFi.status() != WL_CONNECTED && retry < 25) {
        delay(300); retry++;
      }

      if (WiFi.status() == WL_CONNECTED) {
        beepSuccess();
        wifiStatus = WiFi.localIP().toString();
        tft.setTextColor(TFT_GREEN);
        tft.drawString("SUCCESS! " + wifiStatus, SCR_W/2, SCR_H/2 + 40, 2);
      } else {
        beepAlert();
        wifiStatus = "OFFLINE";
        tft.setTextColor(TFT_RED);
        tft.drawString("FAILED - Wrong Pass?", SCR_W/2, SCR_H/2 + 40, 2);
      }
      delay(1500);
      currentMode = MODE_SETTINGS;
      renderSettingsScreen();
    } else if (tx >= 184) {
      // Cancel
      beepTap();
      currentMode = MODE_WIFI_SCAN;
      renderWifiScanScreen();
      delay(200);
    }
  }
}

// ===== Network =====
void syncPromptPayFromPOS() {
  if (WiFi.status()!=WL_CONNECTED) return;
  HTTPClient http;
  http.begin(String(BACKEND_HOST)+"/api/v1/cashier-feed/config");
  http.setTimeout(2000);
  if (http.GET()==200) {
    DynamicJsonDocument doc(512);
    deserializeJson(doc, http.getString());
    String pid=doc["promptpay_id"]|"";
    if (pid.length()>=10){storePromptPay=pid; prefs.putString("promptpay",storePromptPay);}
  }
  http.end();
}

void fetchCashierStatus() {
  if (WiFi.status()!=WL_CONNECTED) {
    lastError="WiFi offline";
    return;
  }
  HTTPClient http;
  String url = String(BACKEND_HOST)+"/api/v1/cashier-feed/status/"+String(activeStation);
  http.begin(url);
  http.setTimeout(1500);
  int code=http.GET();

  Serial.printf("[POLL] M%d → HTTP %d\n", activeStation, code);

  if (code==200) {
    lastError="";
    String body=http.getString();
    Serial.println("[POLL] " + body);

    DynamicJsonDocument doc(1024);
    DeserializationError err=deserializeJson(doc, body);
    if (err) { lastError="JSON err"; http.end(); return; }

    float nTotal=doc["total"]|0.0f;
    float nRec=doc["received"]|0.0f;
    float nChg=doc["change"]|0.0f;
    String nPay=doc["paymentType"]|"NONE";
    String nCust=doc["customerName"]|"-";
    String nQr=doc["qrPayload"]|"";
    bool sigReq=doc["signatureRequired"]|false;
    int nItems=doc["itemCount"]|0;

    // 🚨 1. ตรวจจับคำสั่งขอลายเซ็น (Edge-Trigger: เด้งเฉพาะเมื่อเปลี่ยนจาก false -> true เท่านั้น)
    if (sigReq) {
      if (!lastSigReqState && currentMode != MODE_SIGNATURE) {
        wakeScreen();
        beepAlert();
        lastSigReqState = true;
        totalAmount = nTotal;
        customerName = nCust;
        paymentType = nPay;
        currentMode = MODE_SIGNATURE;
        renderSignaturePad();
        http.end();
        return;
      }
    } else {
      lastSigReqState = false; // ปลดล็อคเมื่อ server เคลียร์แล้ว พร้อมรับคำสั่งรอบถัดไป
      // 🔙 ถ้าเปิดหน้า SIGN ค้างอยู่ แล้วแคชเชียร์กดยกเลิก/ปิดหน้าชำระเงิน (sigReq == false) หรือยกเลิกบิล ให้เด้งกลับหน้า Monitor อัตโนมัติ
      if (currentMode == MODE_SIGNATURE) {
        currentMode = (activeStation == 1) ? MODE_MONITOR_M1 : MODE_MONITOR_M2;
        clearSignatureBitmap();
        renderMonitorScreen();
      }
    }

    bool changed=(nTotal!=totalAmount||nPay!=paymentType||
                  nRec!=receivedAmount||nCust!=customerName);

    if (changed) {
      wakeScreen();
      if (nTotal > 0 && totalAmount == 0) {
        beepAlert(); // แจ้งเตือนมียอดบิลเข้ามาใหม่
      }
      totalAmount=nTotal; receivedAmount=nRec; changeAmount=nChg;
      paymentType=nPay;   customerName=nCust;
      serverQrPayload=nQr; itemCount=nItems;

      if (currentMode==MODE_MONITOR_M1||currentMode==MODE_MONITOR_M2) {
        renderMonitorScreen();
      }
    }
  } else {
    lastError = "HTTP " + String(code);
    renderMonitorScreen();   // redraw to show error
  }
  http.end();
}

void sendSignatureToPOS() {
  if (WiFi.status()!=WL_CONNECTED) return;

  tft.fillRect(16, SCR_H/2 - 20, SCR_W - 32, 40, TFT_BLACK);
  tft.drawRect(16, SCR_H/2 - 20, SCR_W - 32, 40, TFT_YELLOW);
  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(TFT_YELLOW);
  tft.drawString("Sending Signature...", SCR_W/2, SCR_H/2, 2);

  String sigB64 = (sigPixelCount > 10) ? buildBmpBase64() : "SIGNED_CONFIRMED";

  HTTPClient http;
  http.begin(String(BACKEND_HOST)+"/api/v1/cashier-feed/signature");
  http.addHeader("Content-Type","application/json");
  http.setTimeout(4000);

  String body = "{\"machineId\":" + String(activeStation) + ",\"signature\":\"" + sigB64 + "\"}";
  int code = http.POST(body);
  Serial.printf("[SIGN] Sent to POS -> HTTP %d (pixels=%d)\n", code, sigPixelCount);
  http.end();

  clearSignatureBitmap();

  // เด้งกลับหน้า Monitor M1 / M2 ทันที
  currentMode = (activeStation == 1) ? MODE_MONITOR_M1 : MODE_MONITOR_M2;
  renderMonitorScreen();
}

// ===== Setup =====
void connectToSavedWifi() {
  currentSsid = prefs.getString("wifi_ssid", "Kankanda_2.4G");
  currentPassword = prefs.getString("wifi_pass", "0318066064");

  Serial.println("\n[WIFI] Connecting to: " + currentSsid);
  WiFi.mode(WIFI_STA);
  WiFi.begin(currentSsid.c_str(), currentPassword.c_str());

  int retry = 0;
  while (WiFi.status() != WL_CONNECTED && retry < 25) {
    delay(250); retry++;
    Serial.print(".");
  }

  if (WiFi.status() == WL_CONNECTED) {
    beepSuccess();
    wifiStatus = WiFi.localIP().toString();
    Serial.println("\n[WIFI] Connected: " + wifiStatus);
  } else {
    beepAlert();
    wifiStatus = "OFFLINE";
    Serial.println("\n[WIFI] Connection Failed - will retry in background");
  }
}

// ===== Setup =====
void setup() {
  Serial.begin(115200);
  delay(200);
  Serial.println("\n[POS] Booting CYD Terminal...");

  // 1. Buzzer Setup (GPIO 26)
  pinMode(BUZZER_PIN, OUTPUT);
  beepTap(); // Boot chime click

  // 2. Preferences Storage
  prefs.begin("cyd_pos", false);
  storePromptPay = prefs.getString("promptpay", "0622388730");

  // 3. TFT Display & Touch SPI
  tft.init();
  setBacklight(BL_BRIGHT_FULL);
  // โหลด rotation ที่บันทึกไว้ (default=1=Landscape 0°) — 1=0°, 3=180°
  uint8_t savedRot = prefs.getUChar("rotation", 1);
  tft.setRotation(savedRot);
  tft.fillScreen(TFT_BLACK);

  myTouchSpi.begin(XPT2046_CLK, XPT2046_MISO, XPT2046_MOSI, XPT2046_CS);
  ts.begin(myTouchSpi);

  // Splash Screen / Calibration Mode Branch
#if CAL_MODE
  // ─── Calibration Mode ────────────────────────────────────────────────────
  initCalibrationPoints();
  tft.fillScreen(TFT_BLACK);
  tft.setTextColor(TFT_YELLOW); tft.setTextDatum(MC_DATUM);
  tft.drawString("LANDSCAPE TOUCH CALIBRATION", SCR_W/2, SCR_H/2 - 20, 2);
  tft.setTextColor(TFT_WHITE);
  tft.drawString("Rotation = 1 (320x240)", SCR_W/2, SCR_H/2 + 10, 2);
  tft.drawString("แตะหน้าจอเพื่อเริ่ม...", SCR_W/2, SCR_H/2 + 40, 2);
  // รอกดเริ่ม
  while (!ts.touched()) { delay(50); }
  delay(300);
  drawCalTarget(0);
  return; // ออกจาก setup ไป loop() เลย
#else
  // ─── Normal Mode ────────────────────────────────────────────────────────
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("S.Mart POS", SCR_W/2, 110, 4);
  tft.setTextColor(TFT_CYAN);
  tft.drawString("Connecting Wi-Fi...", SCR_W/2, 150, 2);
  
  // 5. Connect to Saved Wi-Fi
  connectToSavedWifi();
#endif

  tft.setTextColor(WiFi.status() == WL_CONNECTED ? TFT_GREEN : TFT_RED);
  String disp = WiFi.status() == WL_CONNECTED ? "IP: " + wifiStatus : "WiFi OFFLINE (Touch SET to setup)";
  tft.drawString(disp, SCR_W/2, 185, 2);
  delay(800);

  if (WiFi.status() == WL_CONNECTED) {
    configTime(7 * 3600, 0, "pool.ntp.org", "time.nist.gov");
    fetchTickerData();
  }

  lastActivityTime = millis();
  renderMonitorScreen();
}

// ===== Loop =====
void loop() {
#if CAL_MODE
  // ─── Calibration Mode Loop — ไม่ทำอะไรอื่นเลย ───────────────────────────
  runCalibrationMode();
  delay(30);
  return;
#endif

  int tx, ty;
  if (readTouch(tx, ty)) {
    // 💡 Wake up screen immediately on touch
    bool wasOff = isScreenDimmed;
    wakeScreen();
    if (wasOff) {
      // แตะเพื่อปลุกหน้าจอขึ้นมา ไม่ให้ลั่นไปโดนปุ่มฟังก์ชันอื่นโดยไม่ได้ตั้งใจ
      delay(200);
      return;
    }
    Serial.printf("[TOUCH] x=%d y=%d\n", tx, ty);

    int tab = hitNavbar(tx, ty);
    if (tab >= 0) {
      beepTap();
      switch(tab) {
        case 0: currentMode = MODE_MONITOR_M1; activeStation = 1; renderMonitorScreen(); break;
        case 1: currentMode = MODE_MONITOR_M2; activeStation = 2; renderMonitorScreen(); break;
        case 2: currentMode = MODE_QUICK_QR_INPUT; quickAmountStr = ""; quickAmount = 0;
                renderQuickQrNumpad(); break;
        case 3: currentMode = MODE_SIGNATURE; renderSignaturePad(); break;
        case 4: currentMode = MODE_SETTINGS; renderSettingsScreen(); break;
      }
      delay(200);
    }
    else if (currentMode == MODE_QUICK_QR_INPUT) {
      handleNumpadTouch(tx, ty);
    }
    else if (currentMode == MODE_QUICK_QR_SHOW) {
      if (tx >= 244 && tx <= 320 && ty >= 34 && ty <= 240) {
        beepTap();
        currentMode = MODE_MONITOR_M1; renderMonitorScreen(); delay(200);
      }
    }
    else if (currentMode == MODE_MONITOR_M1 || currentMode == MODE_MONITOR_M2) {
      if (paymentType == "PROMPTPAY") {
        if (tx >= 246 && tx <= 320 && ty >= 36 && ty <= 176) {
          // 🟢 พี่ติกดยืนยันเงินเข้า
          beepSuccess();
          sendPaymentConfirmation();
          delay(400);
        } else if (tx >= 246 && tx <= 320 && ty >= 178 && ty <= 240) {
          // 🔙 กดยกเลิกกลับหน้า Monitor ปกติ
          beepTap();
          paymentType = "NONE";
          renderMonitorScreen();
          delay(200);
        }
      }
    }
    else if (currentMode == MODE_SIGNATURE) {
      int by = SCR_H - 46;
      if (ty >= by) {
        sigPrevX = -1; sigPrevY = -1;
        sigPrevBmpX = -1; sigPrevBmpY = -1;
        if (tx < SCR_W/2) {
          beepTap();
          clearSignatureBitmap();
          renderSignaturePad();
        } else {
          beepSuccess();
          sendSignatureToPOS();
        }
        delay(180);
      } else if (ty > NAV_H + 42) {
        int bmpX = constrain(tx, 0, SIG_BMP_W - 1);
        int bmpY = map(constrain(ty, 76, 270), 76, 270, 0, SIG_BMP_H - 1);

        bool newStroke = (sigPrevX < 0);
        if (!newStroke) {
          int dx = tx - sigPrevX, dy = ty - sigPrevY;
          if (dx*dx + dy*dy > 3600) newStroke = true;
        }
        if (!newStroke) {
          tft.drawLine(sigPrevX,   sigPrevY,   tx,   ty,   TFT_BLACK);
          tft.drawLine(sigPrevX+1, sigPrevY,   tx+1, ty,   TFT_BLACK);
          tft.drawLine(sigPrevX,   sigPrevY+1, tx,   ty+1, TFT_BLACK);
          drawBmpLine(sigPrevBmpX, sigPrevBmpY, bmpX, bmpY);
        } else {
          tft.fillCircle(tx, ty, 1, TFT_BLACK);
          markSignaturePixel(bmpX, bmpY);
        }
        sigPrevX = tx; sigPrevY = ty;
        sigPrevBmpX = bmpX; sigPrevBmpY = bmpY;
      }
    }
    else if (currentMode == MODE_SETTINGS) {
      handleSettingsTouch(tx, ty);
    }
    else if (currentMode == MODE_WIFI_SCAN) {
      handleWifiScanTouch(tx, ty);
    }
    else if (currentMode == MODE_WIFI_KEYBOARD) {
      handleWifiKeyboardTouch(tx, ty);
    }
  } else {
    if (currentMode == MODE_SIGNATURE) {
      sigPrevX = -1;
      sigPrevY = -1;
      sigPrevBmpX = -1;
      sigPrevBmpY = -1;
    }
  }

  // Polling POS status
  if (currentMode == MODE_MONITOR_M1 || currentMode == MODE_MONITOR_M2 || currentMode == MODE_SIGNATURE) {
    if (millis() - lastPollTime > POLL_INTERVAL) {
      lastPollTime = millis();
      fetchCashierStatus();
    }
  }

  // 🕒 อัปเดตนาฬิกา NTP และ Ticker เมื่ออยู่ในหน้า Idle Dashboard (ไม่มีบิลค้าง)
  if ((currentMode == MODE_MONITOR_M1 || currentMode == MODE_MONITOR_M2) && totalAmount <= 0.001 && paymentType == "NONE" && !isScreenDimmed) {
    static unsigned long lastClockTick = 0;
    if (millis() - lastClockTick > 1000) {
      lastClockTick = millis();
      struct tm timeinfo;
      if (getLocalTime(&timeinfo)) {
        char timeStr[16];
        sprintf(timeStr, "%02d:%02d:%02d", timeinfo.tm_hour, timeinfo.tm_min, timeinfo.tm_sec);
        tft.fillRect(6, 60, 150, 36, 0x10A2);
        tft.setTextColor(0x07FF); tft.setTextDatum(MC_DATUM);
        tft.drawString(timeStr, 81, 78, 6);
      }
    }
    if (millis() - lastTickerPollTime > TICKER_INTERVAL) {
      lastTickerPollTime = millis();
      fetchTickerData();
      renderIdleDashboard();
    }
  }

  // 🛡️ Auto Screen-Off Power Saver (1 นาที เมื่อไม่มีบิลและไม่มีการสัมผัส)
  if (!isScreenDimmed && totalAmount == 0.0 && (millis() - lastActivityTime > DIM_TIMEOUT)) {
    if (currentMode == MODE_MONITOR_M1 || currentMode == MODE_MONITOR_M2) {
      isScreenDimmed = true;
      setBacklight(BL_BRIGHT_DIM); // 0 = ปิดหน้าจอและ LCD สนิท 100%
      Serial.println("[POWER] Screen turned OFF after 1 min idle (no active bill)");
    }
  }

  static unsigned long lastPwrLog = 0;
  if (millis() - lastPwrLog > 15000) {
    lastPwrLog = millis();
    Serial.printf("[PWR_STATUS] dimmed=%d total=%.1f idleSec=%lu/60\n", isScreenDimmed, totalAmount, (millis() - lastActivityTime)/1000);
  }

  // Auto-timeout for signature screen (60s)
  if (currentMode == MODE_SIGNATURE && millis() - signStartTime > 60000) {
    currentMode = (activeStation == 1) ? MODE_MONITOR_M1 : MODE_MONITOR_M2;
    renderMonitorScreen();
  }

  delay(15);
}
