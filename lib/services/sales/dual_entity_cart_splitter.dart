import 'package:decimal/decimal.dart';
import '../../models/order_item.dart';

class ItemEntityAllocation {
  final double personalBaseQty;
  final double companyBaseQty;
  final double personalUnitQty;
  final double companyUnitQty;

  const ItemEntityAllocation({
    required this.personalBaseQty,
    required this.companyBaseQty,
    required this.personalUnitQty,
    required this.companyUnitQty,
  });

  bool get usesCompanyStock => companyBaseQty > 0.0001;
  bool get usesPersonalStock => personalBaseQty > 0.0001 || companyBaseQty <= 0.0001;
  bool get isSplit => personalBaseQty > 0.0001 && companyBaseQty > 0.0001;
  bool get isCompanyOnly => companyBaseQty > 0.0001 && personalBaseQty <= 0.0001;
}

class DualEntitySplitResult {
  final List<OrderItem> personalItems;
  final List<OrderItem> companyItems;

  const DualEntitySplitResult({
    required this.personalItems,
    required this.companyItems,
  });

  bool get hasPersonalItems => personalItems.isNotEmpty;
  bool get hasCompanyItems => companyItems.isNotEmpty;
  bool get isMixed => personalItems.isNotEmpty && companyItems.isNotEmpty;
  String get primaryEntity =>
      (hasCompanyItems && !hasPersonalItems) ? 'COMPANY' : 'PERSONAL_OLD';
}

/// แยกรายการสินค้าในตะกร้าออกเป็น 2 ฝั่ง (ร้านเดิม PERSONAL_OLD vs บริษัทใหม่ COMPANY)
/// ตามหลัก "เอาของร้านเดิมให้หมดก่อน ของบริษัทยังไม่คิด":
/// - ตัดจาก personalStockQty (= stockQuantity - companyStockQty) ก่อนเสมอ
/// - เมื่อ personalStockQty หมด (<= 0) จึงจะดึงจาก companyStockQty มาขาย
/// - กรณีจำนวนขายคร่อมระหว่าง 2 ฝั่ง จะแตกเป็น 2 รายการย่อย (ร้านเดิม + บริษัท) อัตโนมัติ
class DualEntityCartSplitter {
  const DualEntityCartSplitter._();

  static ({double totalQty, double companyQty, double personalQty}) _initialBuckets(
    OrderItem item,
    Map<int, ({double stockQty, double companyQty})>? liveStock,
  ) {
    final live = liveStock?[item.productId];
    final totalQty = live != null ? live.stockQty : (item.product?.stockQuantity ?? 0.0);
    final rawCompany = live != null ? live.companyQty : (item.product?.companyStockQty ?? 0.0);
    final companyQty = rawCompany > 0 ? rawCompany : 0.0;
    final personalQty = (totalQty - companyQty) > 0 ? (totalQty - companyQty) : 0.0;
    return (totalQty: totalQty, companyQty: companyQty, personalQty: personalQty);
  }

  /// ตรวจสอบการตัดสต็อกของรายการเดียวสำหรับแสดงป้ายแจ้งเตือนบน UI ตะกร้า POS
  static ItemEntityAllocation inspectItem(OrderItem item) {
    if (item.quantity <= Decimal.zero || item.productId <= 0 || item.product == null) {
      final qty = item.quantity.abs().toDouble();
      return ItemEntityAllocation(
        personalBaseQty: qty * item.conversionFactor,
        companyBaseQty: 0.0,
        personalUnitQty: qty,
        companyUnitQty: 0.0,
      );
    }

    final factor = item.conversionFactor > 0 ? item.conversionFactor : 1.0;
    final unitQty = item.quantity.toDouble();
    final baseQty = unitQty * factor;
    final buckets = _initialBuckets(item, null);

    if (buckets.companyQty <= 0.0001 || buckets.personalQty >= baseQty - 0.0001) {
      return ItemEntityAllocation(
        personalBaseQty: baseQty,
        companyBaseQty: 0.0,
        personalUnitQty: unitQty,
        companyUnitQty: 0.0,
      );
    }

    if (buckets.personalQty <= 0.0001) {
      return ItemEntityAllocation(
        personalBaseQty: 0.0,
        companyBaseQty: baseQty,
        personalUnitQty: 0.0,
        companyUnitQty: unitQty,
      );
    }

    final personalUnit = double.parse((buckets.personalQty / factor).toStringAsFixed(4));
    final companyUnit = double.parse((unitQty - personalUnit).toStringAsFixed(4));
    return ItemEntityAllocation(
      personalBaseQty: buckets.personalQty,
      companyBaseQty: (baseQty - buckets.personalQty).clamp(0.0, double.infinity),
      personalUnitQty: personalUnit,
      companyUnitQty: companyUnit,
    );
  }

