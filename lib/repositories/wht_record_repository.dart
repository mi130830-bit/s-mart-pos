import 'package:flutter/foundation.dart';
import '../models/wht_record.dart';
import '../services/mysql_service.dart';

class WhtRecordRepository {
  final MySQLService _db;
  static bool _tableEnsured = false;

  WhtRecordRepository({MySQLService? db}) : _db = db ?? MySQLService();

  Future<void> _ensureTable() async {
    if (!_db.isConnected()) {
      await _db.connect();
    }
    if (_tableEnsured) return;

    await _db.execute('''
      CREATE TABLE IF NOT EXISTS wht_records (
        id INT AUTO_INCREMENT PRIMARY KEY,
        doc_no VARCHAR(40) NOT NULL,
        form_type VARCHAR(16) NOT NULL DEFAULT 'PND53',
        payment_date DATE NOT NULL,
        payee_name VARCHAR(255) NOT NULL,
        payee_tax_id VARCHAR(20) NOT NULL DEFAULT '',
        payee_address TEXT NOT NULL,
        income_type_code VARCHAR(32) NOT NULL DEFAULT 'SERVICE_3',
        income_description VARCHAR(255) NOT NULL,
        gross_amount DECIMAL(14, 2) NOT NULL DEFAULT 0.00,
        wht_rate DECIMAL(8, 4) NOT NULL DEFAULT 0.0300,
        wht_amount DECIMAL(14, 2) NOT NULL DEFAULT 0.00,
        payer_condition VARCHAR(24) NOT NULL DEFAULT 'WITHHOLD',
        note TEXT NULL,
        source_type VARCHAR(32) NULL,
        source_id INT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        INDEX idx_wht_payment_date (payment_date),
        INDEX idx_wht_form_type (form_type)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ''');
    _tableEnsured = true;
  }

  Future<List<WhtRecord>> getByMonth(
    int year,
    int month, {
    String? formType,
  }) async {
    final start = DateTime(year, month, 1);
    final end = DateTime(year, month + 1, 0, 23, 59, 59);
    return getByDateRange(start, end, formType: formType);
  }

  Future<List<WhtRecord>> getByDateRange(
    DateTime start,
    DateTime end, {
    String? formType,
  }) async {
    try {
      await _ensureTable();
      final startStr = _fmtSqlDate(start);
      final endStr = _fmtSqlDate(end);

      String sql = '''
        SELECT * FROM wht_records
        WHERE payment_date BETWEEN :start AND :end
      ''';
      final params = <String, dynamic>{
        'start': startStr,
        'end': endStr,
      };
      if (formType != null && formType.isNotEmpty) {
        sql += ' AND form_type = :formType';
        params['formType'] = formType;
      }
      sql += ' ORDER BY payment_date ASC, id ASC';

      final rows = await _db.query(sql, params);
      return rows.map((r) => WhtRecord.fromJson(r)).toList();
    } catch (e) {
      debugPrint('❌ [WhtRecordRepository] getByDateRange: $e');
      rethrow;
    }
  }

  Future<String> getNextDocNo(DateTime date) async {
    await _ensureTable();
    final beYearShort = (date.year + 543).toString().substring(2);
    final mm = date.month.toString().padLeft(2, '0');
    final prefix = 'WHT-$beYearShort$mm-';

    final rows = await _db.query(
      'SELECT doc_no FROM wht_records WHERE doc_no LIKE :prefix ORDER BY id DESC LIMIT 1',
      {'prefix': '$prefix%'},
    );
    int nextSeq = 1;
    if (rows.isNotEmpty) {
      final lastDoc = rows.first['doc_no']?.toString() ?? '';
      final tail = lastDoc.replaceFirst(prefix, '');
      final parsed = int.tryParse(tail);
      if (parsed != null) nextSeq = parsed + 1;
    }
    return '$prefix${nextSeq.toString().padLeft(3, '0')}';
  }

  Future<int> save(WhtRecord record) async {
    await _ensureTable();
    final docNo = record.docNo.trim().isEmpty
        ? await getNextDocNo(record.paymentDate)
        : record.docNo.trim();

    final params = <String, dynamic>{
      'doc_no': docNo,
      'form_type': record.formType,
      'payment_date': _fmtSqlDate(record.paymentDate),
      'payee_name': record.payeeName.trim(),
      'payee_tax_id': record.cleanPayeeTaxId,
      'payee_address': record.payeeAddress.trim(),
      'income_type_code': record.incomeTypeCode,
      'income_description': record.incomeDescription.trim(),
      'gross_amount': record.grossAmount,
      'wht_rate': record.whtRate,
      'wht_amount': record.whtAmount,
      'payer_condition': record.payerCondition,
      'note': (record.note ?? '').trim().isEmpty ? null : record.note!.trim(),
      'source_type': record.sourceType,
      'source_id': record.sourceId,
    };

    if (record.id <= 0) {
      final res = await _db.execute('''
        INSERT INTO wht_records (
          doc_no, form_type, payment_date, payee_name, payee_tax_id,
          payee_address, income_type_code, income_description,
          gross_amount, wht_rate, wht_amount, payer_condition,
          note, source_type, source_id
        ) VALUES (
          :doc_no, :form_type, :payment_date, :payee_name, :payee_tax_id,
          :payee_address, :income_type_code, :income_description,
          :gross_amount, :wht_rate, :wht_amount, :payer_condition,
          :note, :source_type, :source_id
        )
      ''', params);
      return res.lastInsertID.toInt();
    } else {
      params['id'] = record.id;
      await _db.execute('''
        UPDATE wht_records SET
          doc_no = :doc_no,
          form_type = :form_type,
          payment_date = :payment_date,
          payee_name = :payee_name,
          payee_tax_id = :payee_tax_id,
          payee_address = :payee_address,
          income_type_code = :income_type_code,
          income_description = :income_description,
          gross_amount = :gross_amount,
          wht_rate = :wht_rate,
          wht_amount = :wht_amount,
          payer_condition = :payer_condition,
          note = :note,
          source_type = :source_type,
          source_id = :source_id
        WHERE id = :id
      ''', params);
      return record.id;
    }
  }

  Future<void> delete(int id) async {
    await _ensureTable();
    await _db.execute('DELETE FROM wht_records WHERE id = :id', {'id': id});
  }

  String _fmtSqlDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
