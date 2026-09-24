import '../models/cart_item.dart';
import '../models/price_record.dart';
import 'database_helper.dart';

class SingleStorePlan {
  final String storeName;
  final double totalCost;
  final int matchedItemsCount;
  final int totalItemsCount;
  final List<String> missingItemNames;

  SingleStorePlan({
    required this.storeName,
    required this.totalCost,
    required this.matchedItemsCount,
    required this.totalItemsCount,
    required this.missingItemNames,
  });

  bool get isComplete => matchedItemsCount == totalItemsCount;
}

class SplitStoreItem {
  final CartItem cartItem;
  final PriceRecord bestRecord;
  final double lineTotal;

  SplitStoreItem({
    required this.cartItem,
    required this.bestRecord,
    required this.lineTotal,
  });
}

class TripAnalysisResult {
  final SingleStorePlan? bestSingleStore;
  final double splitTotalCost;
  final Map<String, List<SplitStoreItem>> splitPlanByStore;
  final double? maxSavings; // ประหยัดได้กี่บาทเมื่อเทียบกับการไปร้านเดียวที่ดีที่สุด

  TripAnalysisResult({
    this.bestSingleStore,
    required this.splitTotalCost,
    required this.splitPlanByStore,
    this.maxSavings,
  });
}

class CartService {
  static Future<TripAnalysisResult> analyzeTripOptions(List<CartItem> cartItems) async {
    if (cartItems.isEmpty) {
      return TripAnalysisResult(
        splitTotalCost: 0,
        splitPlanByStore: {},
      );
    }

    final db = DatabaseHelper.instance;
    final Map<String, List<PriceRecord>> productPrices = {};

    for (var item in cartItems) {
      final records = await db.getPriceRecordsForProduct(item.productId);
      productPrices[item.productId] = records;
    }

    // 1. คำนวณแบบแยกซื้อเพื่อประหยัดสูงสุด (Split-Trip)
    final Map<String, List<SplitStoreItem>> splitByStore = {};
    double splitTotal = 0;

    for (var item in cartItems) {
      final records = productPrices[item.productId] ?? [];
      if (records.isNotEmpty) {
        // หาร้านที่ราคาต่อหน่วยถูกสุด
        final bestRecord = records.reduce((a, b) => 
          a.effectivePricePerUnit < b.effectivePricePerUnit ? a : b
        );
        final lineCost = bestRecord.effectivePricePerUnit * item.targetQuantity;
        splitTotal += lineCost;

        final splitItem = SplitStoreItem(
          cartItem: item,
          bestRecord: bestRecord,
          lineTotal: lineCost,
        );

        splitByStore.putIfAbsent(bestRecord.storeName, () => []).add(splitItem);
      }
    }

    // 2. คำนวณแบบไปร้านเดียวจบ (Single-Store)
    final stores = await db.getAllStores();
    final List<SingleStorePlan> singlePlans = [];

    for (var store in stores) {
      double storeCost = 0;
      int matchedCount = 0;
      final List<String> missing = [];

      for (var item in cartItems) {
        final records = productPrices[item.productId] ?? [];
        final storeRecords = records.where((r) => r.storeName == store.name).toList();

        if (storeRecords.isNotEmpty) {
          final bestInStore = storeRecords.reduce((a, b) =>
            a.effectivePricePerUnit < b.effectivePricePerUnit ? a : b
          );
          storeCost += bestInStore.effectivePricePerUnit * item.targetQuantity;
          matchedCount++;
        } else {
          missing.add(item.productName);
        }
      }

      if (matchedCount > 0) {
        singlePlans.add(SingleStorePlan(
          storeName: store.name,
          totalCost: storeCost,
          matchedItemsCount: matchedCount,
          totalItemsCount: cartItems.length,
          missingItemNames: missing,
        ));
      }
    }

    // เรียงหาร้านเดียวที่ดีที่สุด (ครบทุกชิ้นก่อน แล้วราคาถูกที่สุด)
    singlePlans.sort((a, b) {
      if (a.isComplete && !b.isComplete) return -1;
      if (!a.isComplete && b.isComplete) return 1;
      return a.totalCost.compareTo(b.totalCost);
    });

    final bestSingle = singlePlans.isNotEmpty ? singlePlans.first : null;
    double? savings;
    if (bestSingle != null && bestSingle.isComplete && bestSingle.totalCost > splitTotal) {
      savings = bestSingle.totalCost - splitTotal;
    }

    return TripAnalysisResult(
      bestSingleStore: bestSingle,
      splitTotalCost: splitTotal,
      splitPlanByStore: splitByStore,
      maxSavings: savings,
    );
  }
}
