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

SPIClass myTouchSpi(VSPI);
XPT2046_Touchscreen ts(XPT2046_CS);   // polling, no IRQ
TFT_eSPI tft = TFT_eSPI();
Preferences prefs;

// --- Screen (Portrait fixed 240x320) ---
#define SCR_W 240
#define SCR_H 320
#define NAV_H  34

// --- Calibrated Touch Constants (from 3x3 grid test) ---
// p.y → screenX,  p.x → screenY  (axes swapped!)
#define CAL_RY_LEFT   3800
#define CAL_RY_RIGHT   280
#define CAL_RX_TOP     120
#define CAL_RX_BOTTOM 3836

// --- Modes ---
enum TerminalMode {
  MODE_MONITOR_M1,
  MODE_MONITOR_M2,
  MODE_QUICK_QR_INPUT,
  MODE_QUICK_QR_SHOW,
  MODE_SIGNATURE,
  MODE_SETTINGS
};
TerminalMode currentMode = MODE_MONITOR_M1;
int activeStation = 1;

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

// ===== Forward Declarations =====
void renderMonitorScreen();
void renderQuickQrNumpad();
void renderQuickQrShow();
void renderSignaturePad();
void renderSettingsScreen();
void drawTopNavbar();
void syncPromptPayFromPOS();
void fetchCashierStatus();

// ===== Touch: Calibrated =====
bool readTouch(int &sx, int &sy) {
  if (!ts.touched()) return false;
  TS_Point p = ts.getPoint();
  if (p.z < 250) return false;
  // Portrait: axes swapped — p.y→X, p.x→Y
  sx = map(p.y, CAL_RY_LEFT, CAL_RY_RIGHT, 0, SCR_W);
  sy = map(p.x, CAL_RX_TOP,  CAL_RX_BOTTOM, 0, SCR_H);
  sx = constrain(sx, 0, SCR_W - 1);
  sy = constrain(sy, 0, SCR_H - 1);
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
  tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, 0x0841);
  drawTopNavbar();

  int cx = SCR_W/2;

  // Station badge
  tft.setTextColor(activeStation==1 ? 0x07FF : 0xFD20);
  tft.setTextDatum(ML_DATUM);
  tft.drawString("  Station M" + String(activeStation), 6, NAV_H+14, 2);

  // Wi-Fi status dot
  uint16_t wCol = (WiFi.status()==WL_CONNECTED) ? TFT_GREEN : TFT_RED;
  tft.fillCircle(SCR_W-10, NAV_H+10, 5, wCol);

  // Header card
  tft.fillRoundRect(6, NAV_H+26, SCR_W-12, 44, 6, 0x2124);
  tft.setTextColor(0xBDF7); tft.setTextDatum(ML_DATUM);
  tft.drawString("Cust: " + customerName, 14, NAV_H+38, 2);
  tft.drawString("Items: " + String(itemCount) + " pcs  " + paymentType, 14, NAV_H+56, 2);

  if (paymentType == "PROMPTPAY" && serverQrPayload.length() > 0) {
    // QR view
    tft.fillRoundRect(6, NAV_H+76, SCR_W-12, 194, 6, TFT_WHITE);
    drawQrCode(serverQrPayload, cx-44, NAV_H+84, 3);
    tft.setTextDatum(MC_DATUM);
    tft.setTextColor(0x03E0);
    tft.drawString("SCAN PROMPTPAY", cx, NAV_H+185, 2);
    tft.setTextColor(0xD000);
    tft.drawString("B " + String(totalAmount,2), cx, NAV_H+212, 4);
    tft.setTextColor(0x7BEF);
    tft.drawString(storePromptPay, cx, NAV_H+240, 1);
  } else {
    // Total
    tft.fillRoundRect(6, NAV_H+76, SCR_W-12, 110, 6, 0x10A2);
    tft.setTextDatum(ML_DATUM);
    tft.setTextColor(0xBDF7);
    tft.drawString("TOTAL AMOUNT", 14, NAV_H+92, 2);
    tft.setTextDatum(MC_DATUM);
    tft.setTextColor(0x07E0);
    // Choose font size based on value length
    int fs = (totalAmount >= 100000) ? 4 : (totalAmount >= 10000) ? 5 : 6;
    tft.drawString("B " + String(totalAmount,2), cx, NAV_H+148, fs);

    // Received
    tft.fillRoundRect(6, NAV_H+194, SCR_W-12, 40, 6, 0x2946);
    tft.setTextColor(0x97FF);
    tft.drawString("RECV  B" + String(receivedAmount,2), cx, NAV_H+214, 2);

    // Change (ปรับสีให้สว่างชัดเจน ไม่กลืนกับพื้นหลัง: กรอบสีเทาเข้มอมน้ำตาล + ข้อความสีเหลืองสด TFT_YELLOW)
    tft.fillRoundRect(6, NAV_H+240, SCR_W-12, 40, 6, 0x39E7); // กรอบสีเทาสว่างขึ้น (ชัดเจน)
    tft.setTextColor(TFT_YELLOW); // สีเหลืองสว่าง เด่นชัดเจนมาก ไม่กลืนกับพื้นดำ
    tft.drawString("CHANGE  B" + String(changeAmount,2), cx, NAV_H+260, 2);

    // Last error/status (small)
    if (lastError.length() > 0) {
      tft.setTextColor(TFT_RED);
      tft.drawString(lastError, cx, NAV_H+290, 1);
    }
  }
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
  tft.fillRect(0, NAV_H, SCR_W, SCR_H-NAV_H, TFT_WHITE);
  drawTopNavbar();
  int cx=SCR_W/2;
  String payload=generatePromptPayPayload(storePromptPay, quickAmount);
  drawQrCode(payload, cx-44, NAV_H+12, 3);
  int iy=NAV_H+12+87+10;
  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(0x0460); tft.drawString("SCAN TO PAY",cx,iy,2);
  tft.setTextColor(TFT_BLACK); tft.drawString("AMOUNT:",cx,iy+22,2);
  tft.setTextColor(0xD000); tft.drawString("B "+String(quickAmount,2),cx,iy+50,4);
  tft.setTextColor(0x7BEF); tft.drawString(storePromptPay,cx,iy+72,2);
  tft.fillRoundRect(cx-90,SCR_H-46,180,40,8,0x052A);
  tft.setTextColor(TFT_WHITE); tft.drawString("CLOSE / DONE",cx,SCR_H-26,2);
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
  int cx=SCR_W/2, bw=SCR_W-32;

  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("SETTINGS", cx, NAV_H+16, 4);

  // PromptPay box
  tft.fillRoundRect(8, NAV_H+36, SCR_W-16, 70, 6, 0x2A69);
  tft.setTextColor(TFT_WHITE);
  tft.drawString("PromptPay Number:", cx, NAV_H+54, 2);
  tft.setTextColor(0x07E0);
  tft.drawString(storePromptPay, cx, NAV_H+80, 4);

  // Wi-Fi info
  tft.setTextColor(WiFi.status()==WL_CONNECTED ? TFT_GREEN : TFT_RED);
  String ipStr = WiFi.status()==WL_CONNECTED ? WiFi.localIP().toString() : "No WiFi";
  tft.drawString(ipStr, cx, NAV_H+112, 2);

  // Sync from POS
  int by1=NAV_H+130;
  tft.fillRoundRect(16, by1, bw, 40, 6, 0x0460);
  tft.setTextColor(TFT_WHITE);
  tft.drawString("SYNC FROM POS", cx, by1+20, 2);

  // Set default PP
  int by2=by1+48;
  tft.fillRoundRect(16, by2, bw, 40, 6, 0xD400);
  tft.setTextColor(TFT_WHITE);
  tft.drawString("SET 0622388730", cx, by2+20, 2);

  // Back
  int by3=by2+56;
  tft.fillRoundRect(cx-60, by3, 120, 36, 6, 0x7BEF);
  tft.setTextColor(TFT_WHITE);
  tft.drawString("BACK", cx, by3+18, 2);
}

