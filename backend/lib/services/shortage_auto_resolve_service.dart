import 'package:mysql_client_plus/mysql_client_plus.dart';

class ShortageAutoResolveService {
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

  static Future<void> ensureSchema(MySQLConnection conn) async {
    if (_schemaEnsured) return;
    final colRes = await conn.execute(
      "SHOW COLUMNS FROM shortage_logs LIKE 'product_id'",
    );
    if (colRes.rows.isEmpty) {
      await conn.execute(
        'ALTER TABLE shortage_logs ADD COLUMN product_id INT NULL AFTER id',
      );
    }
    final idxRes = await conn.execute(
      "SHOW INDEX FROM shortage_logs WHERE Key_name = 'idx_shortage_logs_product_id'",
    );
    if (idxRes.rows.isEmpty) {
      await conn.execute(
        'ALTER TABLE shortage_logs ADD INDEX idx_shortage_logs_product_id (product_id)',
      );
    }
    _schemaEnsured = true;
  }

  static Future<int?> resolveProductIdByName(
    MySQLConnection conn,
    String itemName,
  ) async {
    final clean = _stripRemaining(itemName);
    if (clean.isEmpty) return null;
    final res = await conn.execute(
      'SELECT id FROM product WHERE isActive = 1 AND deletedAt IS NULL AND name = :name LIMIT 1',
      {'name': clean},
    );
    if (res.rows.isEmpty) return null;
    return int.tryParse(res.rows.first.assoc()['id']?.toString() ?? '');
  }

  static Future<List<int>> resolveMatchingOpenShortages(
    MySQLConnection conn, {
    List<int> productIds = const [],
    List<String> productNames = const [],
  }) async {
    await ensureSchema(conn);

    final seedIds = productIds.where((id) => id > 0).toSet();
    final cleanNames =
        productNames.map(_stripRemaining).where((n) => n.isNotEmpty).toSet();
    if (seedIds.isEmpty && cleanNames.isEmpty) return const [];

    final openRes = await conn.execute(
      "SELECT id, product_id, item_name FROM shortage_logs WHERE status = 'open'",
    );
    if (openRes.rows.isEmpty) return const [];

    if (cleanNames.isNotEmpty) {
      final params = <String, dynamic>{};
      final placeholders = <String>[];
      var i = 0;
      for (final name in cleanNames) {
        final key = 'n$i';
        placeholders.add(':$key');
        params[key] = name;
        i++;
      }
      final pRes = await conn.execute(
        'SELECT id FROM product WHERE isActive = 1 AND deletedAt IS NULL AND name IN (${placeholders.join(',')})',
        params,
      );
      for (final row in pRes.rows) {
        final id = int.tryParse(row.assoc()['id']?.toString() ?? '') ?? 0;
        if (id > 0) seedIds.add(id);
      }
    }

    final expandedIds = await _expandComponentProductIds(conn, seedIds);
    final expandedNames = <String>{...cleanNames};

    if (expandedIds.isNotEmpty) {
      final nameRes = await conn.execute(
        'SELECT name FROM product WHERE id IN (${expandedIds.join(',')})',
      );
      for (final row in nameRes.rows) {
        final n = row.assoc()['name']?.toString().trim() ?? '';
        if (n.isNotEmpty) expandedNames.add(n);
      }
    }

    final matchedIds = <int>[];
    for (final row in openRes.rows) {
      final map = row.assoc();
      final alertId = int.tryParse(map['id']?.toString() ?? '') ?? 0;
      if (alertId <= 0) continue;
      final alertProductId =
          int.tryParse(map['product_id']?.toString() ?? '') ?? 0;
      final alertName = map['item_name']?.toString() ?? '';

      var matched = alertProductId > 0 && expandedIds.contains(alertProductId);
      if (!matched) {
        final alertClean = _normalizeKey(alertName);
        if (alertClean.isNotEmpty) {
          matched = expandedNames.any(
            (prodName) => _isSafeNameMatch(alertName, prodName, alertClean),
          );
        }
      }
      if (matched) matchedIds.add(alertId);
    }

    if (matchedIds.isNotEmpty) {
      await conn.execute(
        "UPDATE shortage_logs SET status = 'ordered', ordered_at = NOW() "
        "WHERE status = 'open' AND id IN (${matchedIds.join(',')})",
      );
    }
    return matchedIds;
  }

  static Future<Set<int>> _expandComponentProductIds(
    MySQLConnection conn,
    Set<int> seedIds,
  ) async {
    final expanded = seedIds.where((id) => id > 0).toSet();
    if (expanded.isEmpty) return expanded;
    var frontier = Set<int>.from(expanded);
    for (var hop = 0; hop < 2 && frontier.isNotEmpty; hop++) {
      final res = await conn.execute(
        'SELECT parent_product_id, child_product_id FROM product_components '
        'WHERE parent_product_id IN (${frontier.join(',')}) '
        'OR child_product_id IN (${frontier.join(',')})',
      );
      final next = <int>{};
      for (final row in res.rows) {
        final map = row.assoc();
        final pid = int.tryParse(map['parent_product_id']?.toString() ?? '') ?? 0;
        final cid = int.tryParse(map['child_product_id']?.toString() ?? '') ?? 0;
        if (pid > 0 && expanded.add(pid)) next.add(pid);
        if (cid > 0 && expanded.add(cid)) next.add(cid);
      }
      frontier = next;
    }
    return expanded;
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

  static Set<String> _extractSpecNumbers(String s) =>
      RegExp(r'\d+(?:[.*xX/]\d+)*')
          .allMatches(s)
          .map((m) => m.group(0)!.toLowerCase().replaceAll('x', '*'))
          .toSet();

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
