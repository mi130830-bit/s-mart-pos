/* ==============================================================================
   ESP32-2432S028R (CYD 2.8" HW-458) — Compact POS Companion v2
   Dedicated 2-in-1:
   1. QR PromptPay Generator (สำหรับรับเงินนอกระบบ / ส่งพัสดุ / บริการ)
   2. Digital Signature Pad (Auto-popup สำหรับเซ็นบิลเงินเชื่อจากระบบ POS)
   ============================================================================== */

#include <WiFi.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>
#include <TFT_eSPI.h>
#include <XPT2046_Touchscreen.h>
#include "qrcode.h"

// --- Configuration (Hardcoded) ---
const char* WIFI_SSID     = "Kankanda_2.4G";
const char* WIFI_PASSWORD = "0318066064";
const char* BACKEND_HOST  = "http://192.168.1.202:8080";
const String STORE_PROMPTPAY = "0622388730";
const int ACTIVE_STATION  = 1; // M1

// --- Hardware Pins (CYD 2.8" HW-458) ---
#define XPT2046_MOSI  32
#define XPT2046_MISO  39
#define XPT2046_CLK   25
#define XPT2046_CS    33
#define TFT_BL_PIN    21

// --- Display & Touch Config ---
const int SCR_W = 240;
const int SCR_H = 320;

// Portrait Calibrated Touch Constants
#define PORT_CAL_RY_LEFT   3656   // rawY at screenX=0   (ซ้ายสุดแนวตั้ง)
#define PORT_CAL_RY_RIGHT   597   // rawY at screenX=240 (ขวาสุดแนวตั้ง)
#define PORT_CAL_RX_TOP     384   // rawX at screenY=0   (บนสุดแนวตั้ง)
#define PORT_CAL_RX_BOTTOM 3675   // rawX at screenY=320 (ล่างสุดแนวตั้ง)

SPIClass myTouchSpi(VSPI);
XPT2046_Touchscreen ts(XPT2046_CS);
TFT_eSPI tft = TFT_eSPI();

// --- Terminal Modes ---
enum TerminalMode {
  MODE_STANDBY,       // หน้าหลัก โลโก้ร้าน + ปุ่มเริ่มสร้าง QR
  MODE_QR_INPUT,      // Numpad ใส่ยอดเงิน
  MODE_QR_SHOW,       // แสดง QR Code PromptPay ให้ลูกค้าสแกน
  MODE_SIGNATURE      // หน้าจอเซ็นชื่อดิจิทัล (Auto-popup จาก POS)
};
TerminalMode currentMode = MODE_STANDBY;

// --- Quick QR State ---
String quickAmountStr = "";
float  quickAmount    = 0.0;

// --- POS Data & Signature State ---
float totalAmount   = 0.0;
String customerName = "-";
bool lastSigReqState = false;
unsigned long signStartTime = 0;
unsigned long lastPollTime = 0;
const unsigned long POLL_INTERVAL = 2000;

// --- 1-bit Monochrome BMP Buffer (240x120) ---
#define SIG_BMP_W 240
#define SIG_BMP_H 120
#define SIG_ROW_BYTES 32
#define SIG_DATA_SIZE (SIG_BMP_H * SIG_ROW_BYTES)
#define SIG_BMP_TOTAL_SIZE (62 + SIG_DATA_SIZE)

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
void fetchPosStatus();
void sendSignatureToPOS();
void drawQrCode(String payload, int x0, int y0, int scale);
String generatePromptPayPayload(String target, float amount);
bool readTouch(int &sx, int &sy);

