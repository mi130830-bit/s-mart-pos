part of 'membership_service.dart';

class MembershipException implements Exception {
  const MembershipException(this.statusCode, this.code, this.message);
  final int statusCode;
  final String code;
  final String message;
}

class MembershipActor {
  const MembershipActor({required this.id, required this.role});
  final String id;
  final String role;
}

class MembershipResult {
  const MembershipResult(this.httpStatus, this.data);
  final int httpStatus;
  final Map<String, dynamic> data;
}

class PairingSecret {
  const PairingSecret({required this.token, required this.hash});
  final String token;
  final String hash;
}

class MembershipSecurity {
  static const String currentPdpaVersion = '2026-12-01';
  static final RegExp _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  static String normalizeThaiPhone(String input) {
    var phone = input.replaceAll(RegExp(r'[\s\-().]'), '');
    if (phone.startsWith('+66')) phone = '0${phone.substring(3)}';
    if (phone.startsWith('66') && phone.length >= 10) {
      phone = '0${phone.substring(2)}';
    }
    if (!RegExp(r'^0[0-9]{8,9}$').hasMatch(phone)) {
      throw const MembershipException(
        400,
        'INVALID_PHONE',
        'Invalid Thai phone number',
      );
    }
    return phone;
  }

  static String validateRequestUuid(String input) {
    final value = input.trim();
    if (!RegExp(r'^[A-Za-z0-9._:-]{8,100}$').hasMatch(value)) {
      throw const MembershipException(
        400,
        'INVALID_REQUEST_ID',
        'Invalid request id',
      );
    }
    return value;
  }

  static String validateStrictRequestUuid(String input) {
    final value = input.trim().toLowerCase();
    if (!_uuid.hasMatch(value)) {
      throw const MembershipException(
        400,
        'INVALID_REQUEST_ID',
        'A valid requestUuid UUID is required',
      );
    }
    return value;
  }

  static String validateMemberName(String input) {
    final value = input.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (value.isEmpty ||
        value.length > 255 ||
        value.contains(RegExp(r'[\x00-\x1F\x7F]'))) {
      throw const MembershipException(
        400,
        'INVALID_NAME',
        'Invalid member name',
      );
    }
    return value;
  }

  static String? cleanOptionalText(String input, int maxLength) {
    final value = input.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (value.isEmpty) return null;
    if (value.length > maxLength ||
        value.contains(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'))) {
      throw const MembershipException(
        400,
        'INVALID_TEXT',
        'Invalid member text field',
      );
    }
    return value;
  }

  static String? validateOptionalThaiNationalId(String? input) {
    final raw = (input ?? '').trim();
    if (raw.isEmpty) return null;
    final cleaned = raw.replaceAll(RegExp(r'[\s\-]'), '');
    if (!RegExp(r'^[0-9]{13}$').hasMatch(cleaned)) {
      throw const MembershipException(
        400,
        'INVALID_NATIONAL_ID',
        'เลขบัตรประชาชนต้องเป็นตัวเลข 13 หลัก',
      );
    }
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      sum += int.parse(cleaned[i]) * (13 - i);
    }
    final checkDigit = (11 - (sum % 11)) % 10;
    if (checkDigit != int.parse(cleaned[12])) {
      throw const MembershipException(
        400,
        'INVALID_NATIONAL_ID',
        'เลขบัตรประชาชน 13 หลักไม่ถูกต้อง กรุณาตรวจสอบอีกครั้ง',
      );
    }
    return cleaned;
  }

  static String? maskNationalId(String? nationalId) {
    final cleaned = (nationalId ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (cleaned.isEmpty) return null;
    if (cleaned.length != 13) return '•-••••-•••••-••-•';
    return '${cleaned[0]}-XXXX-XXXXX-XX-${cleaned[12]}';
  }

  static ({bool accepted, String? version}) parsePdpaConsent(
    dynamic acceptedRaw,
    dynamic versionRaw,
  ) {
    if (acceptedRaw == false || acceptedRaw == 'false' || acceptedRaw == 0 || acceptedRaw == '0') {
      throw const MembershipException(
        400,
        'PDPA_REQUIRED',
        'กรุณายอมรับนโยบายคุ้มครองข้อมูลส่วนบุคคล (PDPA) ก่อนดำเนินการ',
      );
    }
    final accepted =
        acceptedRaw == true ||
        acceptedRaw == 'true' ||
        acceptedRaw == 1 ||
        acceptedRaw == '1';
    final cleanVersion = accepted
        ? (cleanOptionalText('${versionRaw ?? ''}', 32) ?? currentPdpaVersion)
        : null;
    return (accepted: accepted, version: cleanVersion);
  }

  static String maskPhone(String? phone) {
    final value = phone?.trim() ?? '';
    if (value.length < 4) return '***';
    return '***-***-${value.substring(value.length - 4)}';
  }

  static String maskMemberCode(String? memberCode) {
    final value = memberCode?.trim() ?? '';
    if (value.length <= 4) return '••••';
    return '••••-${value.substring(value.length - 4)}';
  }

  static String maskName(String? name) {
    final words = (name?.trim() ?? '')
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty);
    if (words.isEmpty) return '•••';
    return words
        .map((word) {
          final runes = word.runes.toList();
          if (runes.length <= 1) return '•';
          final first = String.fromCharCode(runes.first);
          final hiddenLength = (runes.length - 1).clamp(1, 4);
          return '$first${List.filled(hiddenLength, '•').join()}';
        })
        .join(' ');
  }

  static bool pairingPreviewAvailable({
    required String status,
    required DateTime? expiresAt,
    required DateTime now,
  }) => status == 'PENDING' && expiresAt != null && expiresAt.isAfter(now);

  static bool quickCreateReplayMatches(
    Map<String, String?> row, {
    required String normalizedPhone,
    required String name,
  }) {
    final customerId = int.tryParse(row['candidate_customer_id'] ?? '');
    return row['request_type'] == 'SELF_SIGNUP' &&
        (row['line_subject']?.isEmpty ?? true) &&
        row['normalized_phone'] == normalizedPhone &&
        row['line_display_name'] == name &&
        customerId != null &&
        customerId > 0;
  }

  static PairingSecret createPairingSecret({Random? random}) {
    final source = random ?? Random.secure();
    final bytes = List<int>.generate(24, (_) => source.nextInt(256));
    final token = base64UrlEncode(bytes).replaceAll('=', '');
    return PairingSecret(token: token, hash: hashToken(token));
  }

  static String hashToken(String token) =>
      sha256.convert(utf8.encode(token)).toString();

  static bool isExpired(DateTime expiresAt, DateTime now) =>
      !expiresAt.isAfter(now);

  static bool canApproveRole(String role) =>
      {'admin', 'manager', 'owner'}.contains(role.toLowerCase());

  static bool canApproveRequest({
    required String? requestType,
    required String? lineSubject,
  }) => requestType == 'RECOVERY' && (lineSubject?.trim().isNotEmpty ?? false);

  static String newRequestUuid({Random? random}) {
    final source = random ?? Random.secure();
    final bytes = List<int>.generate(16, (_) => source.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
