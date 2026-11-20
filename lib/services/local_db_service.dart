import 'package:isar/isar.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart';
import '../models/schema/product_collection.dart';
import '../models/schema/order_collection.dart';
import '../models/schema/product_barcode_collection.dart';

class LocalDbService {
  static final LocalDbService _instance = LocalDbService._internal();
  factory LocalDbService() => _instance;
  LocalDbService._internal();

  late Isar _isar;
  bool _isInit = false;

  Isar get db {
    if (!_isInit) throw Exception('LocalDbService not initialized!');
    return _isar;
  }

  /// Clears cached product & barcode collections when switching SQL databases.
  Future<void> clearProductCache() async {
    if (!_isInit) return;
    try {
      await _isar.writeTxn(() async {
        await _isar.productCollections.clear();
        await _isar.productBarcodeCollections.clear();
      });
      debugPrint('🧹 [LocalDbService] Cleared Isar product & barcode cache');
    } catch (e) {
      debugPrint('⚠️ [LocalDbService] Failed to clear Isar cache: $e');
    }
  }

  Future<void> init() async {
    if (_isInit) return;

    final dir = await getApplicationDocumentsDirectory();

    _isar = await Isar.open(
      [ProductCollectionSchema, OrderCollectionSchema, ProductBarcodeCollectionSchema],
      directory: dir.path,
      inspector: kDebugMode, // Enable inspector in debug mode
    );

    _isInit = true;
    debugPrint('✅ Isar DB Initialized at ${dir.path}');
  }
}
