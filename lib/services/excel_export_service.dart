import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';
import '../repositories/delivery_history_repository.dart';
import 'excel/vehicle_maintenance_sheet_builder.dart';
import 'excel/vehicle_normalizer.dart';

export 'excel/vehicle_maintenance_sheet_builder.dart';
export 'excel/vehicle_normalizer.dart';

class ExcelExportService {
  final DeliveryHistoryRepository _repo;

  ExcelExportService({DeliveryHistoryRepository? repo})
      : _repo = repo ?? DeliveryHistoryRepository();

  // ✅ Main export method — รับข้อมูลที่โหลดจาก MySQL แล้ว แยก Sheet ตามรถ
  Future<bool> exportDeliveryReport(
    List<Map<String, dynamic>> records,
    DateTime startDate,
    DateTime endDate, {
    List<Map<String, dynamic>>? allVehicles,
    Map<String, double>? initialOdometers,
  }) async {
    try {
      if (records.isEmpty) {
        debugPrint('⚠️ [ExcelExport] No records to export.');
        return false;
      }

      // Auto-fetch if not provided
      List<Map<String, dynamic>> vehiclesToUse = allVehicles ?? [];
      if (vehiclesToUse.isEmpty) {
        vehiclesToUse = await VehicleNormalizer.fetchVehicles();
      }

      // Group by Vehicle (แยก Sheet ตามรถ)
      final Map<String, List<Map<String, dynamic>>> groupedJobs = {};
      for (var record in records) {
        String vehicle = record['vehiclePlate']?.toString().trim().toUpperCase() ?? '';
        String driver = record['driverName']?.toString().trim() ?? '';

        // Fallback for old data: If vehicle is empty but driver contains common truck names
        if (vehicle.isEmpty && driver.contains(',')) {
          final parts = driver.split(',').map((e) => e.trim()).toList();
          final lastPart = parts.last;
          if (lastPart.contains('รถ') ||
              lastPart.contains('ดั้ม') ||
              lastPart.contains('กระบะ') ||
              lastPart.contains('กะบะ') ||
              lastPart.contains('ใหญ่') ||
              lastPart.contains('เล็ก') ||
              lastPart.contains('โฟล์ค') ||
              lastPart.contains('ลิฟท์')) {
            vehicle = lastPart.toUpperCase();
            driver = parts.sublist(0, parts.length - 1).join(', ');
            record['driverName'] = driver;
          }
        }

        vehicle = VehicleNormalizer.normalizeVehicleName(
          rawVehicle: vehicle,
          vehicles: vehiclesToUse,
        );

        String sheetName = vehicle.replaceAll(RegExp(r'[\\/:*?"<>|\[\]]'), '_');
        if (sheetName.length > 31) sheetName = sheetName.substring(0, 31);

        groupedJobs.putIfAbsent(sheetName, () => []).add(record);
      }

      var excel = Excel.createExcel();
      excel.delete('Sheet1');

      for (final entry in groupedJobs.entries) {
        final sheetName = entry.key;
        final logs = entry.value;

        final Sheet sheet = excel[sheetName];

        // ── Header Row ──
        final headers = [
          'วันที่',
          'ลูกค้า',
          'สถานที่ส่ง',
          'เบอร์โทร',
          'คนขับ/รถ',
          'ยอดเงิน',
          'Google Maps ลิงก์',
          'เลขบิล (POS)',
          'ระยะทาง (กม.)',
          'ต้นทุนน้ำมัน (฿)',
        ];

        for (int i = 0; i < headers.length; i++) {
          final cell = sheet.cell(
              CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0));
          cell.value = TextCellValue(headers[i]);
          cell.cellStyle = CellStyle(
            bold: true,
            backgroundColorHex: ExcelColor.fromHexString('#1E3A5F'),
            fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
          );
        }

        // ── Data Rows ──
        int rowIndex = 1;
        double subtotal = 0;
        double totalDistance = 0;
        double totalFuelCost = 0;
        for (var record in logs) {
          String dateStr = '';
          final rawDate = record['completedAt']?.toString() ?? '';
          if (rawDate.isNotEmpty) {
            try {
              final dt = DateTime.parse(rawDate);
              dateStr = DateFormat('dd/MM/yyyy HH:mm').format(dt);
            } catch (_) {
              dateStr = rawDate;
            }
          }

          final double amount =
              double.tryParse(record['totalAmount']?.toString() ?? '0') ?? 0.0;
          subtotal += amount;

          final String customerName = record['customerName']?.toString() ?? '';
          final String address = record['customerAddress']?.toString() ?? '';
          final String phone = record['customerPhone']?.toString() ?? '-';

          String driverLabel = 'ไม่ระบุ';
          String vehicle = record['vehiclePlate']?.toString().trim() ?? '';
          String driver = record['driverName']?.toString().trim() ?? '';
          if (driver.isNotEmpty && vehicle.isNotEmpty) {
            driverLabel = '$driver ($vehicle)';
          } else if (driver.isNotEmpty) {
            driverLabel = driver;
          } else if (vehicle.isNotEmpty) {
            driverLabel = vehicle;
          }

          String mapLink = '-';
          final String gpsUrl = record['locationUrl']?.toString() ?? '';
          if (gpsUrl.isNotEmpty) {
            mapLink = gpsUrl;
          }

          final double distanceKm =
              double.tryParse(record['distanceKm']?.toString() ?? '0') ?? 0.0;
          final double fuelCost =
              double.tryParse(record['fuelCostEstimate']?.toString() ?? '0') ?? 0.0;

          totalDistance += distanceKm;
          totalFuelCost += fuelCost;

          final rowValues = [
            dateStr,
            customerName,
            address,
            phone,
            driverLabel,
            amount,
            mapLink,
            "'${record['orderId']?.toString() ?? ''}",
            distanceKm > 0 ? distanceKm : '-',
            fuelCost > 0 ? fuelCost : '-',
          ];

          for (int col = 0; col < rowValues.length; col++) {
            final cell = sheet.cell(CellIndex.indexByColumnRow(
                columnIndex: col, rowIndex: rowIndex));

            if (col == 6) {
              if (mapLink.startsWith('http')) {
                cell.value =
                    FormulaCellValue('HYPERLINK("$mapLink","📍 เปิดแผนที่")');
                cell.cellStyle = CellStyle(
                  fontColorHex: ExcelColor.fromHexString('#0563C1'),
                  underline: Underline.Single,
                );
              } else {
                cell.value = TextCellValue('-');
              }
              continue;
            }

            final val = rowValues[col];
            if (val is double) {
              cell.value = DoubleCellValue(val);
            } else if (val is int) {
              cell.value = IntCellValue(val);
            } else {
              cell.value = TextCellValue(val.toString());
            }
          }
          rowIndex++;
        }

        // ── Summary Row ──
        rowIndex++;
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: rowIndex))
          ..value = TextCellValue('ยอดรวม ${logs.length} งาน')
          ..cellStyle = CellStyle(bold: true);

