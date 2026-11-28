import '../../services/mysql_service.dart';
import '../../models/hr/special_holiday.dart';

class SpecialHolidayRepository {
  final MySQLService _db = MySQLService();
  static bool _schemaEnsured = false;

  Future<void> _ensureSchema() async {
    if (_schemaEnsured) return;
    await _db.ensureColumn(
      'special_holiday',
      'holiday_type',
      "VARCHAR(20) NOT NULL DEFAULT 'FULL_DAY'",
    );
    _schemaEnsured = true;
  }

  Future<void> initTable() async {
    await _db.execute('''
      CREATE TABLE IF NOT EXISTS special_holiday (
        id INT PRIMARY KEY AUTO_INCREMENT,
        date DATE UNIQUE NOT NULL,
        name VARCHAR(255) NOT NULL,
        holiday_type VARCHAR(20) NOT NULL DEFAULT 'FULL_DAY',
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      )
    ''');
    await _ensureSchema();
  }

  Future<void> addHoliday(
    DateTime date,
    String name, {
    String holidayType = SpecialHoliday.fullDay,
  }) async {
    await _ensureSchema();
    final normalizedType = SpecialHoliday.normalizeType(holidayType);
    await _db.execute('''
      INSERT INTO special_holiday (date, name, holiday_type)
      VALUES (:date, :name, :holiday_type)
      ON DUPLICATE KEY UPDATE
        name = :name,
        holiday_type = :holiday_type
    ''', {
      'date': date.toIso8601String().split('T')[0],
      'name': name,
      'holiday_type': normalizedType,
    });
  }

  Future<void> removeHoliday(DateTime date) async {
    await _db.execute('''
      DELETE FROM special_holiday WHERE date = :date
    ''', {
      'date': date.toIso8601String().split('T')[0],
    });
  }

  Future<bool> isSpecialHoliday(DateTime date) async {
    final results = await _db.query('''
      SELECT 1 FROM special_holiday WHERE date = :date LIMIT 1
    ''', {
      'date': date.toIso8601String().split('T')[0],
    });
    return results.isNotEmpty;
  }

  Future<List<SpecialHoliday>> getAllHolidays() async {
    await _ensureSchema();
    final results = await _db.query('''
      SELECT * FROM special_holiday ORDER BY date DESC
    ''');
    return results.map((row) => SpecialHoliday.fromJson(row)).toList();
  }

  Future<List<SpecialHoliday>> getHolidaysInRange(DateTime start, DateTime end) async {
    await _ensureSchema();
    final results = await _db.query('''
      SELECT * FROM special_holiday
      WHERE date >= :start AND date <= :end
      ORDER BY date ASC
    ''', {
      'start': start.toIso8601String().split('T')[0],
      'end': end.toIso8601String().split('T')[0],
    });
    return results.map((row) => SpecialHoliday.fromJson(row)).toList();
  }

  Future<Map<String, SpecialHoliday>> getHolidayMapInRange(
    DateTime start,
    DateTime end,
  ) async {
    final list = await getHolidaysInRange(start, end);
    return {for (final h in list) h.dateKey: h};
  }
}
