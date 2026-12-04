import 'package:flutter/material.dart';
import '../../../models/shortage_log_model.dart';

class SimilarShortageConfirmDialog extends StatefulWidget {
  final List<ShortageSimilarMatch> matches;

  const SimilarShortageConfirmDialog({super.key, required this.matches});

  static Future<List<int>?> show(
    BuildContext context,
    List<ShortageSimilarMatch> matches,
  ) {
    return showDialog<List<int>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SimilarShortageConfirmDialog(matches: matches),
    );
  }

  @override
  State<SimilarShortageConfirmDialog> createState() =>
      _SimilarShortageConfirmDialogState();
}

class _SimilarShortageConfirmDialogState
    extends State<SimilarShortageConfirmDialog> {
  late final Set<int> _selectedIds =
      widget.matches.map((m) => m.alert.id).toSet();

  String _clean(String name) =>
      name.replaceAll(RegExp(r'\s*\(คงเหลือ:.*?\)'), '').trim();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.compare_arrows, color: Colors.teal),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'พบรายการแจ้งของหมดที่ชื่อใกล้เคียง',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'ติ๊กรายการที่เป็นสินค้าตัวเดียวกัน (เช่น คนละยี่ห้อ/รหัสใหม่) เพื่อเปลี่ยนสถานะเป็น "สั่งแล้ว" ทันที:',
              style: TextStyle(fontSize: 13, color: Colors.black87),
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: widget.matches.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final m = widget.matches[i];
                  final checked = _selectedIds.contains(m.alert.id);
                  return CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: checked,
                    onChanged: (v) => setState(() {
                      if (v == true) {
                        _selectedIds.add(m.alert.id);
                      } else {
                        _selectedIds.remove(m.alert.id);
                      }
                    }),
                    title: Text(
                      'แจ้งของหมด: ${_clean(m.alert.itemName)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      'ตรงกับในบิล PO: ${m.matchedPoItemName}',
                      style: TextStyle(color: Colors.teal.shade700),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, const <int>[]),
          child: const Text('ข้าม', style: TextStyle(color: Colors.grey)),
        ),
        ElevatedButton.icon(
          onPressed: _selectedIds.isEmpty
              ? null
              : () => Navigator.pop(context, _selectedIds.toList()),
          icon: const Icon(Icons.check_circle_outline, size: 18),
          label: Text('ตัดเป็น "สั่งแล้ว" (${_selectedIds.length})'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.teal,
            foregroundColor: Colors.white,
          ),
        ),
      ],
    );
  }
}
