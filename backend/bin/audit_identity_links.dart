import 'dart:convert';
import 'dart:io';
import 'package:backend/db_config.dart';

/// Read-only inventory. Does not print credentials or customer personal data.
Future<void> main(List<String> args) async {
  final conn = await DbConfig().connection;
  try {
    await conn.execute('START TRANSACTION READ ONLY');
    for (final table in ['employee_profile', 'user', 'customer', 'vehicle_settings',
      'delivery_history', 'delivery_jobs', 'attendance_log', 'leave_request',
      'advance_payment', 'shop_work_logs']) {
      final columns = await conn.execute('SHOW COLUMNS FROM `$table`');
      final count = await conn.execute('SELECT COUNT(*) AS count FROM `$table`');
      stdout.writeln(jsonEncode({'table': table, 'count': count.rows.first.assoc(),
        'columns': columns.rows.map((r) => r.colByName('Field')).toList()}));
    }
    for (final entry in {
      'employees_without_account': 'SELECT COUNT(*) AS count FROM employee_profile WHERE user_id IS NULL',
      'duplicate_employee_accounts': 'SELECT COUNT(*) AS count FROM (SELECT user_id FROM employee_profile WHERE user_id IS NOT NULL GROUP BY user_id HAVING COUNT(*) > 1) t',
      'duplicate_employee_firebase_ids': "SELECT COUNT(*) AS count FROM (SELECT firebase_uid FROM employee_profile WHERE firebase_uid IS NOT NULL AND firebase_uid != '' GROUP BY firebase_uid HAVING COUNT(*) > 1) t",
      'history_without_order': 'SELECT COUNT(*) AS count FROM delivery_history h LEFT JOIN `order` o ON o.id = h.orderId WHERE o.id IS NULL',
      'duplicate_customer_names': 'SELECT COUNT(*) AS count FROM (SELECT firstName, lastName FROM customer GROUP BY firstName, lastName HAVING COUNT(*) > 1) t',
    }.entries) {
      final result = await conn.execute(entry.value);
      stdout.writeln(jsonEncode({'check': entry.key, 'result': result.rows.first.assoc()}));
    }
    if (args.isNotEmpty) {
      final docs = jsonDecode(await File(args.first).readAsString()) as List;
      final customers = await conn.execute('SELECT id, firstName, lastName, phone FROM customer WHERE isDeleted = 0');
      String phone(dynamic value) => (value?.toString() ?? '').replaceAll(RegExp(r'[^0-9]'), '');
      final matches = <Map<String, dynamic>>[];
      var exact = 0, ambiguous = 0, unmatched = 0;
      for (final raw in docs) {
        final fields = raw['fields'] as Map;
        final number = phone(fields['phone_number']?['stringValue']);
        final name = (fields['name']?['stringValue'] ?? '').toString().trim();
        final found = customers.rows.where((row) {
          final sqlName = '${row.colByName('firstName') ?? ''} ${row.colByName('lastName') ?? ''}'.trim();
          return number.isNotEmpty && phone(row.colByName('phone')) == number && sqlName == name;
        }).toList();
        if (found.length == 1) { exact++; } else if (found.isEmpty) { unmatched++; } else { ambiguous++; }
        matches.add({'firebase_id': raw['name'].toString().split('/').last,
          'candidate_sql_ids': found.map((r) => r.colByName('id')).toList(),
          'status': found.length == 1 ? 'review_exact_name_phone' : found.isEmpty ? 'unmatched' : 'ambiguous'});
      }
      stdout.writeln(jsonEncode({'check': 'firebase_customer_comparison', 'exact_name_phone_candidates': exact,
        'unmatched': unmatched, 'ambiguous': ambiguous, 'automatic_changes': 0}));
      if (args.length > 1) await File(args[1]).writeAsString(jsonEncode(matches));
    }
    await conn.execute('ROLLBACK');
  } finally {
    await conn.close();
  }
}
