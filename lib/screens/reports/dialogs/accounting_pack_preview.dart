import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

Future<void> showAccountingPackPreview(
  BuildContext context, {
  required Uint8List bytes,
  required String title,
  File? archive,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) =>
          _AccountingPreview(bytes: bytes, title: title, archive: archive),
    );

class _AccountingPreview extends StatefulWidget {
  const _AccountingPreview(
      {required this.bytes, required this.title, this.archive});
  final Uint8List bytes;
  final String title;
  final File? archive;
  @override
  State<_AccountingPreview> createState() => _AccountingPreviewState();
}

class _AccountingPreviewState extends State<_AccountingPreview> {
  bool _saving = false;
  String? _message;

  Future<void> _save(bool zip) async {
    setState(() => _saving = true);
    try {
      final ext = zip ? 'zip' : 'pdf';
      final path = await FilePicker.platform.saveFile(
        dialogTitle:
            zip ? 'บันทึกชุดเอกสารส่งบัญชี (PDF + Excel)' : 'บันทึก PDF',
        fileName: 'Accounting_${DateTime.now().millisecondsSinceEpoch}.$ext',
        type: FileType.custom,
        allowedExtensions: [ext],
      );
      if (path == null) return;
      final target = path.toLowerCase().endsWith('.$ext') ? path : '$path.$ext';
      if (zip) {
        await widget.archive!.copy(target);
      } else {
        await File(target).writeAsBytes(widget.bytes, flush: true);
      }
      if (mounted) setState(() => _message = 'บันทึกแล้ว: $target');
    } catch (e) {
      if (mounted) setState(() => _message = 'บันทึกไม่สำเร็จ: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
        insetPadding: const EdgeInsets.all(20),
        child: SizedBox(
          width: 1200,
          child: Column(children: [
            Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Expanded(
                      child: Text(widget.title,
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold))),
                  TextButton.icon(
                      onPressed: _saving ? null : () => _save(false),
                      icon: const Icon(Icons.save_alt),
                      label: const Text('บันทึก PDF')),
                  if (widget.archive != null)
                    FilledButton.icon(
                        onPressed: _saving ? null : () => _save(true),
                        icon: const Icon(Icons.folder_zip),
                        label: const Text('บันทึกชุดส่งบัญชี')),
                  IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close)),
                ])),
            if (_message != null)
              Padding(
                  padding: const EdgeInsets.all(8),
                  child: SelectableText(_message!)),
            Expanded(
                child: PdfPreview(
              build: (_) async => widget.bytes,
              canChangeOrientation: false,
              canChangePageFormat: false,
              allowSharing: false,
              pdfFileName: 'Accounting_Review.pdf',
            )),
          ]),
        ),
      );
}