        sheet.cell(CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: rowIndex))
          ..value = DoubleCellValue(subtotal)
          ..cellStyle = CellStyle(bold: true);

        sheet.cell(CellIndex.indexByColumnRow(columnIndex: 8, rowIndex: rowIndex))
          ..value = DoubleCellValue(totalDistance)
          ..cellStyle = CellStyle(bold: true);

        sheet.cell(CellIndex.indexByColumnRow(columnIndex: 9, rowIndex: rowIndex))
          ..value = DoubleCellValue(totalFuelCost)
          ..cellStyle = CellStyle(bold: true);

        // ── Column Widths ──
        final widths = [
          16.0, // A: วันที่
          22.0, // B: ลูกค้า
          36.0, // C: สถานที่ส่ง
          14.0, // D: เบอร์โทร
          20.0, // E: คนขับ/รถ
          12.0, // F: ยอดเงิน
          42.0, // G: Google Maps ลิงก์
          10.0, // H: เลขบิล
          14.0, // I: ระยะทาง
          16.0, // J: ต้นทุนน้ำมัน
        ];
        for (int i = 0; i < widths.length; i++) {
          sheet.setColumnWidth(i, widths[i]);
        }
      }

      // Generate Maintenance Sheets if initialOdometers is passed
      if (initialOdometers != null) {
        for (final entry in groupedJobs.entries) {
          if (entry.key.contains('โฟล์คลิฟท์')) continue;
          final currentOdo = VehicleMaintenanceSheetBuilder.resolveInitialOdometer(
            entry.key,
            initialOdometers,
          );
          VehicleMaintenanceSheetBuilder.buildMaintenanceSheet(
            excel: excel,
            sheetName: 'บำรุงรักษา_${entry.key}',
            logs: entry.value,
            initialOdometer: currentOdo,
          );
        }
      }

      // ── Save & Open ──
      final dir = await getApplicationDocumentsDirectory();
      final dateFmt = DateFormat('yyyyMMdd_HHmm');
      final outputPath =
          '${dir.path}\\Delivery_Report_${dateFmt.format(DateTime.now())}.xlsx';

      final fileBytes = excel.encode();
      if (fileBytes != null) {
        try {
          File(outputPath)
            ..createSync(recursive: true)
            ..writeAsBytesSync(fileBytes);
        } on FileSystemException catch (fse) {
          if (fse.osError?.errorCode == 32) {
            throw Exception(
                'ไม่สามารถบันทึกไฟล์ได้ เนื่องจากไฟล์ Excel นี้เปิดค้างไว้อยู่ กรุณาปิดไฟล์ก่อนทำการ Export ใหม่ครับ');
          }
          rethrow;
        }

        debugPrint('✅ [ExcelExport] Saved: $outputPath');
        OpenFile.open(outputPath);
        return true;
      }
      return false;
    } catch (e, stack) {
      debugPrint('⚠️ [ExcelExport] Error: $e\n$stack');
      throw e is Exception ? e : Exception('เกิดข้อผิดพลาดในการสร้างไฟล์: $e');
    }
  }

  // ✅ Legacy entry point — ดึงจาก MySQL แล้ว Export
  Future<bool> exportDeliveryHistory(DateTime start, DateTime end) async {
    try {
      final fullStart = DateTime(start.year, start.month, start.day, 0, 0, 0);
      final fullEnd = DateTime(end.year, end.month, end.day, 23, 59, 59);

      final records = await _repo.getHistoryByDateRange(fullStart, fullEnd);

      if (records.isEmpty) {
        debugPrint('⚠️ [ExcelExport] No records in MySQL for given dates.');
        return false;
      }

      return await exportDeliveryReport(records, start, end);
    } catch (e, stack) {
      debugPrint('⚠️ [ExcelExport] exportDeliveryHistory error: $e\n$stack');
      return false;
    }
  }

  // ✅ ระบบออกรายงานบำรุงรักษารถประจำเดือน (Vehicle Maintenance Tax Report)
  Future<bool> exportVehicleMaintenanceLog({
    required List<Map<String, dynamic>> records,
    required Map<String, double> initialOdometers,
    required DateTime reportMonth,
  }) async {
    try {
      if (records.isEmpty) return false;

      final Map<String, List<Map<String, dynamic>>> groupedJobs = {};
      for (var record in records) {
        String vehicle = record['vehiclePlate']?.toString().trim() ?? '';
        if (vehicle.isEmpty || vehicle == '-') continue;

        String sheetName = vehicle.replaceAll(RegExp(r'[\\/:*?"<>|\[\]]'), '_');
        if (sheetName.length > 31) sheetName = sheetName.substring(0, 31);

        groupedJobs.putIfAbsent(sheetName, () => []).add(record);
      }

      if (groupedJobs.isEmpty) return false;

      var excel = Excel.createExcel();
      excel.delete('Sheet1');

      for (final entry in groupedJobs.entries) {
        final currentOdo = VehicleMaintenanceSheetBuilder.resolveInitialOdometer(
          entry.key,
          initialOdometers,
        );
        VehicleMaintenanceSheetBuilder.buildMaintenanceSheet(
          excel: excel,
          sheetName: entry.key,
          logs: entry.value,
          initialOdometer: currentOdo,
        );
      }

      final fileBytes = excel.encode();
      if (fileBytes == null) return false;

      final directory = await getApplicationDocumentsDirectory();
      final targetDir = Directory('${directory.path}\\POS_Reports');
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }

      final monthStr = DateFormat('MM_yyyy').format(reportMonth);
      final filePath = '${targetDir.path}\\Vehicle_Maintenance_Log_$monthStr.xlsx';
      final file = File(filePath);

      await file.writeAsBytes(fileBytes);
      await OpenFile.open(filePath);
      return true;
    } catch (e) {
      debugPrint('Export Vehicle Maint Error: $e');
      if (e.toString().contains('OS Error: The process cannot access the file')) {
        throw Exception('กรุณาปิดไฟล์ Excel ที่เปิดค้างไว้ก่อนทำการออกรายงานใหม่');
      }
      throw Exception('เกิดข้อผิดพลาด: $e');
    }
  }
}
