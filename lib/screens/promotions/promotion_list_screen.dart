import 'package:pos_desktop/utils/snackbar_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/promotion.dart';
import 'controllers/promotion_list_controller.dart';
import 'promotion_edit_screen.dart';

class PromotionListScreen extends ConsumerWidget {
  const PromotionListScreen({super.key});


  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(promotionListProvider);
    final controller = ref.read(promotionListProvider.notifier);

    // Refresh after returning from edit screen if needed, though ConsumerWidget will rebuild when state changes.
    // However, the edit screen saves to DB, so we might need a way to refresh. 
    // We'll wrap the push with a then() to trigger loadData().
    void showDialogAndRefresh([Promotion? promo]) async {
      final result = await Navigator.push(
        context,
        MaterialPageRoute(builder: (ctx) => PromotionEditScreen(promotion: promo)),
      );
      if (result == true) {
        controller.loadData();
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('จัดการโปรโมชั่น (Promotions)'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: controller.loadData),
        ],
      ),
      body: state.isLoading
          ? const Center(child: CircularProgressIndicator())
          : state.promotions.isEmpty
              ? const Center(child: Text('ยังไม่มีโปรโมชั่นในระบบ'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: state.promotions.length,
                  itemBuilder: (context, index) {
                    final p = state.promotions[index];

                    String linkChip = '🧾 ทั้งบิล';
                    String conditionStr = 'ยอดรวมขั้นต่ำ ฿${NumberFormat('#,##0.##').format(double.tryParse(p.conditions['min_spend']?.toString() ?? '0') ?? 0)}';

                    if (p.conditions.containsKey('buy_items')) {
                      final buyList = p.conditions['buy_items'];
                      int linkedCount = 0;
                      double qty = 1;
                      if (buyList is List && buyList.isNotEmpty) {
                        final first = buyList.first as Map;
                        qty = double.tryParse(first['qty']?.toString() ?? '1') ?? 1;
                        if (first['product_ids'] is List) {
                          linkedCount = (first['product_ids'] as List).length;
                        } else if ((int.tryParse(first['product_id']?.toString() ?? '0') ?? 0) > 0) {
                          linkedCount = 1;
                        }
                      }
                      linkChip = linkedCount > 0 ? '🔗 เชื่อมสินค้า $linkedCount รายการ' : '🧾 สินค้าทั้งหมด';
                      conditionStr = 'ซื้อครบ ${NumberFormat('#,##0.##').format(qty)} ชิ้น';
                    } else if (p.conditions.containsKey('target_products')) {
                      final list = p.conditions['target_products'] as List? ?? [];
                      linkChip = '🔗 เชื่อมสินค้า ${list.length} รายการ';
                      final minSpend = double.tryParse(p.conditions['min_spend']?.toString() ?? '0') ?? 0;
                      final minQty = double.tryParse(p.conditions['min_qty']?.toString() ?? '0') ?? 0;
                      if (minSpend > 0) {
                        conditionStr = 'ซื้อสินค้าในกลุ่มครบ ฿${NumberFormat('#,##0.##').format(minSpend)}';
                      } else if (minQty > 0) {
                        conditionStr = 'ซื้อสินค้าในกลุ่มครบ ${NumberFormat('#,##0.##').format(minQty)} ชิ้น';
                      } else {
                        conditionStr = 'ซื้อสินค้าที่เชื่อมรายการใดก็ได้';
                      }
                    }

                    String rewardChip = '💰 ส่วนลด';
                    bool isFreeGift = false;
                    if (p.rewards.containsKey('discount_amount')) {
                      final amt = double.tryParse(p.rewards['discount_amount']?.toString() ?? '0') ?? 0;
                      rewardChip = '💰 ลดราคา ฿${NumberFormat('#,##0.##').format(amt)}';
                    } else if (p.rewards.containsKey('discount_percent')) {
                      final pct = double.tryParse(p.rewards['discount_percent']?.toString() ?? '0') ?? 0;
                      rewardChip = '💰 ลดราคา ${NumberFormat('#,##0.##').format(pct)}%';
                    } else if (p.rewards.containsKey('get_items')) {
                      isFreeGift = true;
                      final items = p.rewards['get_items'];
                      double giftQty = 1;
                      if (items is List && items.isNotEmpty) {
                        giftQty = double.tryParse((items.first as Map)['qty']?.toString() ?? '1') ?? 1;
                      }
                      rewardChip = '🎁 มีของแถมเพิ่ม (${NumberFormat('#,##0.##').format(giftQty)} ชิ้น)';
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
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
                              child: Text('Pri: ${p.priority}', style: TextStyle(color: Colors.blue.shade700, fontSize: 12)),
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
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.indigo.shade50,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(color: Colors.indigo.shade200),
                                    ),
                                    child: Text(linkChip, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.indigo.shade800)),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: isFreeGift ? Colors.green.shade50 : Colors.amber.shade50,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(color: isFreeGift ? Colors.green.shade300 : Colors.amber.shade300),
                                    ),
                                    child: Text(rewardChip, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: isFreeGift ? Colors.green.shade800 : Colors.amber.shade900)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text('เงื่อนไข: $conditionStr', style: const TextStyle(fontSize: 13)),
                              const SizedBox(height: 4),
                              Text(
                                'ระยะเวลา: ${p.startDate != null ? DateFormat('dd/MM/yyyy').format(p.startDate!) : 'ไม่ระบุ'} - ${p.endDate != null ? DateFormat('dd/MM/yyyy').format(p.endDate!) : 'ไม่ระบุ'}',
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
                              onPressed: () => showDialogAndRefresh(p),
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
                                      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('ยกเลิก', style: TextStyle(color: Colors.grey))),
                                      ElevatedButton(
                                        style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                                        onPressed: () => Navigator.pop(context, true),
                                        child: const Text('ลบข้อมูล', style: TextStyle(color: Colors.white)),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirm == true) {
                                  await controller.deletePromotion(p.id);
                                  if (context.mounted) {
                                    SnackbarUtils.showLeft(context, '🗑️ ลบข้อมูลโปรโมชั่นเรียบร้อย');
                                  }
                                }
                              },
                            ),
                          ],
                        ),
                        onTap: () => showDialogAndRefresh(p),
                      ),
                    );
                  },
                ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showDialogAndRefresh(),
        icon: const Icon(Icons.add),
        label: const Text('เพิ่มโปรโมชั่น'),
      ),
    );
  }
}
