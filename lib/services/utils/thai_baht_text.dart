/// ฟังก์ชันและยูทิลิตี้แปลงจำนวนเงินตัวเลขเป็นตัวอักษรภาษาไทย (Thai Baht Text)
/// ถูกต้องตามหลักไวยากรณ์ของราชบัณฑิตยสภาและมาตรฐานการออกใบกำกับภาษีของกรมสรรพากร
class ThaiBahtText {
  static const List<String> _digits = [
    'ศูนย์',
    'หนึ่ง',
    'สอง',
    'สาม',
    'สี่',
    'ห้า',
    'หก',
    'เจ็ด',
    'แปด',
    'เก้า'
  ];

  static const List<String> _positions = [
    '',
    'สิบ',
    'ร้อย',
    'พัน',
    'หมื่น',
    'แสน'
  ];

  /// แปลงตัวเลขจำนวนเงินเป็นข้อความภาษาไทย
  /// เช่น 1250.00 -> "(หนึ่งพันสองร้อยห้าสิบบาทถ้วน)"
  /// 1250.50 -> "(หนึ่งพันสองร้อยห้าสิบบาทห้าสิบสตางค์)"
  /// 0.00 -> "(ศูนย์บาทถ้วน)"
  static String format(num amount, {bool wrapParentheses = true}) {
    // ปัดเศษทศนิยม 2 ตำแหน่งตามหลักคณิตศาสตร์การเงิน
    final double rounded = (amount * 100).round() / 100;
    if (rounded == 0) {
      final res = 'ศูนย์บาทถ้วน';
      return wrapParentheses ? '($res)' : res;
    }

    final isNegative = rounded < 0;
    final double absVal = rounded.abs();

    final int bahtPart = absVal.floor();
    final int satangPart = ((absVal - bahtPart) * 100).round();

    final buffer = StringBuffer();
    if (isNegative) buffer.write('ลบ');

    if (bahtPart == 0) {
      buffer.write('ศูนย์บาท');
    } else {
      buffer.write(_convertIntegerToThai(bahtPart));
      buffer.write('บาท');
    }

    if (satangPart == 0) {
      buffer.write('ถ้วน');
    } else {
      buffer.write(_convertSatangToThai(satangPart));
      buffer.write('สตางค์');
    }

    final result = buffer.toString();
    return wrapParentheses ? '($result)' : result;
  }

  /// แปลงเลขจำนวนเต็ม (รองรับถึงหลักแสนล้านล้าน)
  static String _convertIntegerToThai(int number) {
    if (number == 0) return 'ศูนย์';

    // แบ่งเป็นกลุ่มละ 6 หลัก (หลักล้าน)
    final groups = <String>[];
    String s = number.toString();
    while (s.length > 6) {
      groups.insert(0, s.substring(s.length - 6));
      s = s.substring(0, s.length - 6);
    }
    groups.insert(0, s);

    final sb = StringBuffer();
    final totalGroups = groups.length;

    for (int g = 0; g < totalGroups; g++) {
      final groupStr = groups[g];
      final groupNum = int.parse(groupStr);
      final isLastGroup = (g == totalGroups - 1);

      if (groupNum > 0) {
        // เช็คว่าหลักหน่วยเป็น 1 และไม่ใช่ตัวเลข 1 เดี่ยวๆ ของทั้งจำนวนหรือไม่
        final needEdForUnit = (number > 1);
        sb.write(_convertSixDigitBlock(groupStr, needEd: needEdForUnit && isLastGroup));
      }

      // ใส่ "ล้าน" ระหว่างกลุ่ม
      final remainingMillions = totalGroups - 1 - g;
      for (int m = 0; m < remainingMillions; m++) {
        if (m == 0 && groupNum > 0) {
          sb.write('ล้าน');
        }
      }
    }

    return sb.toString();
  }

  /// แปลงบล็อกตัวเลขไม่เกิน 6 หลัก
  static String _convertSixDigitBlock(String block, {bool needEd = false}) {
    final len = block.length;
    final sb = StringBuffer();

    for (int i = 0; i < len; i++) {
      final digit = int.parse(block[i]);
      final pos = len - 1 - i; // 0 = หน่วย, 1 = สิบ, 2 = ร้อย, ...

      if (digit == 0) continue;

      if (pos == 1) {
        // หลักสิบ
        if (digit == 1) {
          sb.write('สิบ');
        } else if (digit == 2) {
          sb.write('ยี่สิบ');
        } else {
          sb.write('${_digits[digit]}สิบ');
        }
      } else if (pos == 0) {
        // หลักหน่วย
        if (digit == 1) {
          if (len > 1 && int.parse(block) > 1) {
            sb.write('เอ็ด');
          } else if (needEd) {
            sb.write('เอ็ด');
          } else {
            sb.write('หนึ่ง');
          }
        } else {
          sb.write(_digits[digit]);
        }
      } else {
        // หลักร้อย พัน หมื่น แสน
        sb.write('${_digits[digit]}${_positions[pos]}');
      }
    }

    return sb.toString();
  }

  /// แปลงเศษสตางค์ 2 หลัก (1-99)
  static String _convertSatangToThai(int satang) {
    if (satang <= 0 || satang >= 100) return '';
    final s = satang.toString().padLeft(2, '0');
    final tens = int.parse(s[0]);
    final units = int.parse(s[1]);

    final sb = StringBuffer();
    if (tens > 0) {
      if (tens == 1) {
        sb.write('สิบ');
      } else if (tens == 2) {
        sb.write('ยี่สิบ');
      } else {
        sb.write('${_digits[tens]}สิบ');
      }
    }

    if (units > 0) {
      if (units == 1 && tens > 0) {
        sb.write('เอ็ด');
      } else {
        sb.write(_digits[units]);
      }
    }

    return sb.toString();
  }
}
