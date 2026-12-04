import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/mysql_service.dart';
import '../services/firestore_rest_service.dart';
import '../models/shortage_log_model.dart';

class ShortageRepository {
  final MySQLService _mysqlService = MySQLService();
  static bool _schemaEnsured = false;

  static const List<String> _colorTokens = [
    'แดง',
    'เหลือง',
    'เขียว',
    'ฟ้า',
    'น้ำเงิน',
    'น้ำตาล',
    'เทา',
    'บรอน',
    'ขาว',
    'ดำ',
    'ส้ม',
    'ชมพู',
    'ม่วง',
  ];

  static const Set<String> _genericStopWords = {
    'สาย',
    'สายไฟ',
    'ม้วน',
    'กล่อง',
    'ตัว',
    'อัน',
    'เส้น',
    'สี',
    'ขนาด',
    'เบอร์',
    'เมตร',
    'มม',
    'ซม',
    'กก',
    'ลิตร',
    'นิ้ว',
    'ชุด',
    'แผง',
    'แพ็ค',
    'ห่อ',
    'ชิ้น',
    'ถุง',
    'กระป๋อง',
    'กป',
    'ขวด',
    'ใบ',
    'ตรา',
    'หนา',
    'บาง',
    'เล็ก',
    'ใหญ่',
    'ยาว',
    'สั้น',
    'ใส',
  };

  FirebaseFirestore get _firestore {
    try {
      return FirebaseFirestore.instance;
    } catch (e) {
      debugPrint('⚠️ FirebaseFirestore not ready: $e');
      rethrow;
    }
  }

  ShortageRepository() {
    if (!_schemaEnsured) {
      _initTable();
    }
  }

  Future<void> _initTable() async {
    const createSql = '''
      CREATE TABLE IF NOT EXISTS shortage_logs (
        id INT AUTO_INCREMENT PRIMARY KEY,
        product_id INT NULL,
        item_name VARCHAR(255) NOT NULL,
        status VARCHAR(50) DEFAULT 'open',
        reported_by VARCHAR(100),
        created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
        ordered_at DATETIME NULL,
        received_at DATETIME NULL,
        INDEX(status),
        INDEX(created_at),
        INDEX idx_shortage_logs_product_id (product_id)
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''';
    try {
      await _mysqlService.execute(createSql);
      await _ensureColumn('product_id', 'INT NULL AFTER id');
      await _ensureColumn('received_at', 'DATETIME NULL AFTER ordered_at');
      final idx = await _mysqlService.query(
        "SHOW INDEX FROM shortage_logs WHERE Key_name = 'idx_shortage_logs_product_id'",
      );
      if (idx.isEmpty) {
        await _mysqlService.execute(
          'ALTER TABLE shortage_logs ADD INDEX idx_shortage_logs_product_id (product_id)',
        );
      }
      _schemaEnsured = true;
    } catch (e) {
      debugPrint('Error initializing shortage_logs table: $e');
    }
  }

  Future<void> _ensureColumn(String column, String definition) async {
    final res = await _mysqlService.query(
      'SHOW COLUMNS FROM shortage_logs LIKE :col',
      {'col': column},
    );
    if (res.isEmpty) {
      await _mysqlService.execute(
        'ALTER TABLE shortage_logs ADD COLUMN $column $definition',
      );
    }
  }

  Future<List<ShortageLogModel>> getOpenShortages() async {
    const sql = '''
      SELECT * FROM shortage_logs 
      WHERE status = 'open'
      ORDER BY created_at DESC
    ''';

    try {
      final results = await _mysqlService.query(sql);
      return results.map((row) => ShortageLogModel.fromMap(row)).toList();
    } catch (e) {
      debugPrint('MySQL Error (getOpenShortages): $e');
      return [];
    }
  }

  Future<List<ShortageLogModel>> getOrderedShortages() async {
    const sql = '''
      SELECT * FROM shortage_logs 
      WHERE status = 'ordered'
      ORDER BY ordered_at DESC
    ''';

    try {
      final results = await _mysqlService.query(sql);
      return results.map((row) => ShortageLogModel.fromMap(row)).toList();
    } catch (e) {
      debugPrint('MySQL Error (getOrderedShortages): $e');
      return [];
    }
  }

