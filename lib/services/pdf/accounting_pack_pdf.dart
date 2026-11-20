import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'pdf_template.dart';

/// Renders the exact exported workbooks, including source notes and empty fields.
class AccountingPackPdf extends PdfTemplate {
  Future<Uint8List> generate(
    List<Excel> workbooks, {
    required DateTime start,
    required DateTime end,
    bool sample = false,
  }) async {
    await loadFonts();
    if (PdfTemplate.baseFont == null || PdfTemplate.boldFont == null) {
      throw StateError('ไม่พบฟอนต์ภาษาไทยสำหรับเอกสารบัญชี');
    }
    final pdf = pw.Document();
    final period =
        '${DateFormat('dd/MM/yyyy').format(start)} - ${DateFormat('dd/MM/yyyy').format(end)}';
    final theme = pw.ThemeData.withFont(
        base: PdfTemplate.baseFont!, bold: PdfTemplate.boldFont!);
    final titles = [for (final book in workbooks) ...book.tables.keys];
    pdf.addPage(pw.MultiPage(
      theme: theme,
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      build: (_) => [
        pw.Text(
            sample
                ? 'ตัวอย่างชุดข้อมูลส่งสำนักงานบัญชี'
                : 'ชุดข้อมูลส่งสำนักงานบัญชี',
            style: pw.TextStyle(
                fontSize: 22,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.indigo800)),
        pw.SizedBox(height: 14),
        pw.Text('ช่วงข้อมูล $period'),
        pw.SizedBox(height: 12),
        pw.Text(sample
            ? 'ข้อมูลสมมติสำหรับดูรูปแบบ ไม่ใช่รายการจริงของร้าน'
            : 'PDF และ Excel ในชุดเดียวกันมาจากข้อมูลชุดเดียวกัน ณ เวลาสร้าง'),
        pw.SizedBox(height: 20),
        for (var i = 0; i < titles.length; i++)
          pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 7),
              child: pw.Text('${i + 1}. ${titles[i]}')),
        pw.SizedBox(height: 20),
        pw.Text('ข้อมูลที่ต้องตรวจประกอบ',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        pw.Text(
            'ยอดสต็อกและลูกหนี้เป็นยอดปัจจุบัน ส่วนรายการอื่นใช้ช่วงวันที่ที่เลือก ตามหมายเหตุในแต่ละหมวด'),
        pw.Text(
            'แผนค่าใช้จ่ายแยกจากรายการจ่ายจริง ไม่รวมซ้ำเป็นรายจ่ายหรือเงินเดือนที่จ่ายแล้ว'),
        pw.Text(
            'ช่องรอตรวจ/ยังไม่ยืนยันคือข้อมูลที่ยังไม่มีหลักฐานในระบบ ไม่ใช่ยอดศูนย์'),
        pw.Text(
            'ชุดนี้เป็นข้อมูลประกอบการทำบัญชี ไม่ได้สร้างสัญญา หนังสือรับรอง 50 ทวิ หรือหลักฐานการจ่ายเงินแทนเอกสารต้นฉบับ'),
        pw.Text(
            'ตารางกว้างแบ่งเป็นส่วนโดยคงคอลัมน์แรกไว้สำหรับจับคู่รายการ และไม่ตัดรายการออก'),
      ],
    ));
    for (final book in workbooks) {
      for (final entry in book.tables.entries) {
        final rows =
            entry.value.rows.map((row) => row.map(_text).toList()).toList();
        final headerIndex = rows.indexWhere((r) =>
            r.isNotEmpty &&
            ['ลำดับ', 'ประเภท', 'Ledger ID', 'เลขที่ 50 ทวิ'].contains(r.first));
        if (headerIndex < 0) throw StateError('ไม่พบหัวตาราง ${entry.key}');
        final headers = rows[headerIndex];
        final notes = rows
            .take(headerIndex)
            .map((r) => r.where((v) => v.isNotEmpty).join(' | '))
            .toList();
        final data = <List<String>>[];
        for (final row in rows.skip(headerIndex + 1)) {
          if (row.where((v) => v.isNotEmpty).length <= 1 &&
              row.length < headers.length) {
            notes.add(row.join(' '));
          } else {
            data.add(row);
          }
        }
        // Six columns per section keeps Thai descriptions legible on A4.
        for (var offset = 1; offset < headers.length; offset += 5) {
          final columns = [
            0,
            for (var c = offset; c < headers.length && c < offset + 5; c++) c
          ];
          pdf.addPage(pw.MultiPage(
            theme: theme,
            pageFormat: PdfPageFormat.a4.landscape,
            margin: const pw.EdgeInsets.all(24),
            maxPages: 10000,
            header: (_) => pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 10),
                child: pw.Text(
                    '${entry.key} | ส่วน ${(offset - 1) ~/ 5 + 1} | $period',
                    style: pw.TextStyle(
                        fontSize: 14,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.indigo800))),
            footer: (context) => pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.Text(
                    '${sample ? "ตัวอย่างข้อมูลสมมติ | " : ""}หน้า ${context.pageNumber} / ${context.pagesCount}',
                    style: const pw.TextStyle(fontSize: 9))),
            build: (_) => [
              for (final note in notes.where((n) => n.trim().isNotEmpty))
                pw.Text(note, style: const pw.TextStyle(fontSize: 9)),
              pw.SizedBox(height: 10),
              if (data.isEmpty) pw.Text('ไม่พบรายการในช่วงข้อมูลนี้'),
              pw.TableHelper.fromTextArray(
                headers: [for (final c in columns) headers[c]],
                data: [
                  for (final row in data)
                    [for (final c in columns) c < row.length ? row[c] : '']
                ],
                headerStyle: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.white),
                headerDecoration:
                    const pw.BoxDecoration(color: PdfColors.indigo800),
                cellStyle: const pw.TextStyle(fontSize: 9),
                cellPadding: const pw.EdgeInsets.all(5),
                oddRowDecoration:
                    const pw.BoxDecoration(color: PdfColors.grey100),
                columnWidths: {
                  0: const pw.FixedColumnWidth(45),
                  for (var i = 1; i < columns.length; i++)
                    i: const pw.FlexColumnWidth()
                },
                cellAlignment: pw.Alignment.centerLeft,
              ),
            ],
          ));
        }
      }
    }
    return pdf.save();
  }

  String _text(Data? cell) {
    final value = cell?.value;
    if (value == null) return '';
    if (value is DoubleCellValue) {
      return NumberFormat('#,##0.00').format(value.value);
    }
    if (value is IntCellValue) return NumberFormat('#,##0').format(value.value);
    return value.toString();
  }
}
