import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:flutter/services.dart' show rootBundle;

class PdfHelper {
  static pw.Font? _regularFont;
  static pw.Font? _boldFont;

  static Future<pw.Font> getFontRegular() async {
    if (_regularFont != null) return _regularFont!;
    await initializeDateFormatting('th', null);
    try {
      // 1. Try Local Asset
      final fontData =
          await rootBundle.load("assets/fonts/sarabun/Sarabun-Regular.ttf");
      _regularFont = pw.Font.ttf(fontData);
      return _regularFont!;
    } catch (e) {
      debugPrint('⚠️ Error loading local Sarabun Regular: $e');
      // 2. Fallback to GoogleFonts
      try {
        _regularFont = await PdfGoogleFonts.sarabunRegular();
        return _regularFont!;
      } catch (e2) {
        debugPrint('⚠️ Error loading GoogleFonts Sarabun Regular: $e2');
        return pw.Font.helvetica();
      }
    }
  }

  static Future<pw.Font> getFontBold() async {
    if (_boldFont != null) return _boldFont!;
    try {
      // 1. Try Local Asset
      final fontData =
          await rootBundle.load("assets/fonts/sarabun/Sarabun-Bold.ttf");
      _boldFont = pw.Font.ttf(fontData);
      return _boldFont!;
    } catch (e) {
      debugPrint('⚠️ Error loading local Sarabun Bold: $e');
      // 2. Fallback to GoogleFonts
      try {
        _boldFont = await PdfGoogleFonts.sarabunBold();
        return _boldFont!;
      } catch (e2) {
        debugPrint('⚠️ Error loading GoogleFonts Sarabun Bold: $e2');
        return pw.Font.helveticaBold();
      }
    }
  }




  // Draw Ruler Overlay (for verifying dimension)
  static pw.Widget buildRuler(double width, double height, pw.Font font) {
    return pw.Stack(children: [
      // Top Ruler (cm ticks)
      ...List.generate((width / PdfPageFormat.cm).ceil(), (index) {
        final x = index * PdfPageFormat.cm;
        return pw.Positioned(
          top: 0,
          left: x,
          child: pw.Column(children: [
            pw.Container(
                height: index % 5 == 0 ? 5 : 2,
                width: 1,
                color: PdfColors.black),
            if (index > 0)
              pw.Text('$index', style: pw.TextStyle(font: font, fontSize: 6))
          ]),
        );
      }),
      // Left Ruler (cm ticks)
      ...List.generate((height / PdfPageFormat.cm).ceil(), (index) {
        final y = index * PdfPageFormat.cm;
        return pw.Positioned(
          top: y,
          left: 0,
          child: pw.Row(children: [
            pw.Container(
                width: index % 5 == 0 ? 5 : 2,
                height: 1,
                color: PdfColors.black),
            if (index > 0)
              pw.Padding(
                  padding: const pw.EdgeInsets.only(left: 2),
                  child: pw.Text('$index',
                      style: pw.TextStyle(font: font, fontSize: 6)))
          ]),
        );
      }),
    ]);
  }

  static pw.Widget buildSignatureBox(
      String label, pw.Font font, pw.Font fontBold) {
    return pw.Column(
      children: [
        pw.Text('......................................................'),
        pw.SizedBox(height: 4),
        pw.Text(label, style: pw.TextStyle(font: fontBold, fontSize: 10)),
        pw.Text('วันที่ ..../..../....',
            style: pw.TextStyle(font: font, fontSize: 10)),
      ],
    );
  }

  static pw.Widget buildLabelValueRow(String label, String value, pw.Font font,
      {double fontSize = 11}) {
    return pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Container(
          width: 35,
          child: pw.Text(label,
              style: pw.TextStyle(font: font, fontSize: fontSize),
              textAlign: pw.TextAlign.right),
        ),
        pw.SizedBox(width: 5),
        pw.Text(value, style: pw.TextStyle(font: font, fontSize: fontSize)),
      ],
    );
  }

  static pw.Widget buildTableHeader(String text, pw.Font font, double size,
      {pw.TextAlign align = pw.TextAlign.center, double padding = 5.0}) {
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(vertical: padding),
      child: pw.Text(text,
          style: pw.TextStyle(font: font, fontSize: size), textAlign: align),
    );
  }

  static pw.Widget buildTableCell(String text, pw.Font font, double size,
      {pw.TextAlign align = pw.TextAlign.left, double padding = 4.0}) {
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(vertical: padding),
      child: pw.Text(text,
          style: pw.TextStyle(font: font, fontSize: size), textAlign: align),
    );
  }

  /// Aligns 1-bit monochrome BMP signatures to the bottom edge so ink sits right above the signature line.
  static Uint8List alignSignatureToBottom(Uint8List bytes) {
    try {
      if (bytes.length < 66 || bytes[0] != 0x42 || bytes[1] != 0x4D) {
        return bytes;
      }
      final bd = ByteData.sublistView(bytes);
      final offset = bd.getUint32(10, Endian.little);
      final width = bd.getInt32(18, Endian.little);
      final height = bd.getInt32(22, Endian.little);
      final bitCount = bd.getUint16(28, Endian.little);

      if (bitCount != 1 || height <= 0 || width <= 0) {
        return bytes;
      }

      final rowBytes = ((width + 31) ~/ 32) * 4;
      if (offset + (rowBytes * height) > bytes.length) {
        return bytes;
      }

      int lowestRow = -1;
      for (int r = 0; r < height; r++) {
        final rowOffset = offset + (r * rowBytes);
        for (int c = 0; c < (width ~/ 8); c++) {
          if (bytes[rowOffset + c] != 0) {
            lowestRow = r;
            break;
          }
        }
        if (lowestRow != -1) break;
      }

      if (lowestRow <= 1) {
        return bytes;
      }

      final result = Uint8List.fromList(bytes);
      final shift = lowestRow - 1;

      for (int r = 0; r < height; r++) {
        final srcRowOffset = offset + (r * rowBytes);
        final dstRow = r - shift;
        if (dstRow >= 0 && dstRow < height) {
          final dstRowOffset = offset + (dstRow * rowBytes);
          for (int c = 0; c < rowBytes; c++) {
            result[dstRowOffset + c] = bytes[srcRowOffset + c];
          }
        }
      }
      for (int r = height - shift; r < height; r++) {
        final rowOffset = offset + (r * rowBytes);
        for (int c = 0; c < rowBytes; c++) {
          result[rowOffset + c] = 0;
        }
      }
      return result;
    } catch (_) {
      return bytes;
    }
  }
}