void handleSettingsTouch(int tx, int ty) {
  int cx=SCR_W/2, bw=SCR_W-32;
  int by1=NAV_H+130, by2=by1+48, by3=by2+56;

  if (tx>=16 && tx<=16+bw && ty>=by1 && ty<=by1+40) {
    tft.setTextDatum(MC_DATUM); tft.setTextColor(TFT_YELLOW);
    tft.drawString("Syncing...", cx, by1+20, 2);
    syncPromptPayFromPOS();
    renderSettingsScreen(); delay(250);
  } else if (tx>=16 && tx<=16+bw && ty>=by2 && ty<=by2+40) {
    storePromptPay="0622388730";
    prefs.putString("promptpay", storePromptPay);
    renderSettingsScreen(); delay(250);
  } else if (tx>=cx-60 && tx<=cx+60 && ty>=by3 && ty<=by3+36) {
    currentMode=MODE_MONITOR_M1;
    renderMonitorScreen(); delay(200);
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
void setup() {
  Serial.begin(115200);
  delay(200);
  Serial.println("\n[POS] Booting...");

  prefs.begin("cyd_pos", false);
  storePromptPay=prefs.getString("promptpay","0622388730");

  tft.init();
  tft.setRotation(0);   // Portrait
  tft.fillScreen(TFT_BLACK);

  myTouchSpi.begin(XPT2046_CLK, XPT2046_MISO, XPT2046_MOSI, XPT2046_CS);
  ts.begin(myTouchSpi);

  // Splash
  tft.setTextColor(TFT_WHITE); tft.setTextDatum(MC_DATUM);
  tft.drawString("S.Mart POS", SCR_W/2, 120, 4);
  tft.setTextColor(TFT_CYAN);
  tft.drawString("Connecting WiFi...", SCR_W/2, 160, 2);

  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  int retry=0;
  while (WiFi.status()!=WL_CONNECTED && retry<20) {
    delay(300); retry++;
    Serial.print(".");
  }

  if (WiFi.status()==WL_CONNECTED) {
    wifiStatus=WiFi.localIP().toString();
    tft.setTextColor(TFT_GREEN);
    tft.drawString("IP: "+wifiStatus, SCR_W/2, 190, 2);
    Serial.println("\n[WIFI] Connected: "+wifiStatus);
  } else {
    wifiStatus="OFFLINE";
    tft.setTextColor(TFT_RED);
    tft.drawString("WiFi FAILED - Offline mode", SCR_W/2, 190, 2);
    Serial.println("\n[WIFI] FAILED");
  }
  delay(800);

  renderMonitorScreen();
}

// ===== Loop =====
void loop() {
  int tx, ty;
  if (readTouch(tx, ty)) {
    Serial.printf("[TOUCH] x=%d y=%d\n", tx, ty);

    int tab=hitNavbar(tx, ty);
    if (tab>=0) {
      switch(tab) {
        case 0: currentMode=MODE_MONITOR_M1; activeStation=1; renderMonitorScreen(); break;
        case 1: currentMode=MODE_MONITOR_M2; activeStation=2; renderMonitorScreen(); break;
        case 2: currentMode=MODE_QUICK_QR_INPUT; quickAmountStr=""; quickAmount=0;
                renderQuickQrNumpad(); break;
        case 3: currentMode=MODE_SIGNATURE; renderSignaturePad(); break;
        case 4: currentMode=MODE_SETTINGS; renderSettingsScreen(); break;
      }
      delay(200);
    }
    else if (currentMode==MODE_QUICK_QR_INPUT) {
      handleNumpadTouch(tx,ty);
    }
    else if (currentMode==MODE_QUICK_QR_SHOW) {
      if (ty>=SCR_H-46) {
        currentMode=MODE_MONITOR_M1; renderMonitorScreen(); delay(200);
      }
    }
    else if (currentMode==MODE_SIGNATURE) {
      int by=SCR_H-46;
      if (ty>=by) {
        // buttons zone → reset stroke
        sigPrevX=-1; sigPrevY=-1;
        sigPrevBmpX=-1; sigPrevBmpY=-1;
        if (tx<SCR_W/2) {
          clearSignatureBitmap();
          renderSignaturePad();
        } else {
          sendSignatureToPOS();
        }
        delay(180);
      } else if (ty>NAV_H+42) {
        int bmpX = constrain(tx, 0, SIG_BMP_W - 1);
        int bmpY = map(constrain(ty, 76, 270), 76, 270, 0, SIG_BMP_H - 1);

        // Signature area: draw thick connected lines
        // If jump is too large → new stroke (finger lifted)
        bool newStroke = (sigPrevX < 0);
        if (!newStroke) {
          int dx = tx - sigPrevX, dy = ty - sigPrevY;
          if (dx*dx + dy*dy > 3600) newStroke = true;  // > 60px gap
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
    else if (currentMode==MODE_SETTINGS) {
      handleSettingsTouch(tx,ty);
    }
  } else {
    // นิ้วยกออกจากหน้าจอ → รีเซ็ตจุดเริ่มต้นของเส้น เพื่อไม่ให้ลากเส้นเชื่อมข้ามกัน
    if (currentMode == MODE_SIGNATURE) {
      sigPrevX = -1;
      sigPrevY = -1;
      sigPrevBmpX = -1;
      sigPrevBmpY = -1;
    }
  }

  // Polling (ทำงานทั้งในโหมด Monitor และ Signature เพื่อรับรู้การยกเลิกบิล)
  if (currentMode==MODE_MONITOR_M1||currentMode==MODE_MONITOR_M2||currentMode==MODE_SIGNATURE) {
    if (millis()-lastPollTime > POLL_INTERVAL) {
      lastPollTime=millis();
      fetchCashierStatus();
    }
  }

  // Auto-timeout: ถ้าเปิดหน้าเซ็นชื่อทิ้งไว้นานเกิน 60 วินาที ให้กลับหน้าจอ Monitor อัตโนมัติ
  if (currentMode == MODE_SIGNATURE && millis() - signStartTime > 60000) {
    currentMode = (activeStation == 1) ? MODE_MONITOR_M1 : MODE_MONITOR_M2;
    renderMonitorScreen();
  }

  delay(15);
}
