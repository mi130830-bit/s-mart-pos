/// Shared EMVCo PromptPay QR Payload generator used across POS Desktop and S-Link.
class PromptPayPayloadHelper {
  PromptPayPayloadHelper._();

  static String generatePayload(
    String target, {
    double? amount,
    bool strictPhoneValidation = false,
  }) {
    final digits = target.replaceAll(RegExp(r'[^0-9]'), '');

    final String targetType;
    final String formattedTarget;
    if (digits.length == 13 && !digits.startsWith('0066')) {
      targetType = '02'; // 13-digit Tax / Citizen ID
      formattedTarget = digits;
    } else if (!strictPhoneValidation && digits.length >= 13) {
      targetType = '02';
      formattedTarget = digits.substring(0, 13);
    } else {
      targetType = '01'; // Mobile phone
      formattedTarget = _normalizePhone(
        digits,
        strictValidation: strictPhoneValidation,
      );
    }

    final isDynamic = amount != null && amount > 0;
    final f00 = _f('00', '01');
    final f01 = _f('01', isDynamic ? '12' : '11');

    final merchantInfo = _serialize([
      _f('00', 'A000000677010111'),
      _f(targetType, formattedTarget),
    ]);
    final f29 = _f('29', merchantInfo);

    final f53 = _f('53', '764'); // THB
    final f58 = _f('58', 'TH');
    final f54 = isDynamic ? _f('54', amount.toStringAsFixed(2)) : '';

    final rawData = '$f00$f01$f29$f53$f54$f58';
    final dataWithCrcTag = '${rawData}6304';
    return '$dataWithCrcTag${_crc16(dataWithCrcTag)}';
  }

  static String _normalizePhone(
    String digits, {
    required bool strictValidation,
  }) {
    if (digits.length == 10 && digits.startsWith('0')) {
      return '0066${digits.substring(1)}';
    }
    if (digits.length == 11 && digits.startsWith('66')) {
      return '00$digits';
    }
    if (digits.length == 13 && digits.startsWith('0066')) {
      return digits;
    }
    if (!strictValidation) {
      var normalized = digits;
      if (normalized.startsWith('0')) {
        normalized = '66${normalized.substring(1)}';
      }
      return normalized.startsWith('00') ? normalized : '00$normalized';
    }
    throw const FormatException(
      'PromptPay phone must be 0xxxxxxxxx, +66xxxxxxxxx, or 66xxxxxxxxx',
    );
  }

  static String _f(String id, String value) =>
      '$id${value.length.toString().padLeft(2, '0')}$value';

  static String _serialize(List<String> fields) => fields.join('');

  /// CRC-16/CCITT-FALSE (Polynomial: 0x1021, Initial: 0xFFFF).
  static String _crc16(String data) {
    int crc = 0xFFFF;
    for (int i = 0; i < data.length; i++) {
      int x = (crc >> 8) ^ data.codeUnitAt(i);
      x ^= x >> 4;
      crc = (crc << 8) ^ (x << 12) ^ (x << 5) ^ x;
      crc &= 0xFFFF;
    }
    return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
  }
}
