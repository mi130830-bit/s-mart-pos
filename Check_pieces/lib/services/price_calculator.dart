import '../models/price_record.dart';

class PriceRecommendation {
  final PriceRecord? bestSingleDeal;   // ร้านที่ซื้อชิ้นเดียวถูกสุด
  final PriceRecord? bestBulkPromoDeal; // ร้านที่มีโปรโมชั่น/ซื้อตุนคุ้มสุด
  final String recommendationSummary;  // สรุปสั้นๆ ให้โชว์ในการ์ด
  final String? promoNote;             // รายละเอียดโปรโมชั่นเสริม
  final double? savingsAmount;         // ประหยัดได้กี่บาทเมื่อเทียบกับร้านที่แพงกว่า
  final bool hasStaleWarning;          // ข้อมูลเก่าเกิน 30 วันหรือไม่

  PriceRecommendation({
    this.bestSingleDeal,
    this.bestBulkPromoDeal,
    required this.recommendationSummary,
    this.promoNote,
    this.savingsAmount,
    this.hasStaleWarning = false,
  });
}

class PriceCalculator {
  /// คำนวณราคาเฉลี่ยต่อชิ้นจริง (Effective Price per Unit) จากรูปแบบโปรโมชั่น
  static ({double effectiveQty, double effectivePricePerUnit, double? normalizedPrice}) calculateEffectivePrice({
    required double stickerPrice,
    required String promoType,
    double? promoQty,
    double? promoTotalCost,
    double? secondDiscountPercent,
    double? unitSize,
  }) {
    double effQty = 1.0;
    double effPrice = stickerPrice;

    switch (promoType) {
      case 'bogo': // 1 แถม 1
        effQty = 2.0;
        effPrice = stickerPrice / 2.0;
        break;

      case 'second_discount': // ชิ้นที่ 2 ลด X%
        final discount = (secondDiscountPercent ?? 50.0) / 100.0;
        final secondPiecePrice = stickerPrice * (1.0 - discount);
        final total = stickerPrice + secondPiecePrice;
        effQty = 2.0;
        effPrice = total / 2.0;
        break;

      case 'bundle': // ซื้อหลายชิ้นราคาพิเศษ
        effQty = promoQty ?? 2.0;
        effPrice = (promoTotalCost ?? stickerPrice) / effQty;
        break;

      case 'member': // ราคาสมาชิก
        effQty = 1.0;
        effPrice = promoTotalCost ?? stickerPrice;
        break;

      case 'custom':
        effQty = promoQty ?? 1.0;
        effPrice = (promoTotalCost ?? stickerPrice) / effQty;
        break;

      case 'normal':
      default:
        effQty = 1.0;
        effPrice = stickerPrice;
        break;
    }

    double? normPrice;
    if (unitSize != null && unitSize > 0) {
      // เทียบราคาต่อ 100 หน่วย (เช่น บาทต่อ 100 ml หรือ 100 g)
      normPrice = (effPrice / unitSize) * 100.0;
    }

    return (
      effectiveQty: effQty,
      effectivePricePerUnit: effPrice,
      normalizedPrice: normPrice,
    );
  }

  /// วิเคราะห์คำแนะนำร้านที่ควรไปซื้อ
  static PriceRecommendation analyzeProductDeals(List<PriceRecord> records) {
    if (records.isEmpty) {
      return PriceRecommendation(
        recommendationSummary: 'ยังไม่มีประวัติราคาสำหรับสินค้านี้',
      );
    }

    // กรองและเรียงตามราคาเฉลี่ยต่อชิ้นจากถูกไปแพง
    final sorted = List<PriceRecord>.from(records)
      ..sort((a, b) => a.effectivePricePerUnit.compareTo(b.effectivePricePerUnit));

    // ร้านที่ได้ราคาต่อชิ้นถูกที่สุด
    final lowest = sorted.first;

    // หาร้านที่ซื้อชิ้นเดียวถูกสุด (โปรปกติ หรือ สมาชิก)
    final singleDeals = sorted.where((r) => r.effectiveQuantity == 1.0).toList();
    final bestSingle = singleDeals.isNotEmpty ? singleDeals.first : lowest;

    // หาร้านที่มีโปรโมชั่นคุ้มๆ (1 แถม 1 หรือชิ้นที่ 2 ลด)
    final promoDeals = sorted.where((r) => r.effectiveQuantity > 1.0).toList();
    final bestPromo = promoDeals.isNotEmpty ? promoDeals.first : null;

    // คำนวณส่วนต่างความประหยัด
    double? savings;
    if (sorted.length > 1) {
      final highest = sorted.last;
      savings = highest.effectivePricePerUnit - lowest.effectivePricePerUnit;
    }

    // ตรวจสอบความเก่าของข้อมูล (ถ้าเกิน 30 วัน ให้เตือน)
    final isStale = DateTime.now().difference(lowest.recordedAt).inDays > 30;

    String summary;
    String? promoNote;

    if (bestPromo != null && bestPromo.effectivePricePerUnit < bestSingle.effectivePricePerUnit) {
      // มีโปรซื้อหลายชิ้นที่เฉลี่ยถูกกว่าซื้อชิ้นเดียว
      summary = 'แนะนำไปที่ ${bestSingle.storeName} (${bestSingle.price.toStringAsFixed(0)} บาท)';
      promoNote = 'หรือถ้าซื้อตุน แนะนำไป ${bestPromo.storeName} ${bestPromo.promoLabel} เฉลี่ยตกชิ้นละ ${bestPromo.effectivePricePerUnit.toStringAsFixed(0)} บาท คุ้มสุด!';
    } else {
      summary = 'แนะนำซื้อที่ ${lowest.storeName} (${lowest.effectivePricePerUnit.toStringAsFixed(0)} บาท)';
      if (savings != null && savings > 0) {
        summary += ' ถูกกว่าที่อื่น ${savings.toStringAsFixed(0)} บาท';
      }
      if (lowest.promoType != 'normal') {
        promoNote = 'มีโปรโมชั่น: ${lowest.promoLabel}';
      }
    }

    return PriceRecommendation(
      bestSingleDeal: bestSingle,
      bestBulkPromoDeal: bestPromo,
      recommendationSummary: summary,
      promoNote: promoNote,
      savingsAmount: savings,
      hasStaleWarning: isStale,
    );
  }
}
