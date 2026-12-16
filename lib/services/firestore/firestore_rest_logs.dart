part of '../firestore_rest_service.dart';

extension FirestoreRestLogs on FirestoreRestService {
  Future<FirestoreResult<List<Map<String, dynamic>>>> getShopWorkLogs() async {
    final sevenDaysAgo = DateTime.now().subtract(const Duration(days: 7));

    final payload = {
      "structuredQuery": {
        "from": [{"collectionId": "shop_work_logs"}],
        "where": {
          "fieldFilter": {
            "field": {"fieldPath": "logged_at"},
            "op": "GREATER_THAN_OR_EQUAL",
            "value": {
              "timestampValue": sevenDaysAgo.toUtc().toIso8601String()
            }
          }
        },
        "orderBy": [
          {
            "field": {"fieldPath": "logged_at"},
            "direction": "DESCENDING"
          }
        ],
        "limit": 20
      }
    };

    final response = await _sendRequest(
      method: 'POST',
      uri: Uri.parse('${FirestoreRestService.baseUrl}:runQuery'),
      payload: payload,
      logPrefix: 'getShopWorkLogs',
    );

    if (!response.isSuccess) return FirestoreResult.failure(response.errorMessage);

    final data = response.data;
    final results = <Map<String, dynamic>>[];
    if (data is List<dynamic>) {
      for (var item in data) {
        if (item.containsKey('document')) {
          final mappedDoc = _parseDocument(item['document'] as Map<String, dynamic>);
          if (mappedDoc['logged_at'] is DateTime) {
            mappedDoc['created_at'] = mappedDoc['logged_at'];
          }
          results.add(mappedDoc);
        }
      }
    }
    LoggerService.debug('FirestoreREST', 'REST Response: POST /shop_work_logs:runQuery - Success (${results.length} logs)');
    return FirestoreResult.success(results);
  }

  /// ลบเอกสารค้างเก่าใน Firestore (> 7 วัน) เพื่อกันฐานข้อมูลคลาวด์โตเกินจำเป็น
  Future<int> purgeExpiredFirestoreDocs({
    Duration maxAge = const Duration(days: 7),
  }) async {
    const collections = [
      'jobs',
      'commands',
      'stock_alerts',
      'shop_work_logs',
      'holiday_logs',
      'advance_money_requests',
      'attendance_logs',
      'orders',
    ];
    const dateKeys = [
      'created_at',
      'createdAt',
      'logged_at',
      'loggedAt',
      'updated_at',
      'completed_at',
      'timestamp',
    ];
    final cutoff = DateTime.now().toUtc().subtract(maxAge);
    int deleted = 0;

    for (final col in collections) {
      try {
        final response = await _sendRequest(
          method: 'POST',
          uri: Uri.parse('${FirestoreRestService.baseUrl}:runQuery'),
          payload: {
            'structuredQuery': {
              'from': [
                {'collectionId': col}
              ],
              'limit': 200,
            },
          },
          logPrefix: 'purge:$col',
        );
        if (!response.isSuccess || response.data is! List<dynamic>) continue;
        for (final item in (response.data as List<dynamic>)) {
          if (item is! Map || !item.containsKey('document')) continue;
          final parsed = _parseDocument(item['document'] as Map<String, dynamic>);
          final docId = parsed['id']?.toString() ?? '';
          if (docId.isEmpty) continue;
          DateTime? docTime;
          for (final k in dateKeys) {
            final v = parsed[k];
            if (v is DateTime) {
              docTime = v.toUtc();
              break;
            }
            if (v != null) {
              final dt = DateTime.tryParse(v.toString());
              if (dt != null) {
                docTime = dt.toUtc();
                break;
              }
            }
          }
          if (docTime != null && docTime.isBefore(cutoff)) {
            final del = await removeDocument(col, docId);
            if (del.isSuccess) deleted++;
          }
        }
      } catch (_) {}
    }
    return deleted;
  }
}