// ===== Touch Reading =====
bool readTouch(int &sx, int &sy) {
  if (!ts.touched()) return false;
  TS_Point p = ts.getPoint();
  if (p.z < 250) return false;

  // Portrait rotation=0: axes swapped p.y -> screenX, p.x -> screenY
  sx = map(p.y, PORT_CAL_RY_LEFT, PORT_CAL_RY_RIGHT, 0, SCR_W);
  sy = map(p.x, PORT_CAL_RX_TOP,  PORT_CAL_RX_BOTTOM, 0, SCR_H);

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
  // Version 5, ECC Low (1) -> รองรับสูงสุด 106 chars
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

  // BMP Header (14 bytes)
  header[0] = 0x42; header[1] = 0x4D; // "BM"
  uint32_t totalSize = SIG_BMP_TOTAL_SIZE;
  memcpy(&header[2], &totalSize, 4);
  uint32_t offset = 62;
  memcpy(&header[10], &offset, 4);

  // DIB Header (40 bytes)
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

// ==============================================================================
// 1. Screen: STANDBY (หน้าหลัก)
// ==============================================================================
void renderStandbyScreen() {
  tft.fillScreen(0x0841); // Dark navy background

  // Header Brand
  tft.fillRoundRect(8, 12, SCR_W - 16, 56, 8, 0x10A2);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("S.MART THA KHAM", SCR_W / 2, 30, 4);
  tft.setTextColor(TFT_YELLOW);
  tft.drawString("POS COMPANION v2", SCR_W / 2, 54, 2);

  // Center Tap Card (Big Button to start QR Pay)
  tft.fillRoundRect(12, 80, SCR_W - 24, 150, 10, 0x0460); // Forest Green
  tft.drawRoundRect(12, 80, SCR_W - 24, 150, 10, TFT_WHITE);

  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("QR PROMPTPAY", SCR_W / 2, 114, 4);
  tft.drawString("CREATE PAYMENT", SCR_W / 2, 142, 2);

  tft.fillRoundRect(28, 166, SCR_W - 56, 44, 8, TFT_WHITE);
  tft.setTextColor(0x03E0);
  tft.drawString("[ TAP TO PAY ]", SCR_W / 2, 188, 4);

  // Footer: Wi-Fi Status & Station Info
  tft.fillRoundRect(8, 242, SCR_W - 16, 68, 6, 0x18C3);
  tft.setTextDatum(ML_DATUM);
  tft.setTextColor(TFT_CYAN);
  tft.drawString("Station: M" + String(ACTIVE_STATION) + " (Online)", 20, 258, 2);

  uint16_t wCol = (WiFi.status() == WL_CONNECTED) ? TFT_GREEN : TFT_RED;
  tft.fillCircle(SCR_W - 24, 258, 5, wCol);

  tft.setTextColor(0xBDF7);
  tft.drawString("WiFi: " + String(WIFI_SSID), 20, 278, 2);
  tft.setTextColor(TFT_WHITE);
  tft.drawString("IP: " + wifiIp, 20, 296, 2);
}

// ==============================================================================
// 2. Screen: QR INPUT (ใส่ยอดเงิน)
// ==============================================================================
void renderQrInputScreen() {
  tft.fillScreen(0x0841);

  // Top Bar: Back button + Title
  tft.fillRoundRect(6, 6, 68, 30, 4, 0x52AA); // Gray back button
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("< BACK", 40, 21, 2);

  tft.setTextColor(TFT_YELLOW);
  tft.drawString("ENTER AMOUNT", 154, 21, 2);

  // Display Box
  tft.fillRoundRect(6, 42, SCR_W - 12, 38, 6, TFT_BLACK);
  tft.drawRoundRect(6, 42, SCR_W - 12, 38, 6, 0x4A69);
  tft.setTextColor(0x07E0); tft.setTextDatum(MR_DATUM);
  String dispAmt = (quickAmountStr.length() > 0) ? "B " + quickAmountStr : "B 0.00";
  tft.drawString(dispAmt, SCR_W - 16, 61, 4);

  // Quick Preset Chips (20, 50, 100, 500)
  int presets[] = {20, 50, 100, 500};
  int pw = (SCR_W - 12 - 12) / 4;
  int py = 86;
  for (int i = 0; i < 4; i++) {
    int px = 6 + i * (pw + 4);
    tft.fillRoundRect(px, py, pw, 26, 4, 0x2124);
    tft.setTextColor(0x07FF); tft.setTextDatum(MC_DATUM);
    tft.drawString(String(presets[i]), px + pw / 2, py + 13, 2);
  }

  // 3x4 Numpad
  const char* keys[4][3] = {
    {"1", "2", "3"},
    {"4", "5", "6"},
    {"7", "8", "9"},
    {"DEL", "0", "OK"}
  };
  int padTop = py + 32;
  int availH = SCR_H - padTop - 6;
  int bh = (availH - 12) / 4;
  int bw = (SCR_W - 12 - 8) / 3;

  for (int r = 0; r < 4; r++) {
    for (int c = 0; c < 3; c++) {
      int kx = 6 + c * (bw + 4);
      int ky = padTop + r * (bh + 4);

      uint16_t col = 0x3186; // Default key gray
      if (r == 3 && c == 0) col = 0xA800; // DEL red
      if (r == 3 && c == 2) col = 0x0460; // OK green

      tft.fillRoundRect(kx, ky, bw, bh, 6, col);
      tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
      tft.drawString(keys[r][c], kx + bw / 2, ky + bh / 2, 4);
    }
  }
}

void handleNumpadTouch(int tx, int ty) {
  // Check Back Button
  if (tx >= 6 && tx <= 74 && ty >= 6 && ty <= 36) {
    quickAmountStr = "";
    quickAmount = 0.0;
    currentMode = MODE_STANDBY;
    renderStandbyScreen();
    delay(200);
    return;
  }

  // Check Quick Presets (Y=86..112)
  int presets[] = {20, 50, 100, 500};
  int pw = (SCR_W - 12 - 12) / 4;
  int py = 86;
  if (ty >= py && ty <= py + 26) {
    int idx = (tx - 6) / (pw + 4);
    if (idx >= 0 && idx < 4) {
      quickAmount = presets[idx];
      quickAmountStr = String(presets[idx]);
      currentMode = MODE_QR_SHOW;
      renderQrShowScreen();
      delay(250);
      return;
    }
  }

  // Check Numpad Touch
  int padTop = py + 32;
  int availH = SCR_H - padTop - 6;
  int bh = (availH - 12) / 4;
  int bw = (SCR_W - 12 - 8) / 3;

  if (ty >= padTop) {
    int col = (tx - 6) / (bw + 4);
    int row = (ty - padTop) / (bh + 4);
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

      // Re-render input screen to update display box
      renderQrInputScreen();
      delay(180);
    }
  }
}