  Future<List<ProductSearchResult>> searchProducts(String keyword) async {
    if (keyword.isEmpty) return [];
    const sql = '''
      SELECT id, name, barcode, stockQuantity FROM product
      WHERE isActive = 1 AND deletedAt IS NULL AND (name LIKE :keyword OR barcode LIKE :keyword)
      LIMIT 10
    ''';

    try {
      final results = await _mysqlService.query(sql, {'keyword': '%$keyword%'});
      return results.map((row) => ProductSearchResult.fromMap(row)).toList();
    } catch (e) {
      debugPrint('MySQL Search Error: $e');
      return [];
    }
  }

  Future<void> createShortage(
    String itemName,
    String reporterId, {
    int? productId,
  }) async {
    try {
      int? resolvedProductId =
          (productId != null && productId > 0) ? productId : null;
      if (resolvedProductId == null) {
        final clean = _stripRemaining(itemName);
        if (clean.isNotEmpty) {
          final rows = await _mysqlService.query(
            'SELECT id FROM product WHERE isActive = 1 AND deletedAt IS NULL AND name = :name LIMIT 1',
            {'name': clean},
          );
          if (rows.isNotEmpty) {
            resolvedProductId =
                int.tryParse(rows.first['id']?.toString() ?? '');
          }
        }
      }

      const sql = '''
        INSERT INTO shortage_logs (product_id, item_name, status, reported_by, created_at)
        VALUES (:productId, :itemName, 'open', :reporterId, NOW())
      ''';

      await _mysqlService.execute(sql, {
        'productId': resolvedProductId,
        'itemName': itemName,
        'reporterId': reporterId,
      });

      await _triggerNotification(itemName, reporterId);
    } catch (e) {
      debugPrint('Error creating shortage: $e');
      rethrow;
    }
  }

  Future<void> _triggerNotification(String itemName, String reporterId) async {
    try {
      if (defaultTargetPlatform == TargetPlatform.windows) {
        await FirestoreRestService.createDocument('stock_alerts', {
          'product_info': itemName,
          'reporter_id': reporterId,
          'created_at': DateTime.now(),
          'status': 'pending',
          'source': 'pos_desktop',
        });
      } else {
        await _firestore.collection('stock_alerts').add({
          'product_info': itemName,
          'reporter_id': reporterId,
          'created_at': FieldValue.serverTimestamp(),
          'status': 'pending',
          'source': 'pos_desktop',
        });
      }
    } catch (e) {
      debugPrint('Shared notification failed: $e');
    }
  }

  Future<void> markAsOrdered(int id) async {
    const sql = '''
      UPDATE shortage_logs 
      SET status = 'ordered', ordered_at = NOW() 
      WHERE id = :id
    ''';
    await _mysqlService.execute(sql, {'id': id});
  }

  Future<void> markMultipleAsOrdered(List<int> ids) async {
    final validIds = ids.where((id) => id > 0).toSet().toList();
    if (validIds.isEmpty) return;
    final params = <String, dynamic>{};
    final placeholders = <String>[];
    for (var i = 0; i < validIds.length; i++) {
      final key = 'id$i';
      placeholders.add(':$key');
      params[key] = validIds[i];
    }
    await _mysqlService.execute(
      "UPDATE shortage_logs SET status = 'ordered', ordered_at = NOW() "
      "WHERE status = 'open' AND id IN (${placeholders.join(',')})",
      params,
    );
  }

  Future<void> markAsReceived(int id) async {
    const sql = '''
      UPDATE shortage_logs 
      SET status = 'received', received_at = NOW() 
      WHERE id = :id
    ''';
    await _mysqlService.execute(sql, {'id': id});
  }

  Future<void> markAsDone(int id) async {
    const sql = 'DELETE FROM shortage_logs WHERE id = :id';
    await _mysqlService.execute(sql, {'id': id});
  }

