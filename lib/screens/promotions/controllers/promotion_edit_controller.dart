import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../models/promotion.dart';
import '../../../repositories/product_repository.dart';
import '../../../repositories/promotion_repository.dart';

/// User-friendly template modes on the Promotion Edit Screen.
enum PromoPreset {
  buyXGetY('buy_x_get_y', 'ซื้อ X แถม Y', 'เช่น ซื้อ 1 แถม 1, ซื้อ 5 แถม 1'),
  nthItem('nth_item', 'ชิ้นที่ 2 ลดราคา', 'เช่น ซื้อ 2 ชิ้น ชิ้นที่ 2 ลด 50% / ราคาพิเศษ'),
  minSpend('min_spend', 'ซื้อครบ X ลดทั้งบิล', 'เช่น ซื้อครบ 1,000 ลด 100 หรือลด %'),
  targetProducts('target_products', 'ลดเฉพาะสินค้า', 'ลดเป็นบาทหรือ % เฉพาะรายการที่เลือก');

  final String key;
  final String title;
  final String subtitle;
  const PromoPreset(this.key, this.title, this.subtitle);
}

class PromotionEditState {
  final PromoPreset preset;
  final bool memberOnly;
  final bool sameItemAsCondition; // For 1-for-1 / same SKU free
  final List<int> conditionProductIds;
  final List<int> rewardProductIds;
  final String discountMode; // 'discount_amount' | 'discount_percent' | 'special_price'
  final bool repeatable;
  final bool stepRepeat; // For min_spend: repeat every X baht
  final bool discountPerUnit; // For target_products: discount per unit vs flat
  final String stackMode; // 'exclusive' | 'stack_all' | 'stack_selected'
  final List<int> stackWithIds;
  final List<Promotion> otherPromotions;
  final Map<int, String> productNames;
  final DateTime? startDate;
  final DateTime? endDate;
  final TimeOfDay? startTime;
  final TimeOfDay? endTime;
  final List<int> daysOfWeek;
  final bool isSaving;
  final String? errorMessage;

  PromotionEditState({
    this.preset = PromoPreset.buyXGetY,
    this.memberOnly = false,
    this.sameItemAsCondition = true,
    this.conditionProductIds = const [],
    this.rewardProductIds = const [],
    this.discountMode = 'discount_amount',
    this.repeatable = true,
    this.stepRepeat = false,
    this.discountPerUnit = false,
    this.stackMode = 'exclusive',
    this.stackWithIds = const [],
    this.otherPromotions = const [],
    this.productNames = const {},
    this.startDate,
    this.endDate,
    this.startTime,
    this.endTime,
    this.daysOfWeek = const [],
    this.isSaving = false,
    this.errorMessage,
  });

