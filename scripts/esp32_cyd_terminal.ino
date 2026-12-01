/* ==============================================================================
   ESP32-2432S028R (CYD 2.8" HW-458) Hybrid POS Terminal — Dual Orientation
   Portrait (240x320) & Landscape (320x240) · Auto Touch Calibration
   M1/M2 Live Feed · QR PAY · Idle Dashboard (Clock+Gold+Weather) · Settings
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
#define BL_BRIGHT_DIM   30   // หรี่ไฟ Backlight ~12% สำหรับหน้าพักจอนาฬิกาขยับทุก 1 วิ

SPIClass myTouchSpi(VSPI);
XPT2046_Touchscreen ts(XPT2046_CS);   // polling, no IRQ
TFT_eSPI tft = TFT_eSPI();
Preferences prefs;

// --- Screen & Dual-Orientation Configuration ---
// isLandscape = false -> Portrait 240x320 (Default for vertical 3D case)
// isLandscape = true  -> Landscape 320x240
bool isLandscape = false;
int SCR_W = 240;
int SCR_H = 320;
#define NAV_H  34

// Touch Calibration Mode flag (ตั้งเป็น true เพื่อทดสอบ 9 จุด)
#define CAL_MODE false

// --- Calibrated Touch Constants ---
// 1. Landscape rotation=1: p.x->screenX, p.y->screenY (จิ้ม 9 จุด 2026-09-09)
#define LAND_CAL_RX_TOP     384   // rawX at screenX=0   (ซ้ายสุด)
#define LAND_CAL_RX_BOTTOM 3675   // rawX at screenX=320 (ขวาสุด)
#define LAND_CAL_RY_LEFT    597   // rawY at screenY=0   (บนสุด)
#define LAND_CAL_RY_RIGHT  3656   // rawY at screenY=240 (ล่างสุด)

// 2. Portrait rotation=0: axes swapped p.y->screenX, p.x->screenY
#define PORT_CAL_RY_LEFT   3656   // rawY at screenX=0   (ซ้ายสุดแนวตั้ง)
#define PORT_CAL_RY_RIGHT   597   // rawY at screenX=240 (ขวาสุดแนวตั้ง)
#define PORT_CAL_RX_TOP     384   // rawX at screenY=0   (บนสุดแนวตั้ง)
#define PORT_CAL_RX_BOTTOM 3675   // rawX at screenY=320 (ล่างสุดแนวตั้ง)

// --- Modes ---
enum TerminalMode {
  MODE_MONITOR,
  MODE_MONITOR_M1 = MODE_MONITOR,
  MODE_MONITOR_M2 = MODE_MONITOR,
  MODE_QUICK_QR_INPUT,
  MODE_QUICK_QR_SHOW,
  MODE_SIGNATURE,
  MODE_SETTINGS,
  MODE_WIFI_SCAN,
  MODE_WIFI_KEYBOARD
};
TerminalMode currentMode = MODE_MONITOR;
int activeStation = 2; // ล็อกกลุ่มเครื่อง MITI + MS (ไม่ยุ่ง M1 แคชเชียร์)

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

// --- Audio Feedback Helper (LEDC PWM → SC8002B Amplifier on GPIO 26) ---
// CYD HW-458 ใช้ Audio Amplifier SC8002B ซึ่งต้องการสัญญาณ PWM ไม่ใช่ tone() GPIO
#define AUDIO_PWM_RES  8  // 8-bit resolution (0-255)

void playBeep(int freq, int durationMs) {
  ledcAttach(BUZZER_PIN, freq, AUDIO_PWM_RES);
  ledcWrite(BUZZER_PIN, 128); // 50% duty cycle = เสียงดังสุด
  delay(durationMs);
  ledcWrite(BUZZER_PIN, 0);
  ledcDetach(BUZZER_PIN);
  pinMode(BUZZER_PIN, OUTPUT);
  digitalWrite(BUZZER_PIN, LOW);
}
void beepTap()     { playBeep(2200, 30); }
void beepSuccess() { playBeep(1800, 80); delay(60); playBeep(2800, 120); }
void beepAlert()   { playBeep(1200, 80); } // เสียงสั้น ไม่บล็อก loop

int ssX = 20, ssY = 40, ssDx = 9, ssDy = 7, ssPrevX = -1, ssPrevY = -1;
unsigned long lastSsTick = 0;

void renderMonitorScreen();

void setBacklight(uint8_t b) {
  tft.writecommand(b == 0 ? 0x28 : 0x29);
  if (b == 0 || b >= 255) {
    ledcDetach(TFT_BL_PIN);
    pinMode(TFT_BL_PIN, OUTPUT);
    digitalWrite(TFT_BL_PIN, b ? HIGH : LOW);
  } else {
    ledcAttach(TFT_BL_PIN, BL_PWM_FREQ, BL_PWM_RES);
    ledcWrite(TFT_BL_PIN, b);
  }
}

void wakeScreen() {
  lastActivityTime = millis();
  if (isScreenDimmed) {
    isScreenDimmed = false;
    ssPrevX = -1;
    setBacklight(BL_BRIGHT_FULL);
    if (currentMode == MODE_MONITOR_M1 || currentMode == MODE_MONITOR_M2) renderMonitorScreen();
  }
}

void tickScreensaver() {
  if (ssPrevX >= 0) tft.fillRect(ssPrevX, ssPrevY, 114, 28, TFT_BLACK);
  ssX += ssDx; ssY += ssDy;
  int maxX = SCR_W - 116, maxY = SCR_H - 30;
  if (ssX <= 2 || ssX >= maxX) { ssDx = -ssDx; ssX = constrain(ssX, 2, maxX); }
  if (ssY <= 2 || ssY >= maxY) { ssDy = -ssDy; ssY = constrain(ssY, 2, maxY); }
  struct tm ti;
  char buf[12] = "--:--:--";
  if (getLocalTime(&ti, 5)) sprintf(buf, "%02d:%02d:%02d", ti.tm_hour, ti.tm_min, ti.tm_sec);
  tft.setTextColor(0x05FF, TFT_BLACK);
  tft.setTextDatum(TL_DATUM);
  tft.drawString(buf, ssX, ssY, 4);
  ssPrevX = ssX; ssPrevY = ssY;
}

// --- POS Data & Idle Transition Tracking ---
float totalAmount    = 0.0;
float receivedAmount = 0.0;
float changeAmount   = 0.0;
int   itemCount      = 0;
String paymentType   = "NONE";
String customerName  = "-";
String serverQrPayload = "";
unsigned long orderCompletedTime = 0;
const unsigned long ORDER_COMPLETED_TIMEOUT = 60000; // 1 นาที (60 วินาที) โชว์ยอดบิลที่ชำระสำเร็จก่อนสลับไปหน้าพักจอ
bool isOrderCompleted = false;
bool completedDismissed = false;
String lastCompletedUpdatedAt = "";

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
void updateIdleClockDisplay();
void drawTopNavbar();
void syncPromptPayFromPOS();
void fetchCashierStatus();
void fetchTickerData();
void sendPaymentConfirmation();
void startWifiScan();
void connectToSavedWifi();
bool readTouchRaw(int &rx, int &ry, int &rz);

// --- Ticker Data (Gold + Weather + Rain) ---
float goldPrice = 0.0;
float weatherTemp = 0.0;
int weatherHumidity = 0;
int weatherRainProb = 0;
String weatherEmoji = "☀️";
String weatherLoc = "ท่าข้าม";
unsigned long lastTickerPollTime = 0;
const unsigned long TICKER_INTERVAL = 15000; // 15 วินาที
bool isPaymentConfirmed = false;
  
// ===== 9-Point Touch Calibration Mode (CAL_MODE) =====
#if CAL_MODE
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
  tft.drawFastHLine(tx - 15, ty, 30, TFT_YELLOW);
  tft.drawFastVLine(tx, ty - 15, 30, TFT_YELLOW);
  tft.fillCircle(tx, ty, 5, TFT_RED);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("CAL POINT: " + String(idx + 1) + "/9", SCR_W/2, 12, 2);
  tft.drawString(">>> กด/จิ้ม จุดนี้ <<<", SCR_W/2, SCR_H - 12, 2);
  calSampleCount = 0; calRawXSum = 0; calRawYSum = 0;
}

void runCalibrationMode() {
  if (calComplete) {
    if (millis() % 2000 < 50) {
      tft.fillScreen(TFT_BLACK);
      tft.setTextColor(TFT_GREEN); tft.setTextDatum(MC_DATUM);
      tft.drawString("CAL COMPLETE!", SCR_W/2, 20, 2);
      tft.setTextColor(TFT_WHITE);
      int minX = 9999, maxX = 0, minY = 9999, maxY = 0;
      for (int i = 0; i < 9; i++) {
        if (calPts[i].rawX < minX) minX = calPts[i].rawX;
        if (calPts[i].rawX > maxX) maxX = calPts[i].rawX;
        if (calPts[i].rawY < minY) minY = calPts[i].rawY;
        if (calPts[i].rawY > maxY) maxY = calPts[i].rawY;
      }
      Serial.printf("[CAL] Done! minX=%d maxX=%d minY=%d maxY=%d\n", minX, maxX, minY, maxY);
      tft.drawString("RX: " + String(minX) + " ~ " + String(maxX), SCR_W/2, 60, 2);
      tft.drawString("RY: " + String(minY) + " ~ " + String(maxY), SCR_W/2, 90, 2);
    }
    return;
  }

  int rx, ry, rz;
  if (readTouchRaw(rx, ry, rz)) {
    calRawXSum += rx;
    calRawYSum += ry;
    calSampleCount++;
    if (calSampleCount >= 8) {
      calPts[calIdx].rawX = calRawXSum / calSampleCount;
      calPts[calIdx].rawY = calRawYSum / calSampleCount;
      calPts[calIdx].done = true;
      Serial.printf("[CAL] Point %d: screenX=%d screenY=%d -> rawX=%d rawY=%d\n",
        calIdx+1, calPts[calIdx].screenX, calPts[calIdx].screenY,
        calPts[calIdx].rawX, calPts[calIdx].rawY);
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

// ===== Touch: Calibrated for both Portrait & Landscape =====
bool readTouch(int &sx, int &sy) {
  if (!ts.touched()) return false;
  TS_Point p = ts.getPoint();
  if (p.z < 250) return false;

  if (isLandscape) {
    // Landscape rotation=1: p.x->screenX, p.y->screenY
    sx = map(p.x, LAND_CAL_RX_TOP, LAND_CAL_RX_BOTTOM, 0, SCR_W);
    sy = map(p.y, LAND_CAL_RY_LEFT, LAND_CAL_RY_RIGHT, 0, SCR_H);
  } else {
    // Portrait rotation=0: axes swapped p.y->screenX, p.x->screenY
    sx = map(p.y, PORT_CAL_RY_LEFT, PORT_CAL_RY_RIGHT, 0, SCR_W);
    sy = map(p.x, PORT_CAL_RX_TOP,  PORT_CAL_RX_BOTTOM, 0, SCR_H);
  }

  sx = constrain(sx, 0, SCR_W - 1);
  sy = constrain(sy, 0, SCR_H - 1);
  return true;
}

// Raw touch reader สำหรับ Calibration Mode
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
  // Version 5, ECC=1 (Low) รองรับ payload ยาวสูงสุด ~106 chars
  // PromptPay payload ปกติ ~80-90 chars — version 3 Medium รองรับแค่ 47 ไม่พอ
  QRCode qr;
  uint8_t buf[qrcode_getBufferSize(5)];
  qrcode_initText(&qr, buf, 5, 1, payload.c_str());
  tft.fillRect(x0-4, y0-4, qr.size*scale+8, qr.size*scale+8, TFT_WHITE);
  for (uint8_t r = 0; r < qr.size; r++)
    for (uint8_t c = 0; c < qr.size; c++)
      tft.fillRect(x0+c*scale, y0+r*scale, scale, scale,
                   qrcode_getModule(&qr, c, r) ? TFT_BLACK : TFT_WHITE);
}


// ===== Navbar =====
void drawTopNavbar() {
  tft.fillRect(0, 0, SCR_W, NAV_H, 0x1207);
  String stationLabel = "M" + String(activeStation);
  const char* labels[] = {stationLabel.c_str(), "QR", "SIGN", "SET"};
  uint16_t activeColors[]   = {0x052A, 0xD400, 0x001F, 0x7BEF};
  uint16_t inactiveColors[] = {0x2124, 0x4220, 0x2110, 0x3186};
  bool active[] = {
    currentMode==MODE_MONITOR || currentMode==MODE_MONITOR_M1 || currentMode==MODE_MONITOR_M2,
    currentMode==MODE_QUICK_QR_INPUT || currentMode==MODE_QUICK_QR_SHOW,
    currentMode==MODE_SIGNATURE,
    currentMode==MODE_SETTINGS
  };
  int gap=3, tabW=(SCR_W - gap*5)/4;
  for (int i=0; i<4; i++) {
    int x = gap + i*(tabW+gap);
    tft.fillRoundRect(x, 4, tabW, 26, 4, active[i] ? activeColors[i] : inactiveColors[i]);
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawString(labels[i], x+tabW/2, 17, 2);
  }
}

int hitNavbar(int tx, int ty) {
  if (ty > 42) return -1;
  int gap=3, tabW=(SCR_W - gap*5)/4;
  for (int i=0; i<4; i++) {
    int x = gap + i*(tabW+gap);
    if (tx >= x && tx <= x+tabW) return i;
  }
  return -1;
}

// ===== 1. Monitor Screen =====
void renderMonitorScreen() {
  // ตรวจสอบเงื่อนไขตัดเข้าหน้า Idle Dashboard:
  // 1. ตะกร้าว่าง (total <= 0 และไม่มี QR) และไม่ได้อยู่ในช่วงโชว์เงินทอน 1 นาที (60 วินาที)
  // 2. บิลก่อนหน้าปิดสำเร็จไปแล้วเกิน 1 นาที (60 วินาที) (completedDismissed == true)
  bool orderExpired = (isOrderCompleted && (millis() - orderCompletedTime > ORDER_COMPLETED_TIMEOUT));
  bool isCartEmpty  = (totalAmount <= 0.001 && serverQrPayload.length() == 0);

  if (completedDismissed || (isCartEmpty && !isOrderCompleted) || orderExpired) {
    totalAmount = 0.0;
    paymentType = "NONE";
    serverQrPayload = "";
    isOrderCompleted = false;
    completedDismissed = true;
    renderIdleDashboard();
    return;
  }

  tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, 0x0841);
  drawTopNavbar();

  // ─── โหมด PROMPTPAY: แสดง QR Code และปุ่มยืนยันเงินเข้า ───
  if (paymentType == "PROMPTPAY" && serverQrPayload.length() > 0) {
    if (isLandscape) {
      // ── แนวนอน 320x240: แบ่งสัดส่วน 4:1 (ซ้าย QR+รายละเอียด, ขวาปุ่มยืนยันเงินเข้า) ──
      // Left Card (4/5 width: X=4..248, W=244, H=198)
      tft.fillRoundRect(4, 38, 244, 198, 6, TFT_WHITE);
      drawQrCode(serverQrPayload, 14, 44, 3);
      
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
      // 🟢 Big Green Button: [ CONFIRM PAY ] สำหรับพี่ติกดยืนยัน
      tft.fillRoundRect(252, 38, 64, 136, 6, 0x052A);
      tft.drawRoundRect(252, 38, 64, 136, 6, TFT_WHITE);
      tft.setTextDatum(MC_DATUM);
      tft.setTextColor(TFT_WHITE);
      tft.drawString("OK", 284, 56, 4);
      tft.drawString("PAID", 284, 88, 4);
      tft.setTextColor(TFT_YELLOW);
      tft.drawString("TAP", 284, 136, 2);

      // Cancel Button
      tft.fillRoundRect(252, 180, 64, 56, 6, 0x52AA);
      tft.setTextColor(TFT_WHITE);
      tft.drawString("BACK", 284, 208, 2);
    } else {
      // ── แนวตั้ง 240x320: จัดเรียงลงมาอย่างสง่างาม ชัดเจน สแกนง่าย ──
      // Top info header
      tft.fillRoundRect(6, 38, 228, 28, 4, 0x10A2);
      tft.setTextColor(0x07FF); tft.setTextDatum(ML_DATUM);
      tft.drawString("M" + String(activeStation) + " PromptPay", 12, 52, 2);
      tft.setTextColor(TFT_WHITE); tft.setTextDatum(MR_DATUM);
      String cName = customerName.length() > 9 ? customerName.substring(0, 8) + ".." : customerName;
      tft.drawString(cName, 226, 52, 2);

      // Center QR Frame (scale 3 = 111px, frame 128px centered at X=56)
      tft.fillRoundRect(54, 66, 132, 132, 6, TFT_WHITE);
      drawQrCode(serverQrPayload, 60, 72, 3);

      // Total Amount Card (Y=198, H=42, W=228, X=6)
      tft.fillRoundRect(6, 198, 228, 42, 6, 0x0210);
      tft.setTextColor(TFT_YELLOW); tft.setTextDatum(ML_DATUM);
      tft.drawString("TOTAL:", 14, 219, 2);
      tft.setTextColor(0x07E0); tft.setTextDatum(MR_DATUM);
      tft.drawString("B " + String(totalAmount, 2), 226, 219, 4);

      // 🟢 Big Green Button: [ CONFIRM PAY ] แถบเต็มความกว้าง (Y=244, H=42, W=228, X=6)
      tft.fillRoundRect(6, 244, 228, 42, 6, 0x052A);
      tft.drawRoundRect(6, 244, 228, 42, 6, TFT_WHITE);
      tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
      tft.drawString("[ CONFIRM PAY (TAP) ]", 120, 265, 2);

      // Cancel / Back Button (Y=290, H=26, W=140, X=50)
      tft.fillRoundRect(50, 290, 140, 26, 4, 0x52AA);
      tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
      tft.drawString("[ CANCEL / BACK ]", 120, 303, 2);
    }
  }
  // ─── โหมดปกติ (เงินสด หรือกำลังสแกนสินค้า) ───────────────────────────
  else {
    if (isLandscape) {
      // ── แนวนอน 320x240 (2 คอลัมน์) ──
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
    } else {
      // ── แนวตั้ง 240x320 (4 การ์ดซ้อนแถวแนวตั้ง) ──
      // Station Card (Y=38, H=48, W=228, X=6)
      tft.fillRoundRect(6, 38, 228, 48, 6, 0x2124);
      tft.setTextColor(activeStation==1 ? 0x07FF : 0xFD20);
      tft.setTextDatum(ML_DATUM);
      tft.drawString("Station M" + String(activeStation), 14, 52, 2);
      uint16_t wCol = (WiFi.status()==WL_CONNECTED) ? TFT_GREEN : TFT_RED;
      tft.fillCircle(136, 52, 5, wCol);
      tft.setTextColor(0xBDF7); tft.setTextDatum(MR_DATUM);
      String cName = customerName.length() > 10 ? customerName.substring(0, 9) + ".." : customerName;
      tft.drawString(cName, 226, 52, 2);
      tft.setTextColor(TFT_WHITE); tft.setTextDatum(ML_DATUM);
      tft.drawString("Items: " + String(itemCount) + " pcs", 14, 72, 2);
      tft.setTextColor(0x97FF); tft.setTextDatum(MR_DATUM);
      tft.drawString("Pay: " + paymentType, 226, 72, 2);

      // Total Card (Y=90, H=100, W=228, X=6)
      tft.fillRoundRect(6, 90, 228, 100, 6, 0x10A2);
      tft.setTextColor(0xBDF7); tft.setTextDatum(ML_DATUM);
      tft.drawString("TOTAL AMOUNT", 16, 106, 2);
      tft.setTextDatum(MC_DATUM);
      tft.setTextColor(0x07E0);
      int fs = (totalAmount >= 100000) ? 4 : (totalAmount >= 10000) ? 5 : 6;
      tft.drawString("B " + String(totalAmount, 2), 120, 150, fs);

      // Recv Card (Y=194, H=46, W=228, X=6)
      tft.fillRoundRect(6, 194, 228, 46, 6, 0x2946);
      tft.setTextColor(0x97FF); tft.setTextDatum(ML_DATUM);
      tft.drawString("RECEIVED", 16, 217, 2);
      tft.setTextColor(TFT_WHITE); tft.setTextDatum(MR_DATUM);
      tft.drawString("B " + String(receivedAmount, 2), 226, 217, 4);

      // Change Card (Y=244, H=46, W=228, X=6)
      tft.fillRoundRect(6, 244, 228, 46, 6, 0x39E7);
      tft.setTextColor(0x0210); tft.setTextDatum(ML_DATUM);
      tft.drawString("CHANGE", 16, 267, 2);
      tft.setTextColor(TFT_YELLOW); tft.setTextDatum(MR_DATUM);
      tft.drawString("B " + String(changeAmount, 2), 226, 267, 4);

      if (lastError.length() > 0) {
        tft.setTextColor(TFT_RED); tft.setTextDatum(MC_DATUM);
        tft.drawString(lastError, 120, 302, 1);
      }
    }
  }
}

// ===== Idle Dashboard (Clock + Weather + Rain Forecast + Gold XAU/USD) =====
void renderIdleDashboard() {
  tft.fillRect(0, NAV_H, SCR_W, SCR_H - NAV_H, 0x0841);
  drawTopNavbar();

  struct tm timeinfo;
  char timeStr[16] = "--:--:--";
  char dateStr[64] = "S.Mart Tha Kham";
  if (getLocalTime(&timeinfo)) {
    sprintf(timeStr, "%02d:%02d:%02d", timeinfo.tm_hour, timeinfo.tm_min, timeinfo.tm_sec);
    sprintf(dateStr, "%02d/%02d/%04d", timeinfo.tm_mday, timeinfo.tm_mon + 1, timeinfo.tm_year + 1900);
  }

  if (isLandscape) {
    // ─── Landscape 320x240 (2x2 Grid) ──────────────────────────────────────
    // Card 1: Clock & Date (X=4..158, W=154, H=94, Y=38)
    tft.fillRoundRect(4, 38, 154, 94, 6, 0x10A2);
    tft.setTextColor(0xBDF7); tft.setTextDatum(ML_DATUM);
    tft.drawString("NTP Clock", 12, 48, 1);
    tft.setTextColor(TFT_YELLOW); tft.setTextDatum(MR_DATUM);
    tft.drawString(dateStr, 150, 48, 1);
    tft.setTextColor(0x07FF); tft.setTextDatum(MC_DATUM);
    tft.drawString(timeStr, 81, 78, 6);
    tft.setTextColor(0xBDF7);
    tft.drawString("S.Mart Tha Kham", 81, 116, 2);

    // Card 2: Weather ท่าข้าม (X=4..158, W=154, H=96, Y=138)
    tft.fillRoundRect(4, 138, 154, 96, 6, 0x18C3);
    tft.setTextColor(TFT_CYAN); tft.setTextDatum(ML_DATUM);
    tft.drawString("Weather " + weatherLoc, 12, 148, 2);
    tft.setTextColor(0x07E0); tft.setTextDatum(MC_DATUM);
    tft.drawString(String(weatherTemp, 1) + " C", 52, 180, 4);
    tft.setTextColor(TFT_WHITE);
    tft.drawString(weatherEmoji, 120, 180, 4);
    tft.setTextColor(0xBDF7); tft.setTextDatum(ML_DATUM);
    tft.drawString("ความชื้น " + String(weatherHumidity) + "%", 12, 214, 2);

    // Card 3: XAU/USD Gold Spot (X=162..316, W=154, H=94, Y=38)
    tft.fillRoundRect(162, 38, 154, 94, 6, 0x2124);
    tft.setTextColor(0xFD20); tft.setTextDatum(ML_DATUM);
    tft.drawString("XAU/USD Gold", 170, 48, 2);
    tft.setTextColor(TFT_GREEN); tft.setTextDatum(MR_DATUM);
    tft.drawString("LIVE", 308, 48, 2);
    tft.setTextDatum(MC_DATUM);
    tft.setTextColor(TFT_YELLOW);
    if (goldPrice > 0) {
      tft.drawString("$" + String(goldPrice, 2), 239, 78, 4);
    } else {
      tft.drawString("Connecting...", 239, 78, 4);
    }
    tft.setTextColor(0xBDF7);
    tft.drawString("Forex Spot Gold", 239, 116, 2);

    // Card 4: Rain Forecast (ฝน) (X=162..316, W=154, H=96, Y=138)
    tft.fillRoundRect(162, 138, 154, 96, 6, 0x0B6D);
    tft.setTextColor(0x5DFF); tft.setTextDatum(ML_DATUM);
    tft.drawString("Rain Forecast", 170, 148, 2);
    tft.setTextDatum(MR_DATUM);
    if (weatherRainProb >= 70) {
      tft.setTextColor(TFT_RED); tft.drawString("High", 308, 148, 2);
    } else if (weatherRainProb >= 40) {
      tft.setTextColor(TFT_YELLOW); tft.drawString("Med", 308, 148, 2);
    } else {
      tft.setTextColor(TFT_GREEN); tft.drawString("Low", 308, 148, 2);
    }
    tft.setTextDatum(MC_DATUM);
    tft.setTextColor(weatherRainProb >= 50 ? TFT_YELLOW : 0x07FF);
    tft.drawString("Rain: " + String(weatherRainProb) + "%", 239, 180, 4);
    tft.setTextColor(0xBDF7);
    String rStatus = (weatherRainProb == 0) ? "No Rain Expected" :
                     (weatherRainProb >= 70) ? "High Rain Risk" :
                     (weatherRainProb >= 40) ? "Scattered Rain" : "Low Chance Rain";
    tft.drawString(rStatus, 239, 214, 2);
  }
  else {
    // ─── Portrait 240x320 (4 Vertical Cards ซ้อนแถว) ─────────────────────────
    // Card 1: Clock & Date (Y=38, H=64, W=228, X=6)
    tft.fillRoundRect(6, 38, 228, 64, 6, 0x10A2);
    tft.setTextColor(0xBDF7); tft.setTextDatum(ML_DATUM);
    tft.drawString("TIME", 14, 48, 1);
    tft.setTextDatum(MR_DATUM);
    tft.drawString("S.Mart Tha Kham", 226, 48, 1);
    tft.setTextColor(0x07FF); tft.setTextDatum(ML_DATUM);
    tft.drawString(timeStr, 14, 74, 4);
    tft.setTextColor(TFT_YELLOW); tft.setTextDatum(MR_DATUM);
    tft.drawString(dateStr, 226, 74, 2);

    // Card 2: Weather สภาพอากาศทั่วไป (Y=106, H=64, W=228, X=6)
    tft.fillRoundRect(6, 106, 228, 64, 6, 0x18C3);
    // แถวบน: หัวข้อ Weather + สถานะ
    tft.setTextColor(TFT_CYAN); tft.setTextDatum(ML_DATUM);
    tft.drawString("Weather " + weatherLoc, 14, 118, 2);
    tft.setTextColor(TFT_GREEN); tft.setTextDatum(MR_DATUM);
    tft.drawString("Current", 226, 118, 2);
    // แถวล่าง: อุณหภูมิ (ซ้าย) | ความชื้น (ขวา) — แยก Y ชัดเจน ไม่ชนกัน
    tft.fillRect(8, 132, 224, 34, 0x18C3); // ล้างพื้นที่แถวล่างก่อนวาด
    tft.setTextColor(0x07E0); tft.setTextDatum(ML_DATUM);
    tft.drawString(String(weatherTemp, 1) + " C", 14, 152, 4);
    tft.setTextColor(0xBDF7); tft.setTextDatum(MR_DATUM);
    tft.drawString(String(weatherHumidity) + "% RH", 226, 152, 2);

    // Card 3: Rain Forecast พยากรณ์ฝน (Y=174, H=64, W=228, X=6)
    tft.fillRoundRect(6, 174, 228, 64, 6, 0x0B6D);
    // แถวบน: หัวข้อ + ระดับความเสี่ยง
    tft.setTextColor(0x5DFF); tft.setTextDatum(ML_DATUM);
    tft.drawString("Rain Forecast", 14, 186, 2);
    tft.setTextDatum(MR_DATUM);
    if (weatherRainProb >= 70) {
      tft.setTextColor(TFT_RED); tft.drawString("High Risk", 226, 186, 2);
    } else if (weatherRainProb >= 40) {
      tft.setTextColor(TFT_YELLOW); tft.drawString("Moderate", 226, 186, 2);
    } else {
      tft.setTextColor(TFT_GREEN); tft.drawString("Low Chance", 226, 186, 2);
    }
    // แถวล่าง: % โอกาสฝน (ซ้าย) | คำอธิบาย (ขวา) — แยก Y ชัดเจน
    tft.fillRect(8, 200, 224, 34, 0x0B6D); // ล้างพื้นที่แถวล่างก่อนวาด
    tft.setTextColor(weatherRainProb >= 50 ? TFT_YELLOW : 0x07FF); tft.setTextDatum(ML_DATUM);
    tft.drawString(String(weatherRainProb) + "%", 14, 218, 4);
    tft.setTextColor(0xBDF7); tft.setTextDatum(MR_DATUM);
    String pRainText = (weatherRainProb == 0) ? "No Rain" :
                       (weatherRainProb >= 70) ? "Likely Rain" :
                       (weatherRainProb >= 40) ? "Scattered" : "Low Chance";
    tft.drawString(pRainText, 226, 218, 2);


    // Card 4: Gold Spot XAU/USD (Y=242, H=68, W=228, X=6)
    tft.fillRoundRect(6, 242, 228, 68, 6, 0x2124);
    tft.setTextColor(0xFD20); tft.setTextDatum(ML_DATUM);
    tft.drawString("XAU/USD Gold Spot", 14, 254, 2);
    tft.setTextColor(TFT_GREEN); tft.setTextDatum(MR_DATUM);
    tft.drawString("LIVE", 226, 254, 2);
    tft.setTextColor(TFT_YELLOW); tft.setTextDatum(ML_DATUM);
    if (goldPrice > 0) {
      tft.drawString("$" + String(goldPrice, 2), 14, 286, 4);
    } else {
      tft.drawString("Connecting...", 14, 286, 4);
    }
    tft.setTextColor(0xBDF7); tft.setTextDatum(MR_DATUM);
    tft.drawString("Forex Gold", 226, 286, 2);
  }
}

// ─── อัปเดตเฉพาะตัวเลขวินาทีของนาฬิกา NTP ทุกๆ 1 วินาที ไม่ต้องวาดใหม่ทั้งจอ ────
void updateIdleClockDisplay() {
  struct tm timeinfo;
  if (getLocalTime(&timeinfo)) {
    char timeStr[16];
    sprintf(timeStr, "%02d:%02d:%02d", timeinfo.tm_hour, timeinfo.tm_min, timeinfo.tm_sec);
    if (isLandscape) {
      tft.fillRect(6, 62, 150, 36, 0x10A2);
      tft.setTextColor(0x07FF); tft.setTextDatum(MC_DATUM);
      tft.drawString(timeStr, 81, 78, 6);
    } else {
      tft.fillRect(10, 58, 120, 32, 0x10A2);
      tft.setTextColor(0x07FF); tft.setTextDatum(ML_DATUM);
      tft.drawString(timeStr, 14, 74, 4);
    }
  }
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
  if (isLandscape) {
    // แสดงผลยืนยันบนฝั่งซ้ายของจอ แนวนอน
    tft.fillRoundRect(4, 38, 244, 198, 6, 0x0320); // Dark Green
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawString("CONFIRMED!", 126, 75, 4);
    tft.setTextColor(TFT_YELLOW);
    tft.drawString("B " + String(totalAmount, 2), 126, 115, 4);
    tft.setTextColor(0x07E0);
    tft.drawString("เงินเข้าเรียบร้อยแล้ว", 126, 155, 2);
    tft.drawString("กำลังพิมพ์สลิปที่แคชเชียร์...", 126, 185, 2);
  } else {
    // แสดงผลยืนยันเต็มหน้าจอ แนวตั้ง
    tft.fillRoundRect(6, 38, 228, 276, 6, 0x0320); // Dark Green
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawString("CONFIRMED!", 120, 80, 4);
    tft.setTextColor(TFT_YELLOW);
    tft.drawString("B " + String(totalAmount, 2), 120, 130, 4);
    tft.setTextColor(0x07E0);
    tft.drawString("เงินเข้าเรียบร้อยแล้ว", 120, 180, 2);
    tft.drawString("กำลังพิมพ์สลิปที่แคชเชียร์...", 120, 220, 2);
  }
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
      weatherRainProb = doc["weather"]["rainProb"] | 0;
      const char* em = doc["weather"]["emoji"] | "☀️";
      weatherEmoji = String(em);
      const char* loc = doc["weather"]["location"] | "ท่าข้าม";
      weatherLoc = String(loc);
      Serial.printf("[TICKER] Gold=%.1f Temp=%.1f Hum=%d Rain=%d%%\n", goldPrice, weatherTemp, weatherHumidity, weatherRainProb);
    }
  }
  http.end();
}

// ===== 2. Quick QR Numpad =====
void renderQuickQrNumpad() {
  tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, 0x18C3);
  drawTopNavbar();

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

  if (isLandscape) {
    // Left Card (4/5 width: X=4..248, W=244, H=198)
    tft.fillRoundRect(4, 38, 244, 198, 6, TFT_WHITE);
    drawQrCode(payload, 14, 44, 3);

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
  } else {
    // Portrait Quick QR Show
    tft.fillRoundRect(6, 38, 228, 28, 4, 0x10A2);
    tft.setTextColor(0x07FF); tft.setTextDatum(MC_DATUM);
    tft.drawString("PROMPTPAY - QUICK PAY", 120, 52, 2);

    // Center QR (scale 3 = 111px, frame 128px centered)
    tft.fillRoundRect(54, 66, 132, 132, 6, TFT_WHITE);
    drawQrCode(payload, 60, 72, 3);

    // Amount Box
    tft.fillRoundRect(6, 198, 228, 42, 6, 0x0210);
    tft.setTextColor(TFT_YELLOW); tft.setTextDatum(ML_DATUM);
    tft.drawString("AMOUNT:", 14, 219, 2);
    tft.setTextColor(0x07E0); tft.setTextDatum(MR_DATUM);
    tft.drawString("B " + String(quickAmount, 2), 226, 219, 4);

    // Close Button
    tft.fillRoundRect(6, 246, 228, 54, 6, 0x052A);
    tft.drawRoundRect(6, 246, 228, 54, 6, TFT_WHITE);
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawString("CLOSE / DONE", 120, 273, 4);
  }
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

  if (isLandscape) {
    // ─── Layout Landscape 320x240: 2 คอลัมน์ ───────────────────────────────
    const int colR = 165;            // เริ่มคอลัมน์ขวา
    const int colW = SCR_W - colR - 4; // ความกว้างคอลัมน์ขวา
    const int colLW = colR - 8;     // ความกว้างคอลัมน์ซ้าย
    const int y0 = NAV_H + 4;

    // ซ้าย: Wi-Fi Status
    tft.fillRoundRect(4, y0, colLW, 48, 5, 0x2124);
    tft.setTextColor(TFT_YELLOW); tft.setTextDatum(ML_DATUM);
    tft.drawString("Wi-Fi", 10, y0+8, 2);
    tft.setTextColor(0xBDF7);
    String ssidShort = currentSsid.length() > 14 ? currentSsid.substring(0,13)+"~" : currentSsid;
    tft.drawString(ssidShort, 10, y0+24, 2);
    tft.setTextColor(WiFi.status()==WL_CONNECTED ? TFT_GREEN : TFT_RED);
    String ipShort = WiFi.status()==WL_CONNECTED ? WiFi.localIP().toString() : "Disconnected";
    tft.drawString(ipShort, 10, y0+40, 2);

    // ซ้าย: การ์ดเลือก Station (M1 / M2 / M3)
    int byL_STA = y0 + 52;
    tft.fillRoundRect(4, byL_STA, colLW, 40, 5, 0x10A2);
    tft.setTextColor(TFT_YELLOW); tft.setTextDatum(ML_DATUM);
    tft.drawString("STA:", 8, byL_STA+20, 2);
    for (int s = 1; s <= 3; s++) {
      int bx = 46 + (s - 1) * 36;
      bool isCur = (activeStation == s);
      tft.fillRoundRect(bx, byL_STA+5, 32, 30, 4, isCur ? 0x052A : 0x2124);
      if (isCur) tft.drawRoundRect(bx, byL_STA+5, 32, 30, 4, TFT_WHITE);
      tft.setTextColor(isCur ? TFT_WHITE : 0x8410);
      tft.setTextDatum(MC_DATUM);
      tft.drawString("M" + String(s), bx + 16, byL_STA+20, 2);
    }

    // ซ้าย: ปุ่ม SCAN WIFI
    int byL1 = byL_STA + 44;
    tft.fillRoundRect(4, byL1, colLW, 32, 6, 0x053F);
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawString("SCAN WIFI", 4+colLW/2, byL1+16, 2);

    // ซ้าย: PromptPay display
    int byL2 = byL1 + 36;
    tft.fillRoundRect(4, byL2, colLW, 34, 5, 0x2124);
    tft.setTextColor(TFT_YELLOW); tft.setTextDatum(ML_DATUM);
    tft.drawString("PP: " + storePromptPay, 10, byL2+17, 2);

    // ขวา: ปุ่ม SYNC PROMPTPAY
    int byR1 = y0;
    tft.fillRoundRect(colR, byR1, colW, 32, 6, 0x0460);
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawString("SYNC PP", colR+colW/2, byR1+16, 2);

    // ขวา: ปุ่ม SET DEFAULT
    int byR2 = byR1 + 38;
    tft.fillRoundRect(colR, byR2, colW, 32, 6, 0xD400);
    tft.drawString("SET DEFAULT", colR+colW/2, byR2+16, 2);

    // ขวา: 🔄 ปุ่มสลับเป็นแนวตั้ง (PORTRAIT) สีม่วงเด่นชัด
    int byR_ROT = byR2 + 38;
    tft.fillRoundRect(colR, byR_ROT, colW, 36, 6, 0x780F); // Violet Purple
    tft.drawRoundRect(colR, byR_ROT, colW, 36, 6, TFT_WHITE);
    tft.drawString("TO PORTRAIT", colR+colW/2, byR_ROT+18, 2);

    // ขวา: ปุ่ม BACK
    int byR3 = SCR_H - 42;
    tft.fillRoundRect(colR, byR3, colW, 34, 6, 0x7BEF);
    tft.drawString("BACK", colR+colW/2, byR3+17, 2);
  }
  else {
    // ─── Layout Portrait 240x320: เรียงการ์ดและปุ่มแนวตั้ง ─────────────────
    // Wi-Fi Status card
    tft.fillRoundRect(6, 38, 228, 44, 6, 0x2124);
    tft.setTextColor(0xBDF7); tft.setTextDatum(ML_DATUM);
    String ssidShort = currentSsid.length() > 18 ? currentSsid.substring(0,17)+"~" : currentSsid;
    tft.drawString("SSID: " + ssidShort, 14, 48, 2);
    tft.setTextColor(WiFi.status()==WL_CONNECTED ? TFT_GREEN : TFT_RED);
    String ipStr = WiFi.status()==WL_CONNECTED ? "IP: " + WiFi.localIP().toString() : "STATUS: Disconnected";
    tft.drawString(ipStr, 14, 68, 2);

    // การ์ดเลือก Station (M1 / M2 / M3)
    tft.fillRoundRect(6, 86, 228, 42, 6, 0x10A2);
    tft.setTextColor(TFT_YELLOW); tft.setTextDatum(ML_DATUM);
    tft.drawString("STATION:", 12, 107, 2);
    for (int s = 1; s <= 3; s++) {
      int bx = 84 + (s - 1) * 48;
      bool isCur = (activeStation == s);
      tft.fillRoundRect(bx, 90, 44, 34, 4, isCur ? 0x052A : 0x2124);
      if (isCur) tft.drawRoundRect(bx, 90, 44, 34, 4, TFT_WHITE);
      tft.setTextColor(isCur ? TFT_WHITE : 0x8410);
      tft.setTextDatum(MC_DATUM);
      tft.drawString("M" + String(s), bx + 22, 107, 2);
    }

    // Button 1: SELECT WIFI (SCAN)
    tft.fillRoundRect(6, 132, 228, 32, 6, 0x053F); // Royal Blue
    tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
    tft.drawString("SELECT WIFI (SCAN)", 120, 148, 2);

    // Button 2: SYNC PROMPTPAY
    tft.fillRoundRect(6, 168, 228, 32, 6, 0x0460); // Green
    tft.drawString("SYNC PROMPTPAY", 120, 184, 2);

    // Button 3: 🔄 SWITCH TO LANDSCAPE (สลับเป็นแนวนอน) สีม่วงเด่นชัด
    tft.fillRoundRect(6, 204, 228, 34, 6, 0x780F); // Violet Purple
    tft.drawRoundRect(6, 204, 228, 34, 6, TFT_WHITE);
    tft.drawString("TO LANDSCAPE (แนวนอน)", 120, 221, 2);

    // PromptPay display
    tft.setTextColor(0xBDF7);
    tft.drawString("PP: " + storePromptPay, 120, 252, 2);

    // Back button
    tft.fillRoundRect(40, 272, 160, 34, 6, 0x7BEF);
    tft.setTextColor(TFT_WHITE);
    tft.drawString("BACK", 120, 289, 2);
  }
}

void handleSettingsTouch(int tx, int ty) {
  if (isLandscape) {
    const int colR  = 165;
    const int colW  = SCR_W - colR - 4;
    const int colLW = colR - 8;
    const int y0    = NAV_H + 4;
    int byL_STA = y0 + 52;
    int byL1    = byL_STA + 44;
    int byR1    = y0;
    int byR2    = byR1 + 38;
    int byR_ROT = byR2 + 38;
    int byR3    = SCR_H - 42;

    // ล็อกเฉพาะเครื่อง MITI + MS อัตโนมัติ (ไม่ให้สลับไป M1)
    if (tx >= 4 && tx <= 4+colLW && ty >= byL1 && ty <= byL1+32) {
      // SCAN WIFI
      beepTap();
      currentMode = MODE_WIFI_SCAN;
      startWifiScan();
    } else if (tx >= colR && tx <= colR+colW && ty >= byR1 && ty <= byR1+32) {
      // SYNC PROMPTPAY
      beepTap();
      tft.setTextDatum(MC_DATUM); tft.setTextColor(TFT_YELLOW);
      tft.drawString("Syncing...", colR+colW/2, byR1+16, 2);
      syncPromptPayFromPOS();
      renderSettingsScreen(); delay(200);
    } else if (tx >= colR && tx <= colR+colW && ty >= byR2 && ty <= byR2+32) {
      // SET DEFAULT PROMPTPAY
      beepTap();
      storePromptPay = "0622388730";
      prefs.putString("promptpay", storePromptPay);
      renderSettingsScreen(); delay(200);
    } else if (tx >= colR && tx <= colR+colW && ty >= byR_ROT && ty <= byR_ROT+36) {
      // 🔄 SWITCH TO PORTRAIT
      beepSuccess();
      prefs.putBool("is_landscape", false);
      tft.fillScreen(TFT_BLACK);
      tft.setTextColor(TFT_YELLOW); tft.setTextDatum(MC_DATUM);
      tft.drawString("Rebooting to PORTRAIT...", SCR_W/2, SCR_H/2, 2);
      delay(700);
      ESP.restart();
    } else if (tx >= colR && tx <= colR+colW && ty >= byR3 && ty <= byR3+34) {
      // BACK
      beepTap();
      currentMode = MODE_MONITOR;
      renderMonitorScreen(); delay(200);
    }
  } else {
    // ── Touch Handling ใน Portrait (240x320) — ล็อก MITI + MS อัตโนมัติ ──
    if (tx >= 6 && tx <= 234 && ty >= 132 && ty <= 164) {
      // SCAN WIFI
      beepTap();
      currentMode = MODE_WIFI_SCAN;
      startWifiScan();
    } else if (tx >= 6 && tx <= 234 && ty >= 168 && ty <= 200) {
      // SYNC PROMPTPAY
      beepTap();
      tft.setTextDatum(MC_DATUM); tft.setTextColor(TFT_YELLOW);
      tft.drawString("Syncing...", 120, 184, 2);
      syncPromptPayFromPOS();
      renderSettingsScreen(); delay(200);
    } else if (tx >= 6 && tx <= 234 && ty >= 204 && ty <= 238) {
      // 🔄 SWITCH TO LANDSCAPE
      beepSuccess();
      prefs.putBool("is_landscape", true);
      tft.fillScreen(TFT_BLACK);
      tft.setTextColor(TFT_YELLOW); tft.setTextDatum(MC_DATUM);
      tft.drawString("Rebooting to LANDSCAPE...", SCR_W/2, SCR_H/2, 2);
      delay(700);
      ESP.restart();
    } else if (tx >= 40 && tx <= 200 && ty >= 272 && ty <= 306) {
      // BACK
      beepTap();
      currentMode = MODE_MONITOR;
      renderMonitorScreen(); delay(200);
    }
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
  int kw = (SCR_W - 24) / 10;
  int kh = isLandscape ? 30 : 28;
  int gap = 2;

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
  int bwSpace = isLandscape ? 80 : 64;
  int bwConn  = isLandscape ? 84 : 74;
  int bwX     = isLandscape ? 48 : 38;

  tft.fillRoundRect(6, ky, bwSpace, 36, 6, 0x39E7);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("SPACE", 6 + bwSpace/2, ky + 18, 2);

  tft.fillRoundRect(10 + bwSpace, ky, bwConn, 36, 6, 0x052A);
  tft.drawString("CONNECT", 10 + bwSpace + bwConn/2, ky + 18, 2);

  tft.fillRoundRect(14 + bwSpace + bwConn, ky, bwX, 36, 6, 0x630C);
  tft.drawString("X", 14 + bwSpace + bwConn + bwX/2, ky + 18, 2);
}

void handleWifiKeyboardTouch(int tx, int ty) {
  int kw = (SCR_W - 24) / 10;
  int kh = isLandscape ? 30 : 28;
  int gap = 2;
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
      beepTap(); kbShift = !kbShift; renderWifiKeyboardScreen(); delay(180);
    } else if (tx >= 34 + 7 * (kw + gap)) {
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
    int bwSpace = isLandscape ? 80 : 64;
    int bwConn  = isLandscape ? 84 : 74;

    if (tx >= 6 && tx <= 6 + bwSpace) {
      // Space
      beepTap(); inputPassword += ' '; renderWifiKeyboardScreen(); delay(150);
    } else if (tx >= 10 + bwSpace && tx <= 10 + bwSpace + bwConn) {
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
    } else if (tx >= 14 + bwSpace + bwConn) {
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
  String url = String(BACKEND_HOST)+"/api/v1/cashier-feed/status";
  http.begin(url);
  http.setTimeout(1500);
  int code=http.GET();

  Serial.printf("[POLL] MITI/MS -> HTTP %d\n", code);

  if (code==200) {
    lastError="";
    String body=http.getString();

    StaticJsonDocument<256> filter;
    JsonObject mf = filter["machines"].createNestedObject();
    mf["machineId"] = true; mf["deviceKey"] = true;
    mf["total"] = true; mf["received"] = true; mf["change"] = true;
    mf["paymentType"] = true; mf["customerName"] = true; mf["qrPayload"] = true;
    mf["signatureRequired"] = true; mf["itemCount"] = true;
    mf["status"] = true; mf["updatedAt"] = true;

    DynamicJsonDocument doc(2048);
    if (deserializeJson(doc, body, DeserializationOption::Filter(filter))) {
      lastError="JSON err"; http.end(); return;
    }

    JsonObject chosen;
    int bestPrio = -1;
    String bestUpd = "";
    for (JsonObject m : doc["machines"].as<JsonArray>()) {
      int mId = m["machineId"] | 0;
      String dk = String((const char*)(m["deviceKey"] | ""));
      dk.toUpperCase();
      if (dk.indexOf("MITI") < 0 && dk.indexOf("MS") < 0 && !(dk.length() == 0 && mId == 2)) continue;
      bool sReq = m["signatureRequired"] | false;
      String st = String((const char*)(m["status"] | "IDLE"));
      float tot = m["total"] | 0.0f;
      String qr = String((const char*)(m["qrPayload"] | ""));
      String upd = String((const char*)(m["updatedAt"] | ""));
      int prio = (sReq || st == "SIGNING_REQUIRED") ? 3
               : (st == "PAYMENT_PROMPTPAY" || qr.length() > 0 || tot > 0.001 || st == "SCANNING") ? 2
               : (st == "COMPLETED" ? 1 : 0);
      if (prio > bestPrio || (prio == bestPrio && upd > bestUpd)) {
        bestPrio = prio; bestUpd = upd; chosen = m;
      }
    }

    if (chosen.isNull()) {
      lastSigReqState = false;
      if (currentMode == MODE_SIGNATURE) {
        currentMode = MODE_MONITOR;
        clearSignatureBitmap();
        renderMonitorScreen();
      }
      http.end();
      return;
    }

    int matchedId = chosen["machineId"] | 2;
    if (matchedId > 0) activeStation = matchedId;

    float nTotal=chosen["total"]|0.0f;
    float nRec=chosen["received"]|0.0f;
    float nChg=chosen["change"]|0.0f;
    String nPay=chosen["paymentType"]|"NONE";
    String nCust=chosen["customerName"]|"-";
    String nQr=chosen["qrPayload"]|"";
    bool sigReq=chosen["signatureRequired"]|false;
    int nItems=chosen["itemCount"]|0;
    const char* rawStatus = chosen["status"]|"IDLE";
    String nStatus = String(rawStatus);
    const char* rawUpdatedAt = chosen["updatedAt"]|"";
    String nUpdatedAt = String(rawUpdatedAt);

    // 1. ถ้ามีออเดอร์ใหม่เข้ามาจริง (มียอดเงิน > 0 หรือมี QR Code หรือสถานะ SCANNING/PAYMENT หรือคำสั่งขอลายเซ็น)
    if (nTotal > 0.001 || nQr.length() > 0 || nStatus == "SCANNING" || nStatus == "PAYMENT_PROMPTPAY" || sigReq || nStatus == "SIGNING_REQUIRED") {
      completedDismissed = false;
      isOrderCompleted = false;
    }

    // 2. ตรวจสอบสถานะ COMPLETED
    if (nStatus == "COMPLETED") {
      if (lastCompletedUpdatedAt.length() == 0) {
        // บูตเครื่องขึ้นมาแล้วเจอบิลเดิมที่สำเร็จไปนานแล้ว -> ไม่ต้องแสดง ให้เข้าหน้านาฬิกาทันที
        lastCompletedUpdatedAt = nUpdatedAt;
        completedDismissed = true;
        isOrderCompleted = false;
      } else if (nUpdatedAt != lastCompletedUpdatedAt) {
        // บิลใหม่เพิ่งชำระเงินสำเร็จสดๆ ร้อนๆ!
        lastCompletedUpdatedAt = nUpdatedAt;
        completedDismissed = false;
        isOrderCompleted = true;
        orderCompletedTime = millis();
      }
    } else {
      isOrderCompleted = false;
    }

    // 🚨 3. ตรวจจับคำสั่งขอลายเซ็น (ปลุกจอและเข้าหน้าเซ็นชื่อทันที ป้องกันโดนหน้าจอพักบล็อก)
    if (sigReq || nStatus == "SIGNING_REQUIRED") {
      completedDismissed = false;
      isOrderCompleted = false;
      wakeScreen();
      if (!lastSigReqState || currentMode != MODE_SIGNATURE) {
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
      lastSigReqState = false;
      if (currentMode == MODE_SIGNATURE) {
        currentMode = MODE_MONITOR;
        clearSignatureBitmap();
        renderMonitorScreen();
      }
    }

    // 4. ถ้าบิลนี้ถูก dismissed (หมดเวลาโชว์เงินทอน 1 นาทีแล้ว) และยังไม่มีบิลใหม่เข้ามา
    // ห้ามสลับกลับไปหน้าบิลเก่าเด็ดขาด! ให้คงหน้า Idle Dashboard ต่อไป (เว้นแต่มีคำสั่งขอลายเซ็น)
    if (completedDismissed && nTotal <= 0.001 && nQr.length() == 0 && !sigReq && nStatus != "SIGNING_REQUIRED") {
      http.end();
      return;
    }

    bool changed=(nTotal!=totalAmount||nPay!=paymentType||
                  nRec!=receivedAmount||nCust!=customerName||
                  nQr!=serverQrPayload);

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
    // HTTP error — อัปเดตแค่ข้อความ error ไม่ redraw ทั้งจอ (ป้องกันกระพริบ)
    String newErr = "HTTP " + String(code);
    if (newErr != lastError) {
      lastError = newErr;
      if (currentMode == MODE_MONITOR_M1 || currentMode == MODE_MONITOR_M2) {
        renderMonitorScreen();
      }
    }
  }
  http.end();
}

void sendSignatureToPOS() {
  if (sigPixelCount < 12) {
    beepAlert();
    tft.fillRect(16, SCR_H/2 - 20, SCR_W - 32, 40, 0xA800);
    tft.drawRect(16, SCR_H/2 - 20, SCR_W - 32, 40, TFT_YELLOW);
    tft.setTextDatum(MC_DATUM);
    tft.setTextColor(TFT_WHITE);
    tft.drawString("PLEASE SIGN FIRST!", SCR_W/2, SCR_H/2, 2);
    delay(650);
    renderSignaturePad();
    return;
  }
  if (WiFi.status()!=WL_CONNECTED) return;

  tft.fillRect(16, SCR_H/2 - 20, SCR_W - 32, 40, TFT_BLACK);
  tft.drawRect(16, SCR_H/2 - 20, SCR_W - 32, 40, TFT_YELLOW);
  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(TFT_YELLOW);
  tft.drawString("Sending Signature...", SCR_W/2, SCR_H/2, 2);

  String sigB64 = buildBmpBase64();

  HTTPClient http;
  http.begin(String(BACKEND_HOST)+"/api/v1/cashier-feed/signature");
  http.addHeader("Content-Type","application/json");
  http.setTimeout(4000);

  String body = "{\"machineId\":" + String(activeStation) + ",\"signature\":\"" + sigB64 + "\"}";
  int code = http.POST(body);
  Serial.printf("[SIGN] Sent to POS -> HTTP %d (pixels=%d)\n", code, sigPixelCount);
  http.end();

  clearSignatureBitmap();
  lastSigReqState = false;    // ✅ รีเซ็ตสถานะทันที เพื่อให้พร้อมรับการเซ็นชื่อบิลใหม่ 100%
  completedDismissed = true; // บิลเซ็นเสร็จสมบูรณ์

  currentMode = MODE_MONITOR;
  renderMonitorScreen();
}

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
  Serial.println("\n[POS] Booting CYD Terminal (Dual Orientation)...");

  // 1. Buzzer Setup (GPIO 26)
  pinMode(BUZZER_PIN, OUTPUT);
  beepTap();

  // 2. Preferences Storage & Orientation Setting
  prefs.begin("cyd_pos", false);
  storePromptPay = prefs.getString("promptpay", "0622388730");
  isLandscape    = prefs.getBool("is_landscape", false); // default false = Portrait
  activeStation  = 2; prefs.putInt("station", 2);       // ล็อก MITI + MS เท่านั้น
  currentMode    = MODE_MONITOR;

  // 3. TFT Display & Dynamic Dimensions
  tft.init();
  setBacklight(BL_BRIGHT_FULL);
  if (isLandscape) {
    SCR_W = 320;
    SCR_H = 240;
    tft.setRotation(1);
    Serial.println("[DISPLAY] Orientation: LANDSCAPE (320x240, Rot=1)");
  } else {
    SCR_W = 240;
    SCR_H = 320;
    tft.setRotation(0);
    Serial.println("[DISPLAY] Orientation: PORTRAIT (240x320, Rot=0)");
  }
  tft.fillScreen(TFT_BLACK);

  // 4. Touch SPI
  myTouchSpi.begin(XPT2046_CLK, XPT2046_MISO, XPT2046_MOSI, XPT2046_CS);
  ts.begin(myTouchSpi);

#if CAL_MODE
  initCalibrationPoints();
  tft.fillScreen(TFT_BLACK);
  tft.setTextColor(TFT_YELLOW); tft.setTextDatum(MC_DATUM);
  tft.drawString("TOUCH CALIBRATION", SCR_W/2, SCR_H/2 - 20, 2);
  tft.setTextColor(TFT_WHITE);
  tft.drawString(isLandscape ? "Landscape 320x240" : "Portrait 240x320", SCR_W/2, SCR_H/2 + 10, 2);
  tft.drawString("แตะหน้าจอเพื่อเริ่ม...", SCR_W/2, SCR_H/2 + 40, 2);
  while (!ts.touched()) { delay(50); }
  delay(300);
  drawCalTarget(0);
  return;
#else
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("S.Mart POS", SCR_W/2, SCR_H/2 - 30, 4);
  tft.setTextColor(TFT_CYAN);
  tft.drawString("Connecting Wi-Fi...", SCR_W/2, SCR_H/2 + 10, 2);
  
  connectToSavedWifi();
#endif

  tft.setTextColor(WiFi.status() == WL_CONNECTED ? TFT_GREEN : TFT_RED);
  String disp = WiFi.status() == WL_CONNECTED ? "IP: " + wifiStatus : "WiFi OFFLINE";
  tft.drawString(disp, SCR_W/2, SCR_H/2 + 45, 2);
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
  runCalibrationMode();
  delay(30);
  return;
#endif

  int tx, ty;
  if (readTouch(tx, ty)) {
    bool wasOff = isScreenDimmed;
    wakeScreen();
    if (wasOff) {
      delay(200);
      return;
    }
    Serial.printf("[TOUCH] x=%d y=%d\n", tx, ty);

    int tab = hitNavbar(tx, ty);
    if (tab >= 0) {
      beepTap();
      if (currentMode == MODE_SIGNATURE) {
        lastSigReqState = false;
        clearSignatureBitmap();
      }
      switch(tab) {
        case 0: 
          currentMode = MODE_MONITOR; 
          renderMonitorScreen(); 
          break;
        case 1: 
          currentMode = MODE_QUICK_QR_INPUT; 
          quickAmountStr = ""; 
          quickAmount = 0;
          renderQuickQrNumpad(); 
          break;
        case 2: 
          currentMode = MODE_SIGNATURE; 
          renderSignaturePad(); 
          break;
        case 3: 
          currentMode = MODE_SETTINGS; 
          renderSettingsScreen(); 
          break;
      }
      delay(200);
    }
    else if (currentMode == MODE_QUICK_QR_INPUT) {
      handleNumpadTouch(tx, ty);
    }
    else if (currentMode == MODE_QUICK_QR_SHOW) {
      if (isLandscape) {
        if (tx >= 244 && tx <= 320 && ty >= 34 && ty <= 240) {
          beepTap();
          currentMode = MODE_MONITOR; renderMonitorScreen(); delay(200);
        }
      } else {
        if (ty >= 246) {
          beepTap();
          currentMode = MODE_MONITOR; renderMonitorScreen(); delay(200);
        }
      }
    }
    else if (currentMode == MODE_MONITOR_M1 || currentMode == MODE_MONITOR_M2) {
      if (paymentType == "PROMPTPAY") {
        if (isLandscape) {
          if (tx >= 246 && tx <= 320 && ty >= 36 && ty <= 176) {
            // 🟢 พี่ติกดยืนยันเงินเข้า (Landscape)
            beepSuccess();
            sendPaymentConfirmation();
            delay(400);
          } else if (tx >= 246 && tx <= 320 && ty >= 178 && ty <= 240) {
            // 🔙 กดยกเลิกกลับหน้า Monitor ปกติ
            beepTap();
            paymentType = "NONE"; serverQrPayload = "";
            renderMonitorScreen();
            delay(200);
          }
        } else {
          // Portrait (240x320)
          if (ty >= 244 && ty <= 286) {
            // 🟢 พี่ติกดยืนยันเงินเข้า (Portrait)
            beepSuccess();
            sendPaymentConfirmation();
            delay(400);
          } else if (ty >= 290 && ty <= 320) {
            // 🔙 กดยกเลิกกลับหน้า Monitor ปกติ
            beepTap();
            paymentType = "NONE"; serverQrPayload = "";
            renderMonitorScreen();
            delay(200);
          }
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
        int maxY = by - 4;
        int bmpX = constrain(tx, 0, SIG_BMP_W - 1);
        int bmpY = map(constrain(ty, 76, maxY), 76, maxY, 0, SIG_BMP_H - 1);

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

  // ตรวจสอบการนับเวลาหมดอายุของบิลที่สำเร็จแล้ว (1 นาที / 60 วินาที) เพื่อสลับเข้าสู่ Idle Dashboard
  if (isOrderCompleted && (millis() - orderCompletedTime > ORDER_COMPLETED_TIMEOUT)) {
    if (currentMode == MODE_MONITOR_M1 || currentMode == MODE_MONITOR_M2) {
      totalAmount = 0.0;
      paymentType = "NONE";
      serverQrPayload = "";
      isOrderCompleted = false;
      completedDismissed = true;
      renderMonitorScreen();
    }
  }

  // 🕒 อัปเดตนาฬิกา NTP และ Ticker เมื่ออยู่ในหน้า Idle Dashboard (ไม่มีบิลค้าง)
  bool inIdle = ((currentMode == MODE_MONITOR_M1 || currentMode == MODE_MONITOR_M2) &&
                 ((totalAmount <= 0.001 && serverQrPayload.length() == 0) || completedDismissed) &&
                 !isOrderCompleted &&
                 !isScreenDimmed);
  if (inIdle) {
    static unsigned long lastClockTick = 0;

    // อัปเดต Ticker (weather/gold) ทุก 15 วิ → วาดใหม่ทั้งหน้า Idle
    if (millis() - lastTickerPollTime > TICKER_INTERVAL) {
      lastTickerPollTime = millis();
      lastClockTick = millis(); // reset clock tick เพื่อป้องกัน double-draw ทันทีหลัง full redraw
      fetchTickerData();
      renderIdleDashboard();
    }
    // อัปเดตนาฬิกา ทุก 1 วิ — เฉพาะตอนไม่ได้ทำ full redraw
    else if (millis() - lastClockTick > 1000) {
      lastClockTick = millis();
      updateIdleClockDisplay();
    }
  }

  // 🛡️ Screensaver หรี่ไฟ ~12% + นาฬิกาขยับเด้งทุก 1 วิ (หลังว่าง 1 นาที)
  if (!isScreenDimmed && totalAmount <= 0.001 && serverQrPayload.length() == 0 &&
      !isOrderCompleted && (millis() - lastActivityTime > DIM_TIMEOUT) &&
      (currentMode == MODE_MONITOR_M1 || currentMode == MODE_MONITOR_M2)) {
    isScreenDimmed = true;
    ssPrevX = -1;
    tft.fillScreen(TFT_BLACK);
    setBacklight(BL_BRIGHT_DIM);
    lastSsTick = 0;
  }
  if (isScreenDimmed && (millis() - lastSsTick >= 1000)) {
    lastSsTick = millis();
    tickScreensaver();
  }

  // Auto-timeout for signature screen (60s)
  if (currentMode == MODE_SIGNATURE && millis() - signStartTime > 60000) {
    clearSignatureBitmap();
    lastSigReqState = false; // ✅ รีเซ็ตสถานะเมื่อหมดเวลา
    currentMode = MODE_MONITOR;
    renderMonitorScreen();
  }

  delay(15);
}