  // Returns {stockQty, unit} or null if product not found
  Future<Map<String, dynamic>?> getProductStockByName(String itemName) async {
    try {
      final cleanName = _stripRemaining(itemName);
      final res = await _mysqlService.query(
        'SELECT stockQuantity, costPrice, retailPrice FROM product WHERE name LIKE :name ORDER BY (name = :exact) DESC LIMIT 1',
        {'name': '%$cleanName%', 'exact': cleanName},
      );
      if (res.isNotEmpty) {
        return {
          'stockQty':
              double.tryParse(res.first['stockQuantity'].toString()) ?? 0,
          'costPrice': double.tryParse(res.first['costPrice'].toString()) ?? 0,
          'retailPrice':
              double.tryParse(res.first['retailPrice'].toString()) ?? 0,
          'unit': '',
        };
      }
      return null;
    } catch (e) {
      debugPrint('Error getting stock for $itemName: $e');
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> getCheapestSupplierSuggestions(
      String itemName) async {
    try {
      final cleanName = _stripRemaining(itemName);

      // 1. Find the product by name (exact + LIKE)
      final pRes = await _mysqlService.query(
        'SELECT id, name FROM product WHERE name LIKE :name ORDER BY (name = :exact) DESC LIMIT 1',
        {'name': '%$cleanName%', 'exact': cleanName},
      );

      int? productId;
      if (pRes.isNotEmpty) {
        productId = int.tryParse(pRes.first['id'].toString());
        debugPrint(
            '🔎 [Suggestion] "$itemName" → product found: ${pRes.first['name']} (id=$productId)');
      } else {
        debugPrint('🔎 [Suggestion] "$itemName" → no product match in DB');
      }

      // 2. Collect all related product IDs (self + parents + children via product_components)
      Set<int> relatedIds = {};
      if (productId != null && productId > 0) {
        relatedIds = await _expandComponentProductIds({productId});
        debugPrint('🔎 [Suggestion] "$itemName" → relatedIds: $relatedIds');
      }

      // 3. Build WHERE clause
      String whereClause;
      Map<String, dynamic> params = {};

      if (relatedIds.isNotEmpty) {
        final idList = relatedIds.join(',');
        whereClause = 'poi.productId IN ($idList)';
      } else {
        whereClause = 'poi.productName LIKE :name';
        params = {'name': '%$itemName%'};
        debugPrint(
            '🔎 [Suggestion] "$itemName" → using name LIKE fallback in PO items');
      }

      // 4. Query cheapest suppliers — use COALESCE to handle walk-in/freeform suppliers
      final sql = '''
        SELECT 
          COALESCE(s.name, CONCAT('ผู้ขาย #', po.supplierId), 'ไม่ระบุ') as supplierName,
          MIN(NULLIF(poi.costPrice, 0)) as costPrice,
          MAX(po.createdAt) as lastBought
        FROM purchase_order_item poi
        JOIN purchase_order po ON poi.poId = po.id
        LEFT JOIN supplier s ON po.supplierId = s.id
        WHERE $whereClause
          AND po.status IN ('RECEIVED', 'PARTIAL')
        GROUP BY po.supplierId, s.name
        HAVING costPrice IS NOT NULL
        ORDER BY costPrice ASC
        LIMIT 2;
      ''';

      final results = await _mysqlService.query(sql, params);
      return results;
    } catch (e) {
      debugPrint('❌ [Suggestion Error] "$itemName": $e');
      return [];
    }
  }

  Future<Set<int>> _expandComponentProductIds(Set<int> seedIds) async {
    final expanded = seedIds.where((id) => id > 0).toSet();
    if (expanded.isEmpty) return expanded;
    Set<int> frontier = Set<int>.from(expanded);
    for (var hop = 0; hop < 2 && frontier.isNotEmpty; hop++) {
      final idList = frontier.join(',');
      final rows = await _mysqlService.query(
        'SELECT parent_product_id, child_product_id FROM product_components '
        'WHERE parent_product_id IN ($idList) OR child_product_id IN ($idList)',
      );
      final next = <int>{};
      for (final r in rows) {
        final pid = int.tryParse(r['parent_product_id']?.toString() ?? '') ?? 0;
        final cid = int.tryParse(r['child_product_id']?.toString() ?? '') ?? 0;
        if (pid > 0 && expanded.add(pid)) next.add(pid);
        if (cid > 0 && expanded.add(cid)) next.add(cid);
      }
      frontier = next;
    }
    return expanded;
  }

  /// อัปเดตรายการของขาด (shortage_logs) ที่สถานะ 'open'
  /// โดยจับคู่ทั้ง product_id (รวมตัวแม่-ตัวลูกใน product_components) และชื่อสินค้า
  Future<List<String>> autoMarkShortagesAsOrdered(
    List<String> productNames, {
    List<int>? productIds,
  }) async {
    final cleanInputNames =
        productNames.map(_stripRemaining).where((n) => n.isNotEmpty).toSet();
    final seedIds = (productIds ?? const <int>[]).where((id) => id > 0).toSet();
    if (cleanInputNames.isEmpty && seedIds.isEmpty) return [];

    final resolvedNames = <String>[];
    try {
      final openAlerts = await getOpenShortages();
      if (openAlerts.isEmpty) return [];

      // Resolve missing product IDs from exact product names
      if (cleanInputNames.isNotEmpty) {
        final params = <String, dynamic>{};
        final placeholders = <String>[];
        var idx = 0;
        for (final name in cleanInputNames) {
          final k = 'n$idx';
          placeholders.add(':$k');
          params[k] = name;
          idx++;
        }
        final prodRows = await _mysqlService.query(
          'SELECT id FROM product WHERE isActive = 1 AND deletedAt IS NULL AND name IN (${placeholders.join(',')})',
          params,
        );
        for (final r in prodRows) {
          final id = int.tryParse(r['id']?.toString() ?? '') ?? 0;
          if (id > 0) seedIds.add(id);
        }
      }

      final expandedIds = await _expandComponentProductIds(seedIds);
      final expandedNames = <String>{...cleanInputNames};

      if (expandedIds.isNotEmpty) {
        final rows = await _mysqlService.query(
          'SELECT name FROM product WHERE id IN (${expandedIds.join(',')})',
        );
        for (final r in rows) {
          final n = r['name']?.toString().trim() ?? '';
          if (n.isNotEmpty) expandedNames.add(n);
        }
      }

      final matchedAlertIds = <int>[];
      for (final alert in openAlerts) {
        var isMatched =
            alert.productId != null && expandedIds.contains(alert.productId);

        if (!isMatched) {
          final alertClean = _normalizeKey(alert.itemName);
          if (alertClean.isNotEmpty) {
            isMatched = expandedNames.any((prodName) =>
                _isSafeNameMatch(alert.itemName, prodName, alertClean));
          }
        }

        if (isMatched) {
          matchedAlertIds.add(alert.id);
          resolvedNames.add(alert.itemName);
          debugPrint(
              '🔄 [Auto-Shortage] Auto-marked alert #${alert.id} ("${alert.itemName}") as ordered.');
        }
      }

      if (matchedAlertIds.isNotEmpty) {
        await markMultipleAsOrdered(matchedAlertIds);
      }
    } catch (e) {
      debugPrint('Error autoMarkShortagesAsOrdered: $e');
    }
    return resolvedNames;
  }

  /// ค้นหารายการแจ้งของหมดที่ยังไม่ถูกตัด แต่ชื่อ/สเปกใกล้เคียงสินค้าในบิล PO (เช่น คนละยี่ห้อ/รหัสใหม่)
  Future<List<ShortageSimilarMatch>> findSimilarOpenShortages({
    required List<String> productNames,
    List<int>? productIds,
  }) async {
    final poItems = <({int? id, String name})>[];
    for (var i = 0; i < productNames.length; i++) {
      final name = _stripRemaining(productNames[i]);
      if (name.isEmpty) continue;
      final id =
          (productIds != null && i < productIds.length && productIds[i] > 0)
              ? productIds[i]
              : null;
      poItems.add((id: id, name: name));
    }
    if (poItems.isEmpty) return [];

    try {
      final openAlerts = await getOpenShortages();
      if (openAlerts.isEmpty) return [];

      final matches = <ShortageSimilarMatch>[];
      for (final alert in openAlerts) {
        final alertText = _stripRemaining(alert.itemName);
        if (alertText.length < 3) continue;

        final alertColors = _extractColors(alertText);
        final alertNums = _extractSpecNumbers(alertText);
        final alertStems = _extractMeaningfulStems(alertText);
        if (alertStems.isEmpty) continue;

        for (final po in poItems) {
          final poColors = _extractColors(po.name);
          if (alertColors.isNotEmpty &&
              poColors.isNotEmpty &&
              alertColors.intersection(poColors).isEmpty) {
            continue;
          }

          final poNums = _extractSpecNumbers(po.name);
          if (alertNums.isNotEmpty) {
            final sharedNums = alertNums.intersection(poNums);
            if (sharedNums.isEmpty) continue;
            if (alertNums.length == 1 && !poNums.contains(alertNums.first)) {
              continue;
            }
            if (alertNums.length >= 2 &&
                (sharedNums.length / alertNums.length) < 0.5) {
              continue;
            }
          }

          final poStems = _extractMeaningfulStems(po.name);
          if (poStems.isEmpty) continue;
          final sharedStems = _intersectStems(alertStems, poStems);

          final bool isCandidate =
              (alertNums.isNotEmpty && sharedStems.isNotEmpty) ||
                  (alertNums.isEmpty && sharedStems.length >= 2);
          if (isCandidate) {
            matches.add(ShortageSimilarMatch(
              alert: alert,
              matchedPoItemName: po.name,
              matchedProductId: po.id,
            ));
            break;
          }
        }
      }
      return matches;
    } catch (e) {
      debugPrint('Error findSimilarOpenShortages: $e');
      return [];
    }
  }

  /// สแกนรายการค้างทั้งหมดในแท็บ "รอจัดการ" เพื่อหารายการที่สต็อกปัจจุบันเข้าแล้ว
  Future<List<ShortageRestockedCandidate>> findRestockedOpenShortages() async {
    try {
      final openAlerts = await getOpenShortages();
      if (openAlerts.isEmpty) return [];

      final candidates = <ShortageRestockedCandidate>[];
      final remainingRegex = RegExp(r'\(คงเหลือ:\s*(-?\d+(?:\.\d+)?)\)');

      for (final alert in openAlerts) {
        final cleanName = _stripRemaining(alert.itemName);
        List<Map<String, dynamic>> prodRows = [];

        if (alert.productId != null && alert.productId! > 0) {
          prodRows = await _mysqlService.query(
            'SELECT id, name, stockQuantity, reorderPoint FROM product '
            'WHERE id = :id AND isActive = 1 AND deletedAt IS NULL LIMIT 1',
            {'id': alert.productId},
          );
        }
        if (prodRows.isEmpty && cleanName.isNotEmpty) {
          prodRows = await _mysqlService.query(
            'SELECT id, name, stockQuantity, reorderPoint FROM product '
            'WHERE isActive = 1 AND deletedAt IS NULL AND name = :name LIMIT 1',
            {'name': cleanName},
          );
        }
        if (prodRows.isEmpty) continue;

        final p = prodRows.first;
        final pid = int.tryParse(p['id']?.toString() ?? '') ?? 0;
        final pName = p['name']?.toString() ?? cleanName;
        final currentStock =
            double.tryParse(p['stockQuantity']?.toString() ?? '0') ?? 0.0;
        final reorderPoint =
            double.tryParse(p['reorderPoint']?.toString() ?? '0') ?? 0.0;
        if (pid <= 0 || currentStock <= 0) continue;

        final match = remainingRegex.firstMatch(alert.itemName);
        final reportedStock =
            match != null ? double.tryParse(match.group(1) ?? '') : null;

        var isRestocked =
            reportedStock != null && currentStock > reportedStock + 0.001;

        if (!isRestocked &&
            currentStock > (reorderPoint > 0 ? reorderPoint : 0)) {
          final relatedIds = await _expandComponentProductIds({pid});
          final ledgerRows = await _mysqlService.query(
            "SELECT 1 FROM stockledger "
            "WHERE productId IN (${relatedIds.join(',')}) "
            "  AND quantityChange > 0 "
            "  AND transactionType IN ('PURCHASE_IN','STOCK_IN_APP','ADJUST_ADD','ADJUST_FIX','ADJUST_FIX_APP') "
            "  AND createdAt > :createdAt "
            "LIMIT 1",
            {
              'createdAt': alert.createdAt
                  .toIso8601String()
                  .replaceAll('T', ' ')
                  .split('.')
                  .first
            },
          );
          if (ledgerRows.isNotEmpty) {
            isRestocked = true;
          }
        }

        if (isRestocked) {
          candidates.add(ShortageRestockedCandidate(
            alert: alert,
            productId: pid,
            productName: pName,
            currentStock: currentStock,
            reportedStock: reportedStock,
          ));
        }
      }
      return candidates;
    } catch (e) {
      debugPrint('Error findRestockedOpenShortages: $e');
      return [];
    }
  }

  static String _stripRemaining(String s) =>
      s.replaceAll(RegExp(r'\s*\(คงเหลือ:.*?\)'), '').trim();

  static String _normalizeKey(String s) => _stripRemaining(s)
      .replaceAll(RegExp(r'[\s\-_*"\x27/]+'), '')
      .toLowerCase();

  static Set<String> _extractColors(String s) {
    final lower = s.toLowerCase();
    return _colorTokens.where(lower.contains).toSet();
  }

  static Set<String> _extractSpecNumbers(String s) {
    final matches = RegExp(r'\d+(?:[.*xX/]\d+)*').allMatches(s);
    return matches
        .map((m) => m.group(0)!.toLowerCase().replaceAll('x', '*'))
        .toSet();
  }

  static Set<String> _extractMeaningfulStems(String s) {
    final lower = s.toLowerCase();
    final raw = RegExp(r'[a-z]{2,}|[ก-๙]{2,}')
        .allMatches(lower)
        .map((m) => m.group(0)!)
        .toList();
    final stems = <String>{};
    for (var token in raw) {
      for (final c in _colorTokens) {
        if (token != c && token.endsWith(c) && token.length - c.length >= 2) {
          token = token.substring(0, token.length - c.length);
        }
      }
      if (token.length >= 2 &&
          !_genericStopWords.contains(token) &&
          !_colorTokens.contains(token)) {
        stems.add(token);
      }
    }
    return stems;
  }

  static Set<String> _intersectStems(Set<String> a, Set<String> b) {
    final result = <String>{};
    for (final s1 in a) {
      for (final s2 in b) {
        if (s1 == s2 ||
            (s1.length >= 3 && s2.contains(s1)) ||
            (s2.length >= 3 && s1.contains(s2))) {
          result.add(s1.length <= s2.length ? s1 : s2);
        }
      }
    }
    return result;
  }

  static bool _isSafeNameMatch(
    String alertRaw,
    String prodRaw,
    String alertClean,
  ) {
    final prodClean = _normalizeKey(prodRaw);
    if (prodClean.isEmpty) return false;
    if (prodClean == alertClean) return true;
    if (alertClean.length < 4) return false;
    if (!prodClean.contains(alertClean) && !alertClean.contains(prodClean)) {
      return false;
    }
    final aColors = _extractColors(alertRaw);
    final pColors = _extractColors(prodRaw);
    if (aColors.isNotEmpty &&
        pColors.isNotEmpty &&
        aColors.intersection(pColors).isEmpty) {
      return false;
    }
    final aNums = _extractSpecNumbers(_stripRemaining(alertRaw));
    final pNums = _extractSpecNumbers(_stripRemaining(prodRaw));
    if (aNums.isNotEmpty && pNums.isNotEmpty) {
      final shorter = alertClean.length <= prodClean.length ? aNums : pNums;
      final longer = alertClean.length <= prodClean.length ? pNums : aNums;
      if (!shorter.every(longer.contains)) return false;
    }
    return true;
  }
}