  PromotionEditState copyWith({
    PromoPreset? preset,
    bool? memberOnly,
    bool? sameItemAsCondition,
    List<int>? conditionProductIds,
    List<int>? rewardProductIds,
    String? discountMode,
    bool? repeatable,
    bool? stepRepeat,
    bool? discountPerUnit,
    String? stackMode,
    List<int>? stackWithIds,
    List<Promotion>? otherPromotions,
    Map<int, String>? productNames,
    DateTime? startDate,
    bool clearStartDate = false,
    DateTime? endDate,
    bool clearEndDate = false,
    TimeOfDay? startTime,
    bool clearStartTime = false,
    TimeOfDay? endTime,
    bool clearEndTime = false,
    List<int>? daysOfWeek,
    bool? isSaving,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PromotionEditState(
      preset: preset ?? this.preset,
      memberOnly: memberOnly ?? this.memberOnly,
      sameItemAsCondition: sameItemAsCondition ?? this.sameItemAsCondition,
      conditionProductIds: conditionProductIds ?? this.conditionProductIds,
      rewardProductIds: rewardProductIds ?? this.rewardProductIds,
      discountMode: discountMode ?? this.discountMode,
      repeatable: repeatable ?? this.repeatable,
      stepRepeat: stepRepeat ?? this.stepRepeat,
      discountPerUnit: discountPerUnit ?? this.discountPerUnit,
      stackMode: stackMode ?? this.stackMode,
      stackWithIds: stackWithIds ?? this.stackWithIds,
      otherPromotions: otherPromotions ?? this.otherPromotions,
      productNames: productNames ?? this.productNames,
      startDate: clearStartDate ? null : (startDate ?? this.startDate),
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      startTime: clearStartTime ? null : (startTime ?? this.startTime),
      endTime: clearEndTime ? null : (endTime ?? this.endTime),
      daysOfWeek: daysOfWeek ?? this.daysOfWeek,
      isSaving: isSaving ?? this.isSaving,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class PromotionEditController extends AutoDisposeNotifier<PromotionEditState> {
  final PromotionRepository _repo = PromotionRepository();
  final ProductRepository _productRepo = ProductRepository();
  final formKey = GlobalKey<FormState>();

  final TextEditingController nameCtrl = TextEditingController();
  final TextEditingController priorityCtrl = TextEditingController(text: '0');
  final TextEditingController minSpendCtrl = TextEditingController(text: '1000');
  final TextEditingController buyQtyCtrl = TextEditingController(text: '1');
  final TextEditingController rewardValCtrl = TextEditingController(text: '1');

  Promotion? _initialPromotion;

  @override
  PromotionEditState build() {
    ref.onDispose(disposeControllers);
    return PromotionEditState();
  }

  void initialize(Promotion? promotion) {
    _initialPromotion = promotion;

    nameCtrl.text = promotion?.name ?? '';
    priorityCtrl.text = promotion?.priority.toString() ?? '0';
    minSpendCtrl.text = '1000';
    buyQtyCtrl.text = '1';
    rewardValCtrl.text = '1';

    PromoPreset preset = PromoPreset.buyXGetY;
    List<int> cIds = [];
    List<int> rIds = [];
    bool sameItem = true;
    String discMode = 'discount_amount';
    bool isRepeatable = true;
    bool stepRep = false;
    bool perUnit = false;
    String stackMode = 'exclusive';
    List<int> stackIds = [];

    if (promotion != null) {
      final c = promotion.conditions;
      final r = promotion.rewards;
      isRepeatable = c['repeatable'] != false;
      stepRep = c['step_repeat'] == true;
      perUnit = c['discount_per_unit'] == true;
      stackMode = promotion.stackMode;
      stackIds = List<int>.from(promotion.stackWithIds);

      if (c.containsKey('nth_item')) {
        preset = PromoPreset.nthItem;
        final nth = c['nth_item'] as Map? ?? {};
        cIds = _parseIds(nth['product_ids']);
        buyQtyCtrl.text = _fmtNumStr(nth['buy_qty'] ?? 2);
        minSpendCtrl.text = '0';
      } else if (c.containsKey('buy_items')) {
        final list = c['buy_items'] as List? ?? [];
        if (list.isNotEmpty && list.first is Map) {
          final first = list.first as Map;
          cIds = _parseIds(first['product_ids']);
          if (cIds.isEmpty && first['product_id'] != null) {
            final lid = int.tryParse(first['product_id'].toString()) ?? 0;
            if (lid > 0) cIds = [lid];
          }
          buyQtyCtrl.text = _fmtNumStr(first['qty'] ?? 1);
        }
        if (r.containsKey('get_items') || r['type'] == 'get_items') {
          preset = PromoPreset.buyXGetY;
          final rList = r['get_items'] as List? ?? [];
          for (final gi in rList) {
            if (gi is Map) {
              final gid = int.tryParse(gi['product_id'].toString()) ?? 0;
              if (gid > 0) rIds.add(gid);
            }
          }
          final gQty = r['gift_qty'] ??
              (rList.isNotEmpty && rList.first is Map
                  ? (rList.first as Map)['qty']
                  : 1);
          rewardValCtrl.text = _fmtNumStr(gQty ?? 1);
          sameItem = r['same_item_free'] == true ||
              (cIds.isNotEmpty &&
                  rIds.isNotEmpty &&
                  rIds.length == cIds.length &&
                  rIds.every((id) => cIds.contains(id)));
        } else {
          preset = PromoPreset.targetProducts;
          minSpendCtrl.text = '0';
        }
      } else if (c.containsKey('target_products')) {
        preset = PromoPreset.targetProducts;
        cIds = _parseIds(c['target_products']);
        minSpendCtrl.text = _fmtNumStr(c['min_spend'] ?? 0);
        buyQtyCtrl.text = _fmtNumStr(c['min_qty'] ?? 1);
      } else {
        preset = PromoPreset.minSpend;
        minSpendCtrl.text = _fmtNumStr(c['min_spend'] ?? 1000);
        buyQtyCtrl.text = '1';
      }

      if (r.containsKey('special_price') || r['type'] == 'special_price') {
        discMode = 'special_price';
        rewardValCtrl.text = _fmtNumStr(r['special_price'] ?? 0);
      } else if (r.containsKey('discount_percent') ||
          r['type'] == 'discount_percent') {
        discMode = 'discount_percent';
        rewardValCtrl.text = _fmtNumStr(r['discount_percent'] ?? 0);
      } else if (r.containsKey('discount_amount') ||
          r['type'] == 'discount_amount') {
        discMode = 'discount_amount';
        rewardValCtrl.text = _fmtNumStr(r['discount_amount'] ?? 0);
      }
    }

    TimeOfDay? sTime;
    TimeOfDay? eTime;
    if (promotion?.startTime != null) {
      final parts = promotion!.startTime!.split(':');
      if (parts.length == 2) {
        final h = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        if (h != null && m != null) sTime = TimeOfDay(hour: h, minute: m);
      }
    }
    if (promotion?.endTime != null) {
      final parts = promotion!.endTime!.split(':');
      if (parts.length == 2) {
        final h = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        if (h != null && m != null) eTime = TimeOfDay(hour: h, minute: m);
      }
    }

    Future.microtask(() async {
      state = state.copyWith(
        preset: preset,
        memberOnly: promotion?.memberOnly ?? false,
        sameItemAsCondition: sameItem,
        conditionProductIds: cIds,
        rewardProductIds: rIds,
        discountMode: discMode,
        repeatable: isRepeatable,
        stepRepeat: stepRep,
        discountPerUnit: perUnit,
        stackMode: stackMode,
        stackWithIds: stackIds,
        startDate: promotion?.startDate,
        endDate: promotion?.endDate,
        startTime: sTime,
        endTime: eTime,
        daysOfWeek: List<int>.from(promotion?.daysOfWeek ?? []),
      );

      await Future.wait([
        _loadOtherPromotions(promotion?.id ?? 0),
        _resolveProductNames({...cIds, ...rIds}),
      ]);
    });
  }

  String _fmtNumStr(dynamic raw) {
    final val = double.tryParse(raw.toString()) ?? 0.0;
    if (val == val.roundToDouble()) return val.toInt().toString();
    return val.toString();
  }

  List<int> _parseIds(dynamic raw) {
    if (raw is! List) return [];
    return raw
        .map((e) => int.tryParse(e.toString()) ?? 0)
        .where((id) => id > 0)
        .toList();
  }

  Future<void> _loadOtherPromotions(int currentId) async {
    final all = await _repo.getAllPromotions();
    final others = all.where((p) => p.id != currentId).toList();
    state = state.copyWith(otherPromotions: others);
  }

  Future<void> _resolveProductNames(Set<int> ids) async {
    final missing = ids.where((id) => !state.productNames.containsKey(id));
    if (missing.isEmpty) return;

    final updated = Map<int, String>.from(state.productNames);
    for (final id in missing) {
      try {
        final p = await _productRepo.getProductById(id);
        if (p != null) updated[id] = p.name;
      } catch (_) {}
    }
    state = state.copyWith(productNames: updated);
  }

  void disposeControllers() {
    nameCtrl.dispose();
    priorityCtrl.dispose();
    minSpendCtrl.dispose();
    buyQtyCtrl.dispose();
    rewardValCtrl.dispose();
  }

  void setPreset(PromoPreset preset) {
    if (preset == state.preset) return;
    // Provide clean starter defaults when creating new promotion
    if (_initialPromotion == null) {
      if (preset == PromoPreset.buyXGetY) {
        buyQtyCtrl.text = '1';
        rewardValCtrl.text = '1';
      } else if (preset == PromoPreset.nthItem) {
        buyQtyCtrl.text = '2';
        rewardValCtrl.text = '50';
        state = state.copyWith(discountMode: 'discount_percent');
      } else if (preset == PromoPreset.minSpend) {
        minSpendCtrl.text = '1000';
        rewardValCtrl.text = '100';
        state = state.copyWith(discountMode: 'discount_amount');
      } else if (preset == PromoPreset.targetProducts) {
        buyQtyCtrl.text = '1';
        minSpendCtrl.text = '0';
        rewardValCtrl.text = '10';
        state = state.copyWith(discountMode: 'discount_percent');
      }
    }
    state = state.copyWith(preset: preset, clearError: true);
  }

  void setMemberOnly(bool value) => state = state.copyWith(memberOnly: value);
  void setSameItemAsCondition(bool value) =>
      state = state.copyWith(sameItemAsCondition: value, clearError: true);
  void setRepeatable(bool value) => state = state.copyWith(repeatable: value);
  void setStepRepeat(bool value) => state = state.copyWith(stepRepeat: value);
  void setDiscountPerUnit(bool value) =>
      state = state.copyWith(discountPerUnit: value);
  void setDiscountMode(String value) =>
      state = state.copyWith(discountMode: value);
  void setStackMode(String value) => state = state.copyWith(stackMode: value);

  void toggleStackWithId(int promoId, bool selected) {
    final next = List<int>.from(state.stackWithIds);
    if (selected) {
      if (!next.contains(promoId)) next.add(promoId);
    } else {
      next.remove(promoId);
    }
    state = state.copyWith(stackWithIds: next);
  }

  void setStartDate(DateTime? date) => state =
      date == null ? state.copyWith(clearStartDate: true) : state.copyWith(startDate: date);
  void setEndDate(DateTime? date) => state =
      date == null ? state.copyWith(clearEndDate: true) : state.copyWith(endDate: date);
  void setStartTime(TimeOfDay? time) => state =
      time == null ? state.copyWith(clearStartTime: true) : state.copyWith(startTime: time);
  void setEndTime(TimeOfDay? time) => state =
      time == null ? state.copyWith(clearEndTime: true) : state.copyWith(endTime: time);

  Future<void> setConditionProductIds(List<int> ids) async {
    state = state.copyWith(conditionProductIds: ids, clearError: true);
    await _resolveProductNames(ids.toSet());
  }

  Future<void> setRewardProductIds(List<int> ids) async {
    state = state.copyWith(rewardProductIds: ids, clearError: true);
    await _resolveProductNames(ids.toSet());
  }

  void removeConditionProduct(int id) {
    final next = List<int>.from(state.conditionProductIds)..remove(id);
    state = state.copyWith(conditionProductIds: next);
  }

  void removeRewardProduct(int id) {
    final next = List<int>.from(state.rewardProductIds)..remove(id);
    state = state.copyWith(rewardProductIds: next);
  }

  void toggleDayOfWeek(int dayVal, bool isSelected) {
    final newList = List<int>.from(state.daysOfWeek);
    if (isSelected) {
      if (!newList.contains(dayVal)) newList.add(dayVal);
    } else {
      newList.remove(dayVal);
    }
    state = state.copyWith(daysOfWeek: newList);
  }

  String buildLiveSummaryPreview() {
    final qStr = buyQtyCtrl.text.trim().isEmpty ? '1' : buyQtyCtrl.text.trim();
    final valStr =
        rewardValCtrl.text.trim().isEmpty ? '0' : rewardValCtrl.text.trim();
    final spendStr =
        minSpendCtrl.text.trim().isEmpty ? '0' : minSpendCtrl.text.trim();

    final condDesc = state.conditionProductIds.isEmpty
        ? 'สินค้าที่เลือก'
        : state.conditionProductIds
            .take(2)
            .map((id) => state.productNames[id] ?? '#$id')
            .join(', ') +
            (state.conditionProductIds.length > 2
                ? ' (+อีก ${state.conditionProductIds.length - 2})'
                : '');

    switch (state.preset) {
      case PromoPreset.buyXGetY:
        final giftDesc = state.sameItemAsCondition
            ? 'สินค้าตัวเดียวกัน'
            : (state.rewardProductIds.isEmpty
                ? 'ของแถมที่เลือก'
                : state.rewardProductIds
                    .take(2)
                    .map((id) => state.productNames[id] ?? '#$id')
                    .join(', ') +
                    (state.rewardProductIds.length > 2
                        ? ' (+อีก ${state.rewardProductIds.length - 2})'
                        : ''));
        return 'ซื้อ $condDesc ครบ $qStr ชิ้น → แถมฟรี $giftDesc $valStr ชิ้น'
            '${state.repeatable ? ' (ทบชุดได้)' : ' (สูงสุด 1 ชุด/บิล)'}';
      case PromoPreset.nthItem:
        String benefit;
        if (state.discountMode == 'discount_percent') {
          benefit = 'ลด $valStr%';
        } else if (state.discountMode == 'special_price') {
          benefit = 'ราคาพิเศษ ฿$valStr';
        } else {
          benefit = 'ลด ฿$valStr';
        }
        return 'ซื้อ $condDesc ทุกๆ $qStr ชิ้น → ชิ้นที่ $qStr $benefit'
            '${state.repeatable ? ' (ทบชุดได้)' : ' (จำกัด 1 สิทธิ์/บิล)'}';
      case PromoPreset.minSpend:
        final rewardText = state.discountMode == 'discount_percent'
            ? 'ลด $valStr%'
            : 'ลด ฿$valStr';
        return '${state.stepRepeat ? 'ซื้อครบทุกๆ ฿$spendStr' : 'ยอดซื้อสุทธิครบ ฿$spendStr'} → $rewardText ทั้งบิล';
      case PromoPreset.targetProducts:
        final rewardText = state.discountMode == 'discount_percent'
            ? 'ลด $valStr%'
            : 'ลด ฿$valStr${state.discountPerUnit ? '/ชิ้น' : ''}';
        return 'ซื้อ $condDesc (ขั้นต่ำ $qStr ชิ้น) → $rewardText';
    }
  }

  Future<bool> save() async {
    if (!formKey.currentState!.validate()) return false;

    // Validate product selection by preset
    if (state.preset == PromoPreset.buyXGetY) {
      if (state.conditionProductIds.isEmpty) {
        state = state.copyWith(errorMessage: 'กรุณาเลือกสินค้าที่ต้องซื้ออย่างน้อย 1 รายการ');
        return false;
      }
      if (!state.sameItemAsCondition && state.rewardProductIds.isEmpty) {
        state = state.copyWith(errorMessage: 'กรุณาเลือกสินค้าของแถมอย่างน้อย 1 รายการ');
        return false;
      }
    } else if (state.preset == PromoPreset.nthItem ||
        state.preset == PromoPreset.targetProducts) {
      if (state.conditionProductIds.isEmpty) {
        state = state.copyWith(errorMessage: 'กรุณาเลือกสินค้าที่ร่วมโปรโมชันอย่างน้อย 1 รายการ');
        return false;
      }
    }

    state = state.copyWith(isSaving: true, clearError: true);

    final Map<String, dynamic> conditions = {
      'stack_mode': state.stackMode,
      if (state.stackMode == 'stack_selected')
        'stack_with_ids': state.stackWithIds,
    };
    final Map<String, dynamic> rewards = {};
    String promoType = 'simple';

    switch (state.preset) {
      case PromoPreset.buyXGetY:
        promoType = 'buy_x_get_y';
        final buyQty = double.tryParse(buyQtyCtrl.text) ?? 1.0;
        final giftQty = double.tryParse(rewardValCtrl.text) ?? 1.0;
        final giftIds = state.sameItemAsCondition
            ? List<int>.from(state.conditionProductIds)
            : List<int>.from(state.rewardProductIds);

        conditions['buy_items'] = [
          {
            'product_ids': state.conditionProductIds,
            'product_id': state.conditionProductIds.first,
            'qty': buyQty > 0 ? buyQty : 1.0,
          }
        ];
        conditions['repeatable'] = state.repeatable;

        rewards['type'] = 'get_items';
        rewards['same_item_free'] = state.sameItemAsCondition;
        rewards['gift_qty'] = giftQty > 0 ? giftQty : 1.0;
        rewards['get_items'] = giftIds
            .map((gid) => {
                  'product_id': gid,
                  'qty': giftQty > 0 ? giftQty : 1.0,
                })
            .toList();
        break;

      case PromoPreset.nthItem:
        promoType = 'nth_item';
        final buyQty = (double.tryParse(buyQtyCtrl.text) ?? 2.0).clamp(2.0, 999.0);
        final val = double.tryParse(rewardValCtrl.text) ?? 0.0;
        conditions['nth_item'] = {
          'product_ids': state.conditionProductIds,
          'buy_qty': buyQty,
        };
        conditions['repeatable'] = state.repeatable;

        rewards['type'] = state.discountMode;
        if (state.discountMode == 'discount_percent') {
          rewards['discount_percent'] = val;
        } else if (state.discountMode == 'special_price') {
          rewards['special_price'] = val;
        } else {
          rewards['discount_amount'] = val;
        }
        break;

      case PromoPreset.minSpend:
        promoType = 'simple';
        final minSpend = double.tryParse(minSpendCtrl.text) ?? 0.0;
        final val = double.tryParse(rewardValCtrl.text) ?? 0.0;
        conditions['min_spend'] = minSpend;
        conditions['step_repeat'] = state.stepRepeat;

        rewards['type'] = state.discountMode == 'discount_percent'
            ? 'discount_percent'
            : 'discount_amount';
        rewards[rewards['type']] = val;
        break;

      case PromoPreset.targetProducts:
        promoType = 'per_product';
        final minSpend = double.tryParse(minSpendCtrl.text) ?? 0.0;
        final minQty = double.tryParse(buyQtyCtrl.text) ?? 0.0;
        final val = double.tryParse(rewardValCtrl.text) ?? 0.0;
        conditions['target_products'] = state.conditionProductIds;
        conditions['min_spend'] = minSpend;
        conditions['min_qty'] = minQty;
        conditions['repeatable'] = state.repeatable;
        conditions['discount_per_unit'] = state.discountPerUnit;

        rewards['type'] = state.discountMode == 'discount_percent'
            ? 'discount_percent'
            : 'discount_amount';
        rewards[rewards['type']] = val;
        break;
    }

    String? startT;
    String? endT;
    if (state.startTime != null) {
      startT =
          "${state.startTime!.hour.toString().padLeft(2, '0')}:${state.startTime!.minute.toString().padLeft(2, '0')}";
    }
    if (state.endTime != null) {
      endT =
          "${state.endTime!.hour.toString().padLeft(2, '0')}:${state.endTime!.minute.toString().padLeft(2, '0')}";
    }

    final newP = Promotion(
      id: _initialPromotion?.id ?? 0,
      name: nameCtrl.text.trim(),
      type: promoType,
      priority: int.tryParse(priorityCtrl.text) ?? 0,
      memberOnly: state.memberOnly,
      isActive: _initialPromotion?.isActive ?? true,
      conditions: conditions,
      rewards: rewards,
      startDate: state.startDate,
      endDate: state.endDate,
      startTime: startT,
      endTime: endT,
      daysOfWeek: state.daysOfWeek,
    );

    final ok = await _repo.savePromotion(newP);
    state = state.copyWith(isSaving: false);
    if (ok) {
      ref.read(promotionSyncProvider.notifier).notifyChanged();
      return true;
    }
    state = state.copyWith(
        errorMessage: 'บันทึกข้อมูลโปรโมชันลงฐานข้อมูลไม่สำเร็จ');
    return false;
  }
}

final promotionEditProvider =
    NotifierProvider.autoDispose<PromotionEditController, PromotionEditState>(
  () => PromotionEditController(),
);
