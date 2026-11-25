part of 'mobile_checkout_controller.dart';

extension _MobileCheckoutHelpers on MobileCheckoutController {
  Future<Map<String, String>> _settings(dynamic conn) async {
    final keys = [
      'point_enabled',
      'point_redemption_rate',
      'vat_rate',
      'allow_negative_stock',
      'slink_checkout_vat_mode',
    ];
    final params = <String, String>{};
    final placeholders = <String>[];
    for (var i = 0; i < keys.length; i++) {
      final key = 'key$i';
      placeholders.add(':$key');
      params[key] = keys[i];
    }
    final rows = await conn.execute(
      'SELECT setting_key, setting_value FROM system_settings WHERE setting_key IN (${placeholders.join(',')})',
      params,
    );
    final values = <String, String>{
      'pointEnabled': 'false',
      'pointRedemptionRate': '0',
      'vatRate': '7',
      'allowNegativeStock': 'true',
      'vatMode': 'included',
    };
    for (final row in rows.rows) {
      final data = row.assoc();
      switch (data['setting_key']) {
        case 'point_enabled':
          values['pointEnabled'] =
              data['setting_value']?.toString().toLowerCase() ?? 'false';
        case 'point_redemption_rate':
          values['pointRedemptionRate'] =
              data['setting_value']?.toString() ?? '0';
        case 'vat_rate':
          values['vatRate'] = data['setting_value']?.toString() ?? '7';
        case 'allow_negative_stock':
          values['allowNegativeStock'] =
              data['setting_value']?.toString().toLowerCase() ?? 'true';
        case 'slink_checkout_vat_mode':
          values['vatMode'] =
              data['setting_value']?.toString().toLowerCase() ?? 'none';
      }
    }
    if (!['none', 'excluded', 'included'].contains(values['vatMode'])) {
      throw StateError('Invalid server VAT mode');
    }
    return values;
  }

  Map<String, double> _vat(double base, String mode, double rate) {
    if (base < 0 || !base.isFinite || rate < 0 || !rate.isFinite) {
      throw StateError('Invalid calculated total');
    }
    base = _round2(base);
    if (mode == 'excluded') {
      final vat = _round2(base * rate / 100);
      return {'vat': vat, 'grandTotal': _round2(base + vat)};
    }
    if (mode == 'included') {
      return {'vat': _round2(base * rate / (100 + rate)), 'grandTotal': base};
    }
    return {'vat': 0, 'grandTotal': base};
  }

  double _round2(double value) => (value * 100).roundToDouble() / 100;

  Future<void> _refreshPoints(dynamic conn, int customerId) async {
    final total = await conn.execute(
      '''SELECT COALESCE(SUM(points_earned - points_used), 0) AS total FROM point_ledger
      WHERE customer_id = :id AND (expires_at IS NULL OR expires_at > NOW())''',
      {'id': customerId},
    );
    await conn.execute(
      'UPDATE customer SET currentPoints = :points WHERE id = :id',
      {'points': total.rows.first.assoc()['total'], 'id': customerId},
    );
  }

  Future<String> _hash(dynamic conn, String canonical) async {
    final result = await conn.execute('SELECT SHA2(:payload, 256) AS hash', {
      'payload': canonical,
    });
    return result.rows.first.assoc()['hash'].toString();
  }

  Future<Response> _existing(
    Map<String, String?> row,
    String key,
    String hash,
    dynamic conn,
  ) async {
    final check = await conn.execute(
      'SELECT mobilePayloadHash FROM `order` WHERE mobileIdempotencyKey = :key',
      {'key': key},
    );
    if (check.rows.first.assoc()['mobilePayloadHash'] != hash) {
      return Response(
        409,
        body: jsonEncode({
          'error': 'clientRequestId was already used with different data',
        }),
        headers: {'content-type': 'application/json'},
      );
    }
    return Response.ok(
      jsonEncode({
        'success': true,
        'duplicate': true,
        'orderId': int.parse(row['id']!),
        'subtotal': double.parse(row['total']!),
        'discount': double.parse(row['discount']!),
        'grandTotal': double.parse(row['grandTotal']!),
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  Future<void> _ensureSchema(dynamic conn) async {
    await _ensureColumn(
      conn,
      'order',
      'mobileIdempotencyKey',
      'VARCHAR(64) NULL',
    );
    await _ensureColumn(conn, 'order', 'mobilePayloadHash', 'CHAR(64) NULL');
    final index = await conn.execute(
      "SHOW INDEX FROM `order` WHERE Key_name = 'idx_order_mobile_idempotency'",
    );
    if (index.rows.isEmpty) {
      await conn.execute(
        'ALTER TABLE `order` ADD UNIQUE KEY idx_order_mobile_idempotency (mobileIdempotencyKey)',
      );
    }
  }

  Future<void> _ensureColumn(
    dynamic conn,
    String table,
    String column,
    String definition,
  ) async {
    final result = await conn.execute(
      'SHOW COLUMNS FROM `$table` LIKE :column',
      {'column': column},
    );
    if (result.rows.isEmpty) {
      await conn.execute(
        'ALTER TABLE `$table` ADD COLUMN `$column` $definition',
      );
    }
  }

  int _nonNegativeInt(dynamic value, String name) {
    final parsed = int.tryParse(value.toString());
    if (parsed == null || parsed < 0) {
      throw FormatException('$name must be a non-negative integer');
    }
    return parsed;
  }

  int? _positiveIntOrNull(dynamic value) {
    final parsed = int.tryParse(value?.toString() ?? '');
    return parsed != null && parsed > 0 ? parsed : null;
  }

  Response _bad(String message) => Response.badRequest(
    body: jsonEncode({'error': message}),
    headers: {'content-type': 'application/json'},
  );
  Response _forbidden(String message) => Response.forbidden(
    jsonEncode({'error': message}),
    headers: {'content-type': 'application/json'},
  );
}