  /// แยกรายการทั้งตะกร้าเป็นรายการฝั่งร้านเดิม (PERSONAL_OLD) และฝั่งบริษัทใหม่ (COMPANY)
  static DualEntitySplitResult splitCart(
    List<OrderItem> cart, {
    Map<int, ({double stockQty, double companyQty})>? liveStock,
  }) {
    final personalItems = <OrderItem>[];
    final companyItems = <OrderItem>[];

    final remPersonal = <int, double>{};
    final remCompany = <int, double>{};

    for (final item in cart) {
      if (item.quantity == Decimal.zero) continue;

      // รายการคืนสินค้าหรือรายการพิเศษที่ไม่มี productId ให้ลงฝั่งร้านเดิม
      if (item.quantity < Decimal.zero ||
          item.productId <= 0 ||
          (liveStock == null && item.product == null)) {
        personalItems.add(item);
        continue;
      }

      if (!remPersonal.containsKey(item.productId)) {
        final buckets = _initialBuckets(item, liveStock);
        remPersonal[item.productId] = buckets.personalQty;
        remCompany[item.productId] = buckets.companyQty;
      }

      final availPersonal = remPersonal[item.productId] ?? 0.0;
      final availCompany = remCompany[item.productId] ?? 0.0;
      final factor = item.conversionFactor > 0 ? item.conversionFactor : 1.0;
      final baseQty = item.quantity.toDouble() * factor;

      // 1. ไม่มีสต็อกบริษัท หรือสต็อกร้านเดิมเพียงพอทั้งหมด -> ลงร้านเดิม 100%
      if (availCompany <= 0.0001 || availPersonal >= baseQty - 0.0001) {
        personalItems.add(item);
        remPersonal[item.productId] =
            (availPersonal - baseQty).clamp(0.0, double.infinity);
        continue;
      }

      // 2. สต็อกร้านเดิมหมดแล้ว (<= 0) และมีสต็อกบริษัท -> ลงบริษัท 100%
      if (availPersonal <= 0.0001) {
        companyItems.add(item);
        remCompany[item.productId] =
            (availCompany - baseQty).clamp(0.0, double.infinity);
        continue;
      }

      // 3. สต็อกคร่อมทั้งร้านเดิมและบริษัท -> ตัดร้านเดิมให้หมดก่อน แล้วแตกส่วนที่เหลือเข้าบริษัท
      final personalUnitQty = Decimal.parse(
        (availPersonal / factor).toStringAsFixed(4),
      );
      final companyUnitQty = item.quantity - personalUnitQty;

      if (personalUnitQty <= Decimal.zero) {
        companyItems.add(item);
        remPersonal[item.productId] = 0.0;
        remCompany[item.productId] =
            (availCompany - baseQty).clamp(0.0, double.infinity);
        continue;
      }
      if (companyUnitQty <= Decimal.zero) {
        personalItems.add(item);
        remPersonal[item.productId] = 0.0;
        continue;
      }

      final ratio = personalUnitQty.toDouble() / item.quantity.toDouble();
      final pDiscount = Decimal.parse(
        (item.discount.toDouble() * ratio).toStringAsFixed(2),
      );
      final cDiscount = item.discount - pDiscount;
      final pTotal = Decimal.parse(
        (item.total.toDouble() * ratio).toStringAsFixed(2),
      );
      final cTotal = item.total - pTotal;

      personalItems.add(item.copyWith(
        quantity: personalUnitQty,
        discount: pDiscount,
        total: pTotal,
      ));
      companyItems.add(item.copyWith(
        quantity: companyUnitQty,
        discount: cDiscount,
        total: cTotal,
      ));

      remPersonal[item.productId] = 0.0;
      final compBaseUsed = companyUnitQty.toDouble() * factor;
      remCompany[item.productId] =
          (availCompany - compBaseUsed).clamp(0.0, double.infinity);
    }

    return DualEntitySplitResult(
      personalItems: personalItems,
      companyItems: companyItems,
    );
  }
}
