import 'package:flutter/material.dart';
import '../../../models/shortage_log_model.dart';

class RestockedShortageSweepDialog extends StatefulWidget {
  final List<ShortageRestockedCandidate> candidates;

  const RestockedShortageSweepDialog({super.key, required this.candidates});

  static Future<List<int>?> show(
    BuildContext context,
    List<ShortageRestockedCandidate> candidates,
  ) {
    return showDialog<List<int>>(
      context: context,
      builder: (_) => RestockedShortageSweepDialog(candidates: candidates),
    );
  }

  @override
  State<RestockedShortageSweepDialog> createState() =>
      _RestockedShortageSweepDialogState();
}

class _RestockedShortageSweepDialogState
    extends State<RestockedShortageSweepDialog> {
  late final Set<int> _selectedIds =
      widget.candidates.map((c) => c.alert.id).toSet();

  String _fmt(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    final allSelected = _selectedIds.length == widget.candidates.length;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.playlist_add_check, color: Colors.teal),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'พบรายการที่มีสต็อกเข้าแล้ว (${widget.candidates.length} รายการ)',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
          TextButton(
            onPressed: () => setState(() {
              if (allSelected) {
                _selectedIds.clear();
              } else {
                _selectedIds
                    .addAll(widget.candidates.map((c) => c.alert.id));
              }
            }),
            child: Text(allSelected ? 'ยกเลิกทั้งหมด' : 'เลือกทั้งหมด'),
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 400),
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: widget.candidates.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final c = widget.candidates[i];
              final checked = _selectedIds.contains(c.alert.id);
              final stockDiffText = c.reportedStock != null
                  ? 'ตอนแจ้ง: ${_fmt(c.reportedStock!)}  ➔  ปัจจุบัน: ${_fmt(c.currentStock)}'
                  : 'มีรับเข้า/ปรับเพิ่มแล้ว  •  ปัจจุบัน: ${_fmt(c.currentStock)}';
              return CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: checked,
                onChanged: (v) => setState(() {
                  if (v == true) {
                    _selectedIds.add(c.alert.id);
                  } else {
                    _selectedIds.remove(c.alert.id);
                  }
                }),
                title: Text(
                  c.productName,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  stockDiffText,
                  style: TextStyle(
                    color: Colors.green.shade700,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              );
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('ยกเลิก', style: TextStyle(color: Colors.grey)),
        ),
        ElevatedButton.icon(
          onPressed: _selectedIds.isEmpty
              ? null
              : () => Navigator.pop(context, _selectedIds.toList()),
          icon: const Icon(Icons.check_circle_outline, size: 18),
          label: Text('ย้ายไป "สั่งแล้ว" (${_selectedIds.length} รายการ)'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.teal,
            foregroundColor: Colors.white,
          ),
        ),
      ],
    );
  }
}
