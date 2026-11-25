/// Unified Kedmanee Thai<->English keyboard conversion and barcode cleanup.
class KedmaneeKeyboard {
  KedmaneeKeyboard._();

  static const Map<String, String> thaiToEng = {
    'ๅ': '1', '/': '2', '-': '3', 'ภ': '4', 'ถ': '5', 'ุ': '6', 'ึ': '7',
    'ค': '8', 'ต': '9', 'จ': '0', 'ข': '-', 'ช': '=',
    'ๆ': 'q', 'ไ': 'w', 'ำ': 'e', 'พ': 'r', 'ะ': 't', 'ั': 'y', 'ี': 'u',
    'ร': 'i', 'น': 'o', 'ย': 'p', 'บ': '[', 'ล': ']', 'ฃ': '\\',
    'ฟ': 'a', 'ห': 's', 'ก': 'd', 'ด': 'f', 'เ': 'g', '้': 'h', '่': 'j',
    'า': 'k', 'ส': 'l', 'ว': ';', 'ง': '\'',
    'ผ': 'z', 'ป': 'x', 'แ': 'c', 'อ': 'v', 'ิ': 'b', 'ื': 'n', 'ท': 'm',
    'ม': ',', 'ใ': '.', 'ฝ': '/',
    '+': '!', '๑': '@', '๒': '#', '๓': '\$', '๔': '%', 'ู': '^', '฿': '&',
    '๕': '*', '๖': '(', '๗': ')', '๘': '_', '๙': '+',
    '๐': 'Q', '"': 'W', 'ฎ': 'E', 'ฑ': 'R', 'ธ': 'T', 'ํ': 'Y', '๊': 'U',
    'ณ': 'I', 'ฯ': 'O', 'ญ': 'P', 'ฐ': '{', ',': '}', 'ฅ': '|',
    'ฤ': 'A', 'ฆ': 'S', 'ฏ': 'D', 'โ': 'F', 'ฌ': 'G', '็': 'H', '๋': 'J',
    'ษ': 'K', 'ศ': 'L', 'ซ': ':', '.': '"',
    '(': 'Z', ')': 'X', 'ฉ': 'C', 'ฮ': 'V', 'ฺ': 'B', '์': 'N', '?': 'M',
    'ฒ': '<', 'ฬ': '>', 'ฦ': '?',
  };

  static const Map<String, String> engToThai = {
    '`': '_', '1': 'ๅ', '2': '/', '3': '-', '4': 'ภ', '5': 'ถ', '6': 'ุ',
    '7': 'ึ', '8': 'ค', '9': 'ต', '0': 'จ', '-': 'ข', '=': 'ช',
    '~': '๊', '!': '+', '@': '๛', '#': '๑', r'$': '๔', '%': '๕', '^': 'ู',
    '&': '฿', '*': '๖', '(': '๗', ')': '๘', '_': '๐', '+': '-',
    'q': 'ๆ', 'w': 'ไ', 'e': 'ำ', 'r': 'พ', 't': 'ะ', 'y': 'ั', 'u': 'ี',
    'i': 'ร', 'o': 'น', 'p': 'ย', '[': 'บ', ']': 'ล', '\\': 'ฃ',
    'Q': 'ๆ', 'W': 'ไ', 'E': 'ำ', 'R': 'พ', 'T': 'ะ', 'Y': 'ั', 'U': 'ี',
    'I': 'ร', 'O': 'น', 'P': 'ย', '{': 'ฐ', '}': ',', '|': 'ฅ',
    'a': 'ฟ', 's': 'ห', 'd': 'ก', 'f': 'ด', 'g': 'เ', 'h': '้', 'j': '่',
    'k': 'า', 'l': 'ส', ';': 'ว', "'": 'ง',
    'A': 'ฟ', 'S': 'ห', 'D': 'ก', 'F': 'ด', 'G': 'เ', 'H': '็', 'J': '๋',
    'K': 'ษ', 'L': 'ศ', ':': 'ซ', '"': 'ฆ',
    'z': 'ผ', 'x': 'ป', 'c': 'แ', 'v': 'อ', 'b': 'ิ', 'n': 'ื', 'm': 'ท',
    ',': 'ม', '.': 'ใ', '/': 'ฝ',
    'Z': 'ฌ', 'X': 'ญ', 'C': 'ฉ', 'V': 'ฎ', 'B': 'ฏ', 'N': 'ณ', 'M': 'ฒ',
    '<': 'ฑ', '>': 'ธ', '?': 'ํ',
  };

  static final RegExp _thaiRegex = RegExp(r'[\u0E00-\u0E7F]');
  static final RegExp _barcodeCandidateRegex = RegExp(r'^[0-9]{3,}$');

  static String convertThaiToEng(
    String input, {
    Map<String, String>? customMapping,
  }) {
    final map = customMapping ?? thaiToEng;
    final buffer = StringBuffer();
    for (int i = 0; i < input.length; i++) {
      final ch = input[i];
      buffer.write(map[ch] ?? ch);
    }
    return buffer.toString();
  }

  /// Converts a Kedmanee Thai-layout scanner string into ASCII only when the
  /// resulting string looks like a pure numeric barcode (>= 3 digits).
  static String? fixThaiBarcodeIfNumeric(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty || !_thaiRegex.hasMatch(trimmed)) return null;
    final converted = convertThaiToEng(trimmed).trim();
    if (_thaiRegex.hasMatch(converted)) return null;
    if (_barcodeCandidateRegex.hasMatch(converted)) return converted;
    return null;
  }

  static String convertEngToThai(String input) {
    final buffer = StringBuffer();
    for (int i = 0; i < input.length; i++) {
      final ch = input[i];
      buffer.write(engToThai[ch] ?? ch);
    }
    return buffer.toString();
  }

  static bool isLikelyWrongLang(String input) {
    if (input.trim().length < 2) return false;
    bool hasEnglish = false;
    bool hasThai = false;
    for (int i = 0; i < input.length; i++) {
      final code = input.codeUnitAt(i);
      if ((code >= 0x0041 && code <= 0x005A) ||
          (code >= 0x0061 && code <= 0x007A)) {
        hasEnglish = true;
      }
      if (code >= 0x0E00 && code <= 0x0E7F) {
        hasThai = true;
      }
    }
    return hasEnglish && !hasThai;
  }
}
