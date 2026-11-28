class SpecialHoliday {
  static const String fullDay = 'FULL_DAY';
  static const String halfMorning = 'HALF_MORNING';
  static const String halfAfternoon = 'HALF_AFTERNOON';

  final int id;
  final DateTime date;
  final String name;
  final String holidayType;
  final DateTime createdAt;

  SpecialHoliday({
    required this.id,
    required this.date,
    required this.name,
    String holidayType = fullDay,
    required this.createdAt,
  }) : holidayType = normalizeType(holidayType);

  static String normalizeType(String? raw) {
    switch (raw?.trim().toUpperCase()) {
      case halfMorning:
      case 'HALF_DAY_MORNING':
        return halfMorning;
      case halfAfternoon:
      case 'HALF_DAY_AFTERNOON':
        return halfAfternoon;
      default:
        return fullDay;
    }
  }

  bool get isFullDay => holidayType == fullDay;
  bool get isHalfDay => !isFullDay;
  bool get isHalfMorning => holidayType == halfMorning;
  bool get isHalfAfternoon => holidayType == halfAfternoon;
  double get closedFraction => isFullDay ? 1.0 : 0.5;
  double get openFraction => isFullDay ? 0.0 : 0.5;

  String get dateKey =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  String get typeLabel => switch (holidayType) {
        halfMorning => 'ปิดครึ่งเช้า (เปิดบ่าย)',
        halfAfternoon => 'ปิดครึ่งบ่าย (เปิดเช้า)',
        _ => 'หยุดเต็มวัน',
      };

  String get shortLabel => switch (holidayType) {
        halfMorning => 'ปิดครึ่งเช้า',
        halfAfternoon => 'ปิดครึ่งบ่าย',
        _ => 'เต็มวัน',
      };

  factory SpecialHoliday.fromJson(Map<String, dynamic> json) {
    return SpecialHoliday(
      id: int.tryParse(json['id']?.toString() ?? '0') ?? 0,
      date: json['date'] != null ? DateTime.parse(json['date'].toString()) : DateTime.now(),
      name: json['name']?.toString() ?? '',
      holidayType: normalizeType(json['holiday_type']?.toString()),
      createdAt: json['created_at'] != null ? DateTime.parse(json['created_at'].toString()) : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'date': dateKey,
      'name': name,
      'holiday_type': holidayType,
      'created_at': createdAt.toIso8601String(),
    };
  }
}