// ==============================================================================
// 3. Screen: QR SHOW (แสดง QR PromptPay)
// ==============================================================================
void renderQrShowScreen() {
  tft.fillScreen(0x0841);

  String payload = generatePromptPayPayload(STORE_PROMPTPAY, quickAmount);

  // Top header banner
  tft.fillRoundRect(6, 6, SCR_W - 12, 28, 4, 0x10A2);
  tft.setTextColor(0x07FF); tft.setTextDatum(MC_DATUM);
  tft.drawString("PROMPTPAY - S.MART", SCR_W / 2, 20, 2);

  // Center QR Frame (scale 3 = 111px, frame width 132 centered at X=54)
  tft.fillRoundRect(54, 40, 132, 132, 6, TFT_WHITE);
  drawQrCode(payload, 60, 46, 3);

  // Amount Box
  tft.fillRoundRect(6, 180, SCR_W - 12, 46, 6, 0x0210);
  tft.drawRoundRect(6, 180, SCR_W - 12, 46, 6, 0x07E0);
  tft.setTextColor(TFT_YELLOW); tft.setTextDatum(ML_DATUM);
  tft.drawString("TOTAL:", 16, 203, 2);
  tft.setTextColor(0x07E0); tft.setTextDatum(MR_DATUM);
  tft.drawString("B " + String(quickAmount, 2), SCR_W - 16, 203, 4);

  // Big Done / New Transaction Button
  tft.fillRoundRect(6, 234, SCR_W - 12, 44, 6, 0x0460); // Green button
  tft.drawRoundRect(6, 234, SCR_W - 12, 44, 6, TFT_WHITE);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("[ DONE / NEW TRANSACTION ]", SCR_W / 2, 256, 2);

  // Secondary Cancel button
  tft.fillRoundRect(6, 284, SCR_W - 12, 30, 4, 0x52AA);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("BACK TO HOME", SCR_W / 2, 299, 2);
}

// ==============================================================================
// 4. Screen: SIGNATURE PAD (Auto-Popup เมื่อมีบิลเงินเชื่อ)
// ==============================================================================
void renderSignaturePad() {
  clearSignatureBitmap();
  signStartTime = millis();

  tft.fillScreen(TFT_WHITE);

  // Top header bar
  tft.fillRect(0, 0, SCR_W, 46, 0x10A2);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(ML_DATUM);
  tft.drawString("Sign: " + customerName, 8, 14, 2);
  tft.setTextColor(TFT_YELLOW);
  tft.drawString("Total: B " + String(totalAmount, 2), 8, 32, 2);

  // Canvas guideline (dashed line)
  int lineY = SCR_H - 90;
  for (int x = 10; x < SCR_W - 10; x += 8) {
    tft.drawFastHLine(x, lineY, 4, 0xC618); // Light gray dash
  }

  // Bottom Buttons: CLEAR (left) & CONFIRM (right)
  int btnY = SCR_H - 44;
  int btnW = (SCR_W - 16) / 2;

  // Clear Button
  tft.fillRoundRect(6, btnY, btnW, 38, 6, 0xA800);
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("CLEAR", 6 + btnW / 2, btnY + 19, 2);

  // Confirm Button
  tft.fillRoundRect(10 + btnW, btnY, btnW, 38, 6, 0x052A);
  tft.drawString("CONFIRM", 10 + btnW + btnW / 2, btnY + 19, 2);
}

