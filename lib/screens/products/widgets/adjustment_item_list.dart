import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../repositories/product_component_repository.dart';
import '../controllers/stock_adjustment_controller.dart';

/// คำเตือนสินค้าที่ใช้สต๊อกร่วมกัน (แม่/ลูก) คืน null ถ้าไม่มี
final _linkedWarningProvider =
    FutureProvider.autoDispose.family<String?, int>((ref, id) async {
  final repo = ProductComponentRepository();
  String f(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 2);
  final lines = <String>[];
  for (final c in await repo.getComponentsByParentId(id)) {
    lines.add(
        'ผูกกับ ${c.childProductName ?? '-'} (1 หน่วยนี้ = ${f(c.quantity)} ${c.childProductUnit ?? ''})');
  }
  for (final c in await repo.getParentsByChildId(id)) {
    lines.add(
        'ผูกกับ ${c.parentProductName ?? '-'} (1 ${c.parentProductUnit ?? 'หน่วยแม่'} = ${f(c.quantity)} หน่วยนี้)');
  }
  return lines.isEmpty ? null : lines.join('\n');
});

class AdjustmentItemList extends ConsumerWidget {
  const AdjustmentItemList({super.key});

  Future<void> _pickImage(
      BuildContext context, WidgetRef ref, int index) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.camera_alt_outlined),
            title: const Text('ถ่ายรูปสินค้า'),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('เลือกรูปจากเครื่อง'),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
        ]),
      ),
    );
    if (source == null) return;
    final picked = await ImagePicker().pickImage(
      source: source,
      imageQuality: 80,
      maxWidth: 1600,
    );
    if (picked != null) {
      ref
          .read(stockAdjustmentProvider.notifier)
          .setItemImage(index, picked.path);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(stockAdjustmentProvider);
    final controller = ref.read(stockAdjustmentProvider.notifier);
    final pendingItems = state.pendingItems;

    if (pendingItems.isEmpty) {
      return const Center(
        child: Text('ยังไม่มีรายการที่เช็ค',
            style: TextStyle(fontSize: 18, color: Colors.grey)),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(8),
      itemCount: pendingItems.length,
      separatorBuilder: (ctx, i) => const SizedBox(height: 8),
      itemBuilder: (ctx, index) {
        final item = pendingItems[index];
        final diff = item.diff;
        final isMerch = diff.abs() < 0.0001;
        final isOver = diff > 0.0001;

        Color cardColor = Colors.white;
        if (item.wouldBeNegative) {
          cardColor = Colors.red.shade50;
        } else if (item.deductMode) {
          cardColor = Colors.orange.shade50;
        } else if (isOver) {
          cardColor = Colors.green.shade50;
        } else if (!isMerch) {
          cardColor = Colors.red.shade50; // Short
        }

        final middleLabel = item.deductMode
            ? 'Used'
            : (item.addMode ? 'Added' : 'Counted');
        final middlePrefix = item.deductMode ? '-' : (item.addMode ? '+' : '');
        final middleValue = '$middlePrefix${item.countedQty.toStringAsFixed(0)}';
        final middleColor = item.deductMode
            ? Colors.orange.shade800
            : Colors.blue.shade800;

        return Card(
          color: cardColor,
          elevation: 2,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              children: [
                // Product Info
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.product.name,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      if (item.note.isNotEmpty)
                        Text('Note: ${item.note}',
                            style: TextStyle(color: Colors.grey.shade700)),
                      ref.watch(_linkedWarningProvider(item.product.id)).maybeWhen(
                            data: (w) => w == null
                                ? const SizedBox.shrink()
                                : Container(
                                    margin: const EdgeInsets.only(top: 4),
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                        color: Colors.orange.shade100,
                                        borderRadius: BorderRadius.circular(6)),
                                    child: Text(
                                        '⚠️ ใช้สต๊อกเดียวกันกับสินค้าอื่น\n$w',
                                        style: TextStyle(
                                            color: Colors.orange.shade900,
                                            fontSize: 13)),
                                  ),
                            orElse: () => const SizedBox.shrink(),
                          ),
                      if (item.deductMode ||
                          item.logType == 'production' ||
                          item.wouldBeNegative)
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (item.deductMode)
                              _buildBadge(
                                'ตัดใช้วัสดุ (-)',
                                Colors.orange.shade100,
                                Colors.orange.shade900,
                              ),
                            if (item.logType == 'production')
                              _buildBadge(
                                'งานหล่อ/ผลิต (+)',
                                Colors.green.shade100,
                                Colors.green.shade900,
                              ),
                            if (item.wouldBeNegative)
                              _buildBadge(
                                '⚠️ สต๊อกไม่พอตัด (ติดลบไม่ได้)',
                                Colors.red.shade100,
                                Colors.red.shade900,
                              ),
                          ],
                        ),
                      if (!item.deductMode)
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: item.addMode,
                          onChanged: (_) => controller.toggleAddMode(index),
                          title: const Text('นับเพิ่ม (+) บวกเข้ายอดเดิม ไม่นับแทน'),
                        ),
                      TextButton.icon(
                        onPressed: () => _pickImage(context, ref, index),
                        icon: Icon(item.imagePath == null
                            ? Icons.add_a_photo_outlined
                            : Icons.photo_camera_back_outlined),
                        label: Text(item.imagePath == null
                            ? 'เพิ่มรูปสินค้า (ไม่บังคับ)'
                            : 'เปลี่ยนรูปสินค้า'),
                      ),
                    ],
                  ),
                ),
                // Stats
                Expanded(
                  flex: 3,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildStatColumn('System',
                          item.systemQty.toStringAsFixed(0), Colors.black),
                      const Icon(Icons.arrow_forward, color: Colors.grey),
                      _buildStatColumn(middleLabel, middleValue, middleColor),
                      _buildStatColumn(
                          'Diff',
                          '${diff > 0 ? "+" : ""}${diff.toStringAsFixed(0)}',
                          isMerch
                              ? Colors.grey
                              : (isOver ? Colors.green : Colors.red)),
                      _buildStatColumn(
                          'New',
                          item.resultQty.toStringAsFixed(0),
                          item.wouldBeNegative ? Colors.red : Colors.black87),
                    ],
                  ),
                ),
                // Delete
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.grey),
                  onPressed: () => controller.removePendingItem(index),
                )
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBadge(String text, Color bgColor, Color fgColor) {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: fgColor.withValues(alpha: 0.35)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: fgColor,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildStatColumn(String label, String value, Color color) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        Text(value,
            style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.bold, color: color)),
      ],
    );
  }
}
