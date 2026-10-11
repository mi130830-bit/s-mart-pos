import 'package:flutter/foundation.dart';
import '../../models/product.dart';
import '../../models/product_relation_model.dart';
import '../../services/mysql_service.dart';
import '../product_repository.dart';

class ProductRelationRepository {
  static final ProductRelationRepository _instance = ProductRelationRepository._internal();
  factory ProductRelationRepository() => _instance;
  ProductRelationRepository._internal();

  final MySQLService _db = MySQLService();
  final ProductRepository _productRepo = ProductRepository();

  // In-memory cache for ultra-fast lookup (< 0.1ms) without hitting DB on each cart keystroke
  List<ProductRelation> _cachedRelations = [];
  final Map<int, List<int>> _relationsByProductId = {};
  final Map<int, List<int>> _relationsByCategoryId = {};
  DateTime? _lastCacheTime;

  /// ตรวจสอบและ Warm-up In-memory cache
  Future<void> ensureCacheLoaded({bool forceRefresh = false}) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _cachedRelations.isNotEmpty &&
        _lastCacheTime != null &&
        now.difference(_lastCacheTime!).inMinutes < 15) {
      return;
    }

    try {
      final rows = await _db.query('''
        SELECT *
        FROM product_relations
        WHERE is_active = 1
        ORDER BY priority DESC, id ASC
      ''');

      _cachedRelations = rows.map((r) => ProductRelation.fromJson(r)).toList();
      _relationsByProductId.clear();
      _relationsByCategoryId.clear();

      for (final rel in _cachedRelations) {
        if (rel.primaryProductId != null) {
          _relationsByProductId
              .putIfAbsent(rel.primaryProductId!, () => [])
              .add(rel.relatedProductId);
        }
        if (rel.primaryCategoryId != null) {
          _relationsByCategoryId
              .putIfAbsent(rel.primaryCategoryId!, () => [])
              .add(rel.relatedProductId);
        }
      }
      _lastCacheTime = now;
      debugPrint('⚡ [ProductRelationRepo] Cached ${_cachedRelations.length} relations.');
    } catch (e) {
      debugPrint('⚠️ [ProductRelationRepo] ensureCacheLoaded failed: $e');
    }
  }

  /// ค้นหาสินค้าแนะนำคู่กันสำหรับสินค้าในตะกร้าปัจจุบัน
  /// [cartProductIds] รายการ productId ในตะกร้า
  /// [cartCategoryIds] รายการ categoryId ในตะกร้า
  /// [excludeProductIds] สินค้าที่อยู่ในตะกร้าแล้ว (ไม่แนะนำซ้ำ)
  Future<List<Product>> getSuggestionsForCart({
    required List<int> cartProductIds,
    List<int> cartCategoryIds = const [],
    Set<int> excludeProductIds = const {},
    int limit = 6,
  }) async {
    await ensureCacheLoaded();

    final Set<int> candidateProductIds = {};

    // 1. ตรวจสอบสินค้าหลักตาม Product ID
    for (final pId in cartProductIds) {
      final related = _relationsByProductId[pId];
      if (related != null) {
        for (final rId in related) {
          if (!excludeProductIds.contains(rId)) {
            candidateProductIds.add(rId);
          }
        }
      }
    }

    // 2. ตรวจสอบสินค้าหลักตาม Category ID
    for (final cId in cartCategoryIds) {
      final related = _relationsByCategoryId[cId];
      if (related != null) {
        for (final rId in related) {
          if (!excludeProductIds.contains(rId)) {
            candidateProductIds.add(rId);
          }
        }
      }
    }

    if (candidateProductIds.isEmpty) {
      return [];
    }

    final topIds = candidateProductIds.take(limit).toList();
    final List<Product> result = [];

    for (final id in topIds) {
      try {
        final prod = await _productRepo.getProductById(id);
        if (prod != null && prod.isActive) {
          result.add(prod);
        }
      } catch (e) {
        debugPrint('⚠️ [ProductRelationRepo] failed to fetch product #$id: $e');
      }
    }

    return result;
  }

  /// เพิ่มความสัมพันธ์สินค้าคู่กันใหม่
  Future<bool> addRelation({
    int? primaryProductId,
    int? primaryCategoryId,
    required int relatedProductId,
    String relationType = 'ACCESSORY',
    int priority = 0,
  }) async {
    try {
      await _db.execute('''
        INSERT INTO product_relations (
          primary_product_id, primary_category_id, related_product_id,
          relation_type, priority, is_active
        ) VALUES (
          :primaryProductId, :primaryCategoryId, :relatedProductId,
          :relationType, :priority, 1
        ) ON DUPLICATE KEY UPDATE
          priority = :priority,
          is_active = 1
      ''', {
        'primaryProductId': primaryProductId,
        'primaryCategoryId': primaryCategoryId,
        'relatedProductId': relatedProductId,
        'relationType': relationType,
        'priority': priority,
      });

      await ensureCacheLoaded(forceRefresh: true);
      return true;
    } catch (e) {
      debugPrint('⚠️ [ProductRelationRepo] addRelation failed: $e');
      return false;
    }
  }
}