void sendSignatureToPOS() {
  if (WiFi.status() != WL_CONNECTED) return;

  // Overlay feedback
  tft.fillRect(16, SCR_H / 2 - 24, SCR_W - 32, 48, TFT_BLACK);
  tft.drawRect(16, SCR_H / 2 - 24, SCR_W - 32, 48, TFT_YELLOW);
  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(TFT_YELLOW);
  tft.drawString("SENDING SIGNATURE...", SCR_W / 2, SCR_H / 2, 2);

  String b64 = buildBmpBase64();
  if (b64.length() == 0) {
    currentMode = MODE_STANDBY;
    renderStandbyScreen();
    return;
  }

  HTTPClient http;
  http.begin(String(BACKEND_HOST) + "/api/v1/cashier-feed/signature");
  http.addHeader("Content-Type", "application/json");
  http.setTimeout(4000);

  DynamicJsonDocument doc(256);
  doc["signature"] = b64;
  doc["station"] = ACTIVE_STATION;
  doc["customerName"] = customerName;
  String reqBody;
  serializeJson(doc, reqBody);

  int code = http.POST(reqBody);
  http.end();

  clearSignatureBitmap();
  currentMode = MODE_STANDBY;
  renderStandbyScreen();
}

// ==============================================================================
// 5. Backend Status Polling (Auto-popup Signature Pad)
// ==============================================================================
void fetchPosStatus() {
  if (WiFi.status() != WL_CONNECTED) return;

  HTTPClient http;
  String url = String(BACKEND_HOST) + "/api/v1/cashier-feed/status/" + String(ACTIVE_STATION);
  http.begin(url);
  http.setTimeout(1500);
  int code = http.GET();

  if (code == 200) {
    String body = http.getString();
    DynamicJsonDocument doc(512);
    DeserializationError err = deserializeJson(doc, body);
    if (!err) {
      bool sigReq = doc["signatureRequired"] | false;
      float nTotal = doc["total"] | 0.0f;
      String nCust = doc["customerName"] | "-";

      // 🚨 Auto-popup Signature Pad: Edge trigger false -> true
      if (sigReq) {
        if (!lastSigReqState && currentMode != MODE_SIGNATURE) {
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
  Serial.println("\n[POS-CYD v2] Starting Companion Terminal...");

  // Backlight setup
  pinMode(TFT_BL_PIN, OUTPUT);
  digitalWrite(TFT_BL_PIN, HIGH);

  // TFT Display Setup
  tft.init();
  tft.setRotation(0); // Portrait 240x320
  tft.fillScreen(TFT_BLACK);

  // Touch SPI setup
  myTouchSpi.begin(XPT2046_CLK, XPT2046_MISO, XPT2046_MOSI, XPT2046_CS);
  ts.begin(myTouchSpi);

  // Boot Splash
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("S.Mart POS v2", SCR_W / 2, SCR_H / 2 - 20, 4);
  tft.setTextColor(TFT_CYAN);
  tft.drawString("Connecting Wi-Fi...", SCR_W / 2, SCR_H / 2 + 15, 2);

  WiFi.mode(WIFI_STA);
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

  renderStandbyScreen();
}

void loop() {
  int tx, ty;
  if (readTouch(tx, ty)) {
    // ── Mode 1: STANDBY ──
    if (currentMode == MODE_STANDBY) {
      // Tap anywhere on standby to open Quick QR Input
      currentMode = MODE_QR_INPUT;
      quickAmountStr = "";
      quickAmount = 0.0;
      renderQrInputScreen();
      delay(200);
    }
    // ── Mode 2: QR INPUT ──
    else if (currentMode == MODE_QR_INPUT) {
      handleNumpadTouch(tx, ty);
    }
    // ── Mode 3: QR SHOW ──
    else if (currentMode == MODE_QR_SHOW) {
      // Button: Done / New transaction (Y=234..278) or Back (Y=284..314)
      if (ty >= 230) {
        quickAmountStr = "";
        quickAmount = 0.0;
        currentMode = MODE_STANDBY;
        renderStandbyScreen();
        delay(200);
      }
    }
    // ── Mode 4: SIGNATURE ──
    else if (currentMode == MODE_SIGNATURE) {
      int btnY = SCR_H - 44;
      if (ty >= btnY) {
        sigPrevX = -1; sigPrevY = -1;
        sigPrevBmpX = -1; sigPrevBmpY = -1;
        if (tx < SCR_W / 2) {
          // Clear
          clearSignatureBitmap();
          renderSignaturePad();
        } else {
          // Confirm
          sendSignatureToPOS();
        }
        delay(200);
      } else if (ty > 48 && ty < btnY) {
        // Drawing stroke
        int bmpX = constrain(tx, 0, SIG_BMP_W - 1);
        int bmpY = map(constrain(ty, 48, btnY - 4), 48, btnY - 4, 0, SIG_BMP_H - 1);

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
    fetchPosStatus();
  }

  // Auto-timeout for signature screen (60s)
  if (currentMode == MODE_SIGNATURE && millis() - signStartTime > 60000) {
    currentMode = MODE_STANDBY;
    clearSignatureBitmap();
    renderStandbyScreen();
  }

  delay(15);
}
