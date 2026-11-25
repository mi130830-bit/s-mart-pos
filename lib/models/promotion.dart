import 'dart:convert';

/// Advanced Promotion Model
class Promotion {
  final int id;
  final String name;
  final String type; // simple, buy_x_get_y, nth_item, bundle, tier, per_product
  final DateTime? startDate;
  final DateTime? endDate;
  final String? startTime; // "HH:mm"
  final String? endTime; // "HH:mm"
  final List<int> daysOfWeek; // 1=Mon, 7=Sun
  final bool memberOnly;
  final int priority;
  final bool isActive;

  // JSON Rules
  final Map<String, dynamic> conditions;
  final Map<String, dynamic> rewards;

  Promotion({
    required this.id,
    required this.name,
    this.type = 'simple',
    this.startDate,
    this.endDate,
    this.startTime,
    this.endTime,
    this.daysOfWeek = const [],
    this.memberOnly = false,
    this.priority = 0,
    this.isActive = true,
    this.conditions = const {},
    this.rewards = const {},
  });

  /// Stacking rule: 'exclusive' | 'stack_all' | 'stack_selected'
  String get stackMode {
    final raw = conditions['stack_mode']?.toString() ?? 'exclusive';
    if (raw == 'stack_all' || raw == 'stack_selected') return raw;
    return 'exclusive';
  }

  /// List of promotion IDs allowed when [stackMode] == 'stack_selected'
  List<int> get stackWithIds {
    final raw = conditions['stack_with_ids'];
    if (raw is! List) return const [];
    return raw
        .map((e) => int.tryParse(e.toString()) ?? 0)
        .where((id) => id > 0)
        .toList();
  }

  /// True when both promotions permit combining in the same bill.
  bool canStackWith(Promotion other) {
    if (id != 0 && id == other.id) return false;
    if (stackMode == 'exclusive' || other.stackMode == 'exclusive') {
      return false;
    }
    final thisAllowsOther = stackMode == 'stack_all' ||
        (stackMode == 'stack_selected' && stackWithIds.contains(other.id));
    final otherAllowsThis = other.stackMode == 'stack_all' ||
        (other.stackMode == 'stack_selected' &&
            other.stackWithIds.contains(id));
    return thisAllowsOther && otherAllowsThis;
  }

  bool get isValid {
    final now = DateTime.now();
    if (!isActive) return false;

    // Date Range
    if (startDate != null && now.isBefore(startDate!)) return false;
    if (endDate != null) {
      final effectiveEnd = (endDate!.hour == 0 &&
              endDate!.minute == 0 &&
              endDate!.second == 0)
          ? DateTime(
              endDate!.year, endDate!.month, endDate!.day, 23, 59, 59, 999)
          : endDate!;
      if (now.isAfter(effectiveEnd)) return false;
    }

    // Time Range (Simple string compare works for 24h format "HH:mm")
    if (startTime != null && endTime != null) {
      final nowTime =
          "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";
      if (nowTime.compareTo(startTime!) < 0 ||
          nowTime.compareTo(endTime!) > 0) {
        return false;
      }
    }

    // Days of Week
    if (daysOfWeek.isNotEmpty && !daysOfWeek.contains(now.weekday)) {
      return false;
    }

    return true;
  }

  Promotion copyWith({
    int? id,
    String? name,
    String? type,
    DateTime? startDate,
    DateTime? endDate,
    String? startTime,
    String? endTime,
    List<int>? daysOfWeek,
    bool? memberOnly,
    int? priority,
    bool? isActive,
    Map<String, dynamic>? conditions,
    Map<String, dynamic>? rewards,
  }) {
    return Promotion(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      daysOfWeek: daysOfWeek ?? this.daysOfWeek,
      memberOnly: memberOnly ?? this.memberOnly,
      priority: priority ?? this.priority,
      isActive: isActive ?? this.isActive,
      conditions: conditions ?? this.conditions,
      rewards: rewards ?? this.rewards,
    );
  }

  factory Promotion.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> parseJsonCol(dynamic val) {
      if (val == null) return {};
      if (val is Map) return Map<String, dynamic>.from(val);
      if (val is String && val.isNotEmpty) {
        try {
          final decoded = jsonDecode(val);
          if (decoded is Map) return Map<String, dynamic>.from(decoded);
        } catch (_) {}
      }
      return {};
    }

    var parsedConditions = parseJsonCol(json['conditions']);
    var parsedRewards = parseJsonCol(json['rewards']);

    // Backward-compatible fallback for legacy promotion rows where JSON columns are NULL
    if (parsedConditions.isEmpty && json['conditionType'] != null) {
      final legacyCondType = json['conditionType'].toString();
      final legacyCondVal =
          double.tryParse(json['conditionValue']?.toString() ?? '0') ?? 0.0;
      final eligibleIdsRaw = json['eligibleProductIds']?.toString() ?? '';
      final eligibleIds = eligibleIdsRaw
          .split(',')
          .map((e) => int.tryParse(e.trim()) ?? 0)
          .where((id) => id > 0)
          .toList();

      if (legacyCondType == 'totalSpend' && legacyCondVal > 0) {
        parsedConditions = {'min_spend': legacyCondVal};
      } else if (eligibleIds.isNotEmpty) {
        parsedConditions = {
          'target_products': eligibleIds,
          if (legacyCondVal > 0) 'min_qty': legacyCondVal,
        };
      }
    }

    if (parsedRewards.isEmpty && json['actionType'] != null) {
      final legacyActType = json['actionType'].toString();
      final legacyActVal =
          double.tryParse(json['actionValue']?.toString() ?? '0') ?? 0.0;
      if (legacyActType == 'discountAmount' && legacyActVal > 0) {
        parsedRewards = {
          'type': 'discount_amount',
          'discount_amount': legacyActVal,
        };
      } else if (legacyActType == 'discountPercent' && legacyActVal > 0) {
        parsedRewards = {
          'type': 'discount_percent',
          'discount_percent': legacyActVal,
        };
      }
    }

    return Promotion(
      id: int.tryParse(json['id'].toString()) ?? 0,
      name: json['name']?.toString() ?? '',
      type: json['type']?.toString() ?? 'simple',
      startDate: json['startDate'] != null
          ? DateTime.tryParse(json['startDate'].toString())
          : null,
      endDate: json['endDate'] != null
          ? DateTime.tryParse(json['endDate'].toString())
          : null,
      startTime: json['start_time']?.toString(),
      endTime: json['end_time']?.toString(),
      daysOfWeek: (json['days_of_week'] as String?)
              ?.split(',')
              .map((e) => int.tryParse(e.trim()) ?? 0)
              .where((e) => e > 0)
              .toList() ??
          [],
      memberOnly: (json['member_only'] == 1 || json['member_only'] == true),
      priority: int.tryParse(json['priority']?.toString() ?? '0') ?? 0,
      isActive: (json['isActive'] == 1 || json['isActive'] == true),
      conditions: parsedConditions,
      rewards: parsedRewards,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'startDate': startDate?.toIso8601String(),
      'endDate': endDate?.toIso8601String(),
      'start_time': startTime,
      'end_time': endTime,
      'days_of_week': daysOfWeek.join(','),
      'member_only': memberOnly ? 1 : 0,
      'priority': priority,
      'isActive': isActive ? 1 : 0,
      'conditions': jsonEncode(conditions),
      'rewards': jsonEncode(rewards),
    };
  }
}
