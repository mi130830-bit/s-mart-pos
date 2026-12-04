import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../repositories/shortage_repository.dart';
import '../repositories/product_repository.dart';
import '../models/shortage_log_model.dart';
import '../models/product.dart';
import '../models/user.dart';

class ShortageState {
  final List<ShortageLogModel> openShortages;
  final List<ShortageLogModel> orderedShortages;
  final List<Product> lowStockProducts;
  final Map<int, List<Map<String, dynamic>>> priceSuggestions;
  final Map<int, Map<String, dynamic>?> stockQuantities;
  final bool isLoading;

  ShortageState({
    this.openShortages = const [],
    this.orderedShortages = const [],
    this.lowStockProducts = const [],
    this.priceSuggestions = const {},
    this.stockQuantities = const {},
    this.isLoading = false,
  });

  ShortageState copyWith({
    List<ShortageLogModel>? openShortages,
    List<ShortageLogModel>? orderedShortages,
    List<Product>? lowStockProducts,
    Map<int, List<Map<String, dynamic>>>? priceSuggestions,
    Map<int, Map<String, dynamic>?>? stockQuantities,
    bool? isLoading,
  }) {
    return ShortageState(
      openShortages: openShortages ?? this.openShortages,
      orderedShortages: orderedShortages ?? this.orderedShortages,
      lowStockProducts: lowStockProducts ?? this.lowStockProducts,
      priceSuggestions: priceSuggestions ?? this.priceSuggestions,
      stockQuantities: stockQuantities ?? this.stockQuantities,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

final shortageProvider =
    AutoDisposeNotifierProvider<ShortageNotifier, ShortageState>(
  () => ShortageNotifier(),
);

class ShortageNotifier extends AutoDisposeNotifier<ShortageState> {
  final ShortageRepository _repo = ShortageRepository();
  final ProductRepository _productRepo = ProductRepository();
  Timer? _pollingTimer;

  @override
  ShortageState build() {
    ref.keepAlive();

    ref.onDispose(() {
      stopPolling();
    });

    Future.microtask(() => startPolling());
    return ShortageState();
  }

  void startPolling() {
    stopPolling();
    loadShortages(silent: true);
    _pollingTimer = Timer.periodic(const Duration(hours: 1), (_) {
      loadShortages(silent: true);
    });
    debugPrint('🔄 ShortageProvider: Polling started.');
  }

  void stopPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
  }

  bool _isLoadingShortages = false;

  Future<void> loadShortages({bool silent = false}) async {
    if (_isLoadingShortages) return;
    _isLoadingShortages = true;
    if (!silent) {
      state = state.copyWith(isLoading: true);
    }
    try {
      final openShortages = await _repo.getOpenShortages();
      final orderedShortages = await _repo.getOrderedShortages();
      final lowStockProducts = await _productRepo.getLowStockProducts();

      state = state.copyWith(
        openShortages: openShortages,
        orderedShortages: orderedShortages,
        lowStockProducts: lowStockProducts,
        priceSuggestions: {},
        stockQuantities: {},
      );

      _fetchDetailsInBatches(openShortages);
    } catch (e) {
      debugPrint('Error loading shortages: $e');
    } finally {
      _isLoadingShortages = false;
      state = state.copyWith(isLoading: false);
    }
  }

  void _fetchDetailsInBatches(List<ShortageLogModel> openShortages) async {
    final Map<int, List<Map<String, dynamic>>> newSuggestions = {};
    final Map<int, Map<String, dynamic>?> newQuantities = {};

    for (var i = 0; i < openShortages.length; i++) {
      final item = openShortages[i];

      await Future.delayed(const Duration(milliseconds: 20));

      try {
        newSuggestions[item.id] =
            await _repo.getCheapestSupplierSuggestions(item.itemName);
      } catch (e) {
        debugPrint('❌ [Suggestion Error] ${item.itemName}: $e');
      }

      try {
        newQuantities[item.id] =
            await _repo.getProductStockByName(item.itemName);
      } catch (_) {}

      if ((i > 0 && i % 15 == 0) || i == openShortages.length - 1) {
        state = state.copyWith(
          priceSuggestions: {...state.priceSuggestions, ...newSuggestions},
          stockQuantities: {...state.stockQuantities, ...newQuantities},
        );
      }
    }
  }

  Future<List<ProductSearchResult>> searchProducts(String query) async {
    return await _repo.searchProducts(query);
  }

  Future<void> createShortage(
    String itemName,
    User? user, {
    int? productId,
  }) async {
    final reporterName =
        user != null ? '${user.displayName} (${user.role})' : 'Unknown';
    await _repo.createShortage(itemName, reporterName, productId: productId);
    loadShortages(silent: true);
  }

  Future<void> markAsOrdered(int id) async {
    await _repo.markAsOrdered(id);
    loadShortages(silent: true);
  }

  Future<void> markMultipleAsOrdered(List<int> ids) async {
    if (ids.isEmpty) return;
    await _repo.markMultipleAsOrdered(ids);
    loadShortages(silent: true);
  }

  Future<void> markAsReceived(int id) async {
    await _repo.markAsReceived(id);
    loadShortages(silent: true);
  }

  Future<void> markAsDone(int id) async {
    await _repo.markAsDone(id);
    loadShortages(silent: true);
  }

  Future<List<String>> autoMarkShortagesAsOrdered(
    List<String> productNames, {
    List<int>? productIds,
  }) async {
    final resolved = await _repo.autoMarkShortagesAsOrdered(
      productNames,
      productIds: productIds,
    );
    if (resolved.isNotEmpty) {
      loadShortages(silent: true);
    }
    return resolved;
  }
}
