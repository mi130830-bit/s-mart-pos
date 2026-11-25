import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pasteboard/pasteboard.dart';
import '../../services/alert_service.dart';

/// Shared slip attachment helper & widget supporting clipboard paste (`Ctrl+V`)
/// and file selection across PO history, tax hub, and write-off claims.
class SlipAttachmentHelper {
  SlipAttachmentHelper._();

  static Future<({Uint8List bytes, String fileName})?> pasteFromClipboard(
    BuildContext context,
  ) async {
    try {
      final bytes = await Pasteboard.image;
      if (bytes != null && bytes.isNotEmpty) {
        return (
          bytes: Uint8List.fromList(bytes),
          fileName: 'clipboard_slip_${DateTime.now().millisecondsSinceEpoch}.jpg',
        );
      }
      if (context.mounted) {
        AlertService.show(
          context: context,
          message: 'ไม่พบภาพในคลิปบอร์ด กรุณาคัดลอกภาพก่อน',
          type: 'warning',
        );
      }
    } catch (e) {
      debugPrint('Clipboard paste error: $e');
    }
    return null;
  }

  static Future<({Uint8List bytes, String fileName})?> pickSlipFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
    );
    if (picked == null || picked.files.isEmpty) return null;
    final path = picked.files.first.path;
    if (path == null) return null;
    final bytes = await File(path).readAsBytes();
    return (
      bytes: bytes,
      fileName: picked.files.first.name,
    );
  }
}

class SlipAttachmentWidget extends StatelessWidget {
  final Uint8List? bytes;
  final String? fileName;
  final ValueChanged<({Uint8List bytes, String fileName})> onAttached;
  final VoidCallback? onCleared;

  const SlipAttachmentWidget({
    super.key,
    required this.bytes,
    this.fileName,
    required this.onAttached,
    this.onCleared,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.paste, size: 16, color: Colors.teal),
                label: const Text('วางรูป [Ctrl+V]', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  side: BorderSide(color: Colors.teal.shade300),
                ),
                onPressed: () async {
                  final res =
                      await SlipAttachmentHelper.pasteFromClipboard(context);
                  if (res != null) onAttached(res);
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.file_upload_outlined, size: 16),
                label: const Text('เลือกไฟล์สลิป', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                onPressed: () async {
                  final res = await SlipAttachmentHelper.pickSlipFile();
                  if (res != null) onAttached(res);
                },
              ),
            ),
          ],
        ),
        if (bytes != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: Row(
              children: [
                const Icon(Icons.attachment, size: 18, color: Colors.teal),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    fileName ?? 'slip_attached',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                if (onCleared != null)
                  IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: onCleared,
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
