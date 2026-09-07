import 'package:excel/excel.dart';

class VehicleMaintenanceSheetBuilder {
  /// Builds a single vehicle maintenance sheet formatted for A4 printing
  static void buildMaintenanceSheet({
    required Excel excel,
    required String sheetName,
    required List<Map<String, dynamic>> logs,
    required double initialOdometer,
  }) {
    String cleanSheetName = sheetName.replaceAll(RegExp(r'[\\/:*?"<>|\[\]]'), '_');
    if (cleanSheetName.length > 31) {
      cleanSheetName = cleanSheetName.substring(0, 31);
    }

    // Sort by date ascending
    final sortedLogs = List<Map<String, dynamic>>.from(logs);
    sortedLogs.sort((a, b) {
      DateTime da = DateTime.tryParse(a['completedAt']?.toString() ?? '') ?? DateTime(2000);
      DateTime db = DateTime.tryParse(b['completedAt']?.toString() ?? '') ?? DateTime(2000);
      return da.compareTo(db);
    });

    final Sheet sheet = excel[cleanSheetName];

    // Row 1: Title (Merged A1 to F1)
    sheet.merge(CellIndex.indexByString("A1"), CellIndex.indexByString("F1"));
    var titleCell = sheet.cell(CellIndex.indexByString("A1"));
    titleCell.value = TextCellValue("บันทึกการบำรุงรักษารถ");
    titleCell.cellStyle = CellStyle(
      bold: true,
      horizontalAlign: HorizontalAlign.Center,
      verticalAlign: VerticalAlign.Center,
      fontSize: 16,
    );

    final headerStyle = CellStyle(
      bold: true,
      horizontalAlign: HorizontalAlign.Center,
      verticalAlign: VerticalAlign.Center,
      textWrapping: TextWrapping.WrapText,
    );

    // Row 2 & 3: Headers
    // A2:A3 -> ว/ด/ป
    sheet.merge(CellIndex.indexByString("A2"), CellIndex.indexByString("A3"));
    sheet.cell(CellIndex.indexByString("A2"))
      ..value = TextCellValue('ว/ด/ป')
      ..cellStyle = headerStyle;

    // B2:B3 -> เลขไมล์ออก
    sheet.merge(CellIndex.indexByString("B2"), CellIndex.indexByString("B3"));
    sheet.cell(CellIndex.indexByString("B2"))
      ..value = TextCellValue('เลขไมล์ออก')
      ..cellStyle = headerStyle;

    // C2:C3 -> เลขไมล์กลับ
    sheet.merge(CellIndex.indexByString("C2"), CellIndex.indexByString("C3"));
    sheet.cell(CellIndex.indexByString("C2"))
      ..value = TextCellValue('เลขไมล์กลับ')
      ..cellStyle = headerStyle;

    // D2 -> ตรวจเช็คหรือซ่อมบำรุง
    sheet.cell(CellIndex.indexByString("D2"))
      ..value = TextCellValue('ตรวจเช็คหรือซ่อมบำรุง')
      ..cellStyle = headerStyle;
    // D3 -> 10หัวข้อที่กำหนดให้
    sheet.cell(CellIndex.indexByString("D3"))
      ..value = TextCellValue('10หัวข้อที่กำหนดให้')
      ..cellStyle = headerStyle;

    // E2:E3 -> หมายเหตุ
    sheet.merge(CellIndex.indexByString("E2"), CellIndex.indexByString("E3"));
    sheet.cell(CellIndex.indexByString("E2"))
      ..value = TextCellValue('หมายเหตุ')
      ..cellStyle = headerStyle;

    // F2:F3 -> ลงชื่อ
    sheet.merge(CellIndex.indexByString("F2"), CellIndex.indexByString("F3"));
    sheet.cell(CellIndex.indexByString("F2"))
      ..value = TextCellValue('ลงชื่อ')
      ..cellStyle = headerStyle;

    // Adjust Column Widths to fit A4 nicely
    sheet.setColumnWidth(0, 10); // Date
    sheet.setColumnWidth(1, 12); // Start Odo
    sheet.setColumnWidth(2, 12); // End Odo
    sheet.setColumnWidth(3, 22); // Maintenance
    sheet.setColumnWidth(4, 10); // Note
    sheet.setColumnWidth(5, 12); // Sign

    // Generate Rows
    double currentOdo = initialOdometer;
    int rowIndex = 3; // Data starts at row index 3 (4th row)

    final contentStyle = CellStyle(
      horizontalAlign: HorizontalAlign.Center,
      verticalAlign: VerticalAlign.Center,
    );

    for (var job in sortedLogs) {
      DateTime date =
          DateTime.tryParse(job['completedAt']?.toString() ?? '') ?? DateTime.now();
      final thaiYear = date.year + 543;
      final dateStr =
          '${date.day}/${date.month}/${thaiYear.toString().substring(2)}';

      double distance =
          double.tryParse(job['distanceKm']?.toString() ?? '0') ?? 0.0;
      if (distance == 0.0) continue;

      double startOdo = currentOdo;
      double endOdo = startOdo + distance;

      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex))
        ..value = TextCellValue(dateStr)
        ..cellStyle = contentStyle;

      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: rowIndex))
        ..value = DoubleCellValue(double.parse(startOdo.toStringAsFixed(1)))
        ..cellStyle = contentStyle;

      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: rowIndex))
        ..value = DoubleCellValue(double.parse(endOdo.toStringAsFixed(1)))
        ..cellStyle = contentStyle;

      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: rowIndex))
        ..value = TextCellValue('-')
        ..cellStyle = contentStyle;

      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: rowIndex))
        ..value = TextCellValue('-')
        ..cellStyle = contentStyle;

      currentOdo = endOdo;
      rowIndex++;
    }
  }

  /// Resolve initial odometer matching vehicle name/plate keys
  static double resolveInitialOdometer(
      String vehicleKey, Map<String, double> initialOdometers) {
    double currentOdo = initialOdometers[vehicleKey] ?? 0.0;
    if (currentOdo == 0.0) {
      for (final k in initialOdometers.keys) {
        if (vehicleKey.contains(k) || k.contains(vehicleKey)) {
          currentOdo = initialOdometers[k]!;
          break;
        }
      }
    }
    return currentOdo;
  }
}
