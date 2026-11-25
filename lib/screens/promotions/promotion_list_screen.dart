import 'package:pos_desktop/utils/snackbar_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/promotion.dart';
import 'controllers/promotion_list_controller.dart';
import 'promotion_edit_screen.dart';

class PromotionListScreen extends ConsumerWidget {
  final bool embedded;
  const PromotionListScreen({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(promotionListProvider);
    final controller = ref.read(promotionListProvider.notifier);

    Future<void> openEdit([Promotion? promo]) async {
      final result = await Navigator.push(
        context,
        MaterialPageRoute(builder: (ctx) => PromotionEditScreen(promotion: promo)),
      );
      if (result == true) {
        controller.loadData();
      }
    }

    final bodyContent = Column(
      children: [
        if (embedded)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'สร้างโปร 1 แถม 1, ชิ้นที่ 2 ลดราคา, ซื้อครบ X ลดทั้งบิล และกำหนดการซ้อนโปรได้',
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: controller.loadData,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('รีเฟรช'),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: () => openEdit(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.pink.shade600,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('สร้างโปรโมชันใหม่'),
                ),
              ],
            ),
          ),
        Expanded(
          child: state.isLoading
              ? const Center(child: CircularProgressIndicator())
              : state.promotions.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.local_offer_outlined,
                              size: 56, color: Colors.grey.shade400),
                          const SizedBox(height: 12),
                          const Text('ยังไม่มีโปรโมชันในระบบ',
                              style: TextStyle(fontSize: 16)),
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            onPressed: () => openEdit(),
                            icon: const Icon(Icons.add),
                            label: const Text('สร้างโปรโมชันแรก'),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: state.promotions.length,
                      itemBuilder: (context, index) => _buildPromoCard(
                        context,
                        state.promotions[index],
                        controller,
                        openEdit,
                      ),
                    ),
        ),
      ],
    );

    if (embedded) {
      return Scaffold(
        body: bodyContent,
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('โปรโมชัน & ของแถม (Promotions)'),
        actions: [
          IconButton(
              icon: const Icon(Icons.refresh), onPressed: controller.loadData),
        ],
      ),
      body: bodyContent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openEdit(),
        icon: const Icon(Icons.add),
        label: const Text('สร้างโปรโมชัน'),
      ),
    );
  }

  Widget _buildPromoCard(
    BuildContext context,
    Promotion p,
    PromotionListController controller,
    Future<void> Function([Promotion? promo]) openEdit,
  ) {
    final numFmt = NumberFormat('#,##0.##');
    String linkChip = '🧾 ทั้งบิล';
    String conditionStr =
        'ยอดซื้อสุทธิขั้นต่ำ ฿${numFmt.format(double.tryParse(p.conditions['min_spend']?.toString() ?? '0') ?? 0)}';

    if (p.conditions.containsKey('nth_item')) {
      final nth = p.conditions['nth_item'] as Map? ?? {};
      final ids = nth['product_ids'] as List? ?? [];
      final buyQty = double.tryParse(nth['buy_qty']?.toString() ?? '2') ?? 2;
      linkChip = '2️⃣ ชิ้นที่ ${numFmt.format(buyQty)} (${ids.length} สินค้า)';
      conditionStr = 'ซื้อทุกๆ ${numFmt.format(buyQty)} ชิ้น';
    } else if (p.conditions.containsKey('buy_items')) {
      final buyList = p.conditions['buy_items'];
      int linkedCount = 0;
      double qty = 1;
      if (buyList is List && buyList.isNotEmpty && buyList.first is Map) {
        final first = buyList.first as Map;
        qty = double.tryParse(first['qty']?.toString() ?? '1') ?? 1;
        if (first['product_ids'] is List) {
          linkedCount = (first['product_ids'] as List).length;
        } else if ((int.tryParse(first['product_id']?.toString() ?? '0') ??
                0) >
            0) {
          linkedCount = 1;
        }
      }
      linkChip =
          linkedCount > 0 ? '🔗 เชื่อมสินค้า $linkedCount รายการ' : '🧾 สินค้าทั้งหมด';
      conditionStr = 'ซื้อครบ ${numFmt.format(qty)} ชิ้น';
    } else if (p.conditions.containsKey('target_products')) {
      final list = p.conditions['target_products'] as List? ?? [];
      linkChip = '🔗 เชื่อมสินค้า ${list.length} รายการ';
      final minSpend =
          double.tryParse(p.conditions['min_spend']?.toString() ?? '0') ?? 0;
      final minQty =
          double.tryParse(p.conditions['min_qty']?.toString() ?? '0') ?? 0;
      if (minSpend > 0) {
        conditionStr = 'ซื้อสินค้าในกลุ่มครบ ฿${numFmt.format(minSpend)}';
      } else if (minQty > 0) {
        conditionStr = 'ซื้อสินค้าในกลุ่มครบ ${numFmt.format(minQty)} ชิ้น';
      } else {
        conditionStr = 'ซื้อสินค้าที่เชื่อมรายการใดก็ได้';
      }
    } else if (p.conditions['step_repeat'] == true) {
      conditionStr =
          'ซื้อครบทุกๆ ฿${numFmt.format(double.tryParse(p.conditions['min_spend']?.toString() ?? '0') ?? 0)}';
    }

    String rewardChip = '💰 ส่วนลด';
    bool isFreeGift = false;
    if (p.rewards.containsKey('special_price') ||
        p.rewards['type'] == 'special_price') {
      final sp =
          double.tryParse(p.rewards['special_price']?.toString() ?? '0') ?? 0;
      rewardChip = '🏷️ ราคาพิเศษ ฿${numFmt.format(sp)}';
    } else if (p.rewards.containsKey('discount_amount')) {
      final amt =
          double.tryParse(p.rewards['discount_amount']?.toString() ?? '0') ?? 0;
      rewardChip = '💰 ลดราคา ฿${numFmt.format(amt)}';
    } else if (p.rewards.containsKey('discount_percent')) {
      final pct =
          double.tryParse(p.rewards['discount_percent']?.toString() ?? '0') ??
              0;
      rewardChip = '💰 ลดราคา ${numFmt.format(pct)}%';
    } else if (p.rewards.containsKey('get_items')) {
      isFreeGift = true;
      final items = p.rewards['get_items'] as List? ?? [];
      final double giftQty = double.tryParse(
              p.rewards['gift_qty']?.toString() ??
                  (items.isNotEmpty && items.first is Map
                      ? (items.first as Map)['qty']?.toString() ?? '1'
                      : '1')) ??
          1;
      final sameItem = p.rewards['same_item_free'] == true;
      rewardChip = sameItem
          ? '🎁 แถมตัวเดียวกัน (${numFmt.format(giftQty)} ชิ้น)'
          : '🎁 แถมเลือกได้ ${items.length} รายการ (${numFmt.format(giftQty)} ชิ้น)';
    }

    String stackLabel = 'ใช้โปรเดียว';
    Color stackColor = Colors.grey.shade700;
    if (p.stackMode == 'stack_all') {
      stackLabel = 'ซ้อนโปรได้ทั้งหมด';
      stackColor = Colors.teal.shade700;
    } else if (p.stackMode == 'stack_selected') {
      stackLabel = 'ซ้อนได้ ${p.stackWithIds.length} โปร';
      stackColor = Colors.deepOrange.shade700;
    }

    return Card(
      elevation: p.isActive ? 2 : 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: p.isActive
              ? (isFreeGift ? Colors.green.shade300 : Colors.purple.shade200)
              : Colors.grey.shade300,
        ),
      ),
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        title: Row(
          children: [
            Expanded(
              child: Text(
                p.name,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: p.isActive ? Colors.black : Colors.grey,
                  decoration: p.isActive ? null : TextDecoration.lineThrough,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('Pri: ${p.priority}',
                  style: TextStyle(color: Colors.blue.shade700, fontSize: 12)),
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 8.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _chip(linkChip, Colors.indigo.shade50, Colors.indigo.shade200,
                      Colors.indigo.shade800),
                  _chip(
                    rewardChip,
                    isFreeGift ? Colors.green.shade50 : Colors.amber.shade50,
                    isFreeGift ? Colors.green.shade300 : Colors.amber.shade300,
                    isFreeGift ? Colors.green.shade800 : Colors.amber.shade900,
                  ),
                  _chip(stackLabel, Colors.grey.shade100, Colors.grey.shade300,
                      stackColor),
                  if (p.memberOnly)
                    _chip('เฉพาะสมาชิก', Colors.purple.shade50,
                        Colors.purple.shade200, Colors.purple.shade800),
                ],
              ),
              const SizedBox(height: 6),
              Text('เงื่อนไข: $conditionStr',
                  style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 4),
              Text(
                'ระยะเวลา: ${p.startDate != null ? DateFormat('dd/MM/yyyy').format(p.startDate!) : 'ตลอดไป'} - ${p.endDate != null ? DateFormat('dd/MM/yyyy').format(p.endDate!) : 'ไม่มีกำหนด'}',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              if (p.startTime != null && p.endTime != null)
                Text(
                  'เวลา: ${p.startTime} - ${p.endTime}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
            ],
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(
              value: p.isActive,
              onChanged: (val) => controller.toggleStatus(p),
            ),
            IconButton(
              icon: const Icon(Icons.edit, color: Colors.blue),
              onPressed: () => openEdit(p),
            ),
            IconButton(
              icon: const Icon(Icons.delete, color: Colors.red),
              onPressed: () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('ยืนยันการลบ'),
                    content: Text('คุณต้องการลบ "${p.name}" ใช่หรือไม่?'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('ยกเลิก',
                              style: TextStyle(color: Colors.grey))),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red),
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('ลบข้อมูล',
                            style: TextStyle(color: Colors.white)),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  await controller.deletePromotion(p.id);
                  if (context.mounted) {
                    SnackbarUtils.showLeft(
                        context, '🗑️ ลบข้อมูลโปรโมชันเรียบร้อย');
                  }
                }
              },
            ),
          ],
        ),
        onTap: () => openEdit(p),
      ),
    );
  }

  Widget _chip(String label, Color bg, Color border, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Text(label,
          style: TextStyle(
              fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
    );
  }
}
