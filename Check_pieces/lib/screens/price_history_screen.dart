import 'package:flutter/material.dart';
import '../models/product.dart';
import '../models/price_record.dart';
import '../services/database_helper.dart';
import '../services/price_calculator.dart';
import '../theme/app_theme.dart';
import 'add_price_screen.dart';

class PriceHistoryScreen extends StatefulWidget {
  final Product product;

  const PriceHistoryScreen({super.key, required this.product});

  @override
  State<PriceHistoryScreen> createState() => _PriceHistoryScreenState();
}

class _PriceHistoryScreenState extends State<PriceHistoryScreen> {
  List<PriceRecord> _records = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadRecords();
  }

  Future<void> _loadRecords() async {
    final records = await DatabaseHelper.instance.getPriceRecordsForProduct(widget.product.id);
    setState(() {
      _records = records;
      _isLoading = false;
    });
  }

  Future<void> _deleteRecord(PriceRecord record) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ลบรายการราคานี้?'),
        content: Text('ต้องการลบราคาของ ${record.storeName} (${record.price.toStringAsFixed(0)} บ.) หรือไม่?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ลบ'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await DatabaseHelper.instance.deletePriceRecord(record.id);
      _loadRecords();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ลบราคาเรียบร้อยแล้ว')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final recommendation = PriceCalculator.analyzeProductDeals(_records);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.product.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_shopping_cart),
            tooltip: 'ใส่ลงตะกร้า',
            onPressed: () async {
              await DatabaseHelper.instance.addToCart(widget.product);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('เพิ่ม "${widget.product.name}" ลงในตะกร้าแล้ว'),
                    backgroundColor: AppTheme.primaryColor,
                  ),
                );
              }
            },
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _records.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.price_check, size: 64, color: Colors.grey),
                      const SizedBox(height: 12),
                      const Text('ยังไม่มีประวัติราคาของสินค้านี้', style: TextStyle(color: Colors.grey, fontSize: 16)),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: () async {
                          final res = await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AddPriceScreen(initialProduct: widget.product),
                            ),
                          );
                          if (res == true) _loadRecords();
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('จดราคาเป็นที่แรก'),
                      ),
                    ],
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16.0),
                  children: [
                    // การ์ดคำแนะนำด้านบน
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.green.shade200),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.lightbulb, color: Colors.green, size: 28),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('คำแนะนำความคุ้มค่า', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.green)),
                                const SizedBox(height: 4),
                                Text(
                                  recommendation.recommendationSummary,
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.black87),
                                ),
                                if (recommendation.promoNote != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    recommendation.promoNote!,
                                    style: TextStyle(fontSize: 13, color: Colors.green.shade900),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    const Text(
                      'เปรียบเทียบราคาทุกห้าง/ร้าน (เรียงจากถูกไปแพง)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.black54),
                    ),
                    const SizedBox(height: 8),

                    // ลิสต์รายการราคา
                    ...List.generate(_records.length, (index) {
                      final record = _records[index];
                      final isBest = index == 0;

                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: isBest ? AppTheme.primaryColor : Colors.transparent,
                            width: isBest ? 2 : 0,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: isBest ? AppTheme.primaryColor : Colors.grey.shade200,
                                    radius: 18,
                                    child: Text(
                                      '${index + 1}',
                                      style: TextStyle(
                                        color: isBest ? Colors.white : Colors.black87,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              record.storeName,
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                            ),
                                            if (isBest) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: Colors.green.shade100,
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: const Text('ถูกที่สุด 🏆', style: TextStyle(fontSize: 11, color: Colors.green, fontWeight: FontWeight.bold)),
                                              ),
                                            ],
                                          ],
                                        ),
                                        Text(
                                          record.timeAgoText,
                                          style: const TextStyle(color: Colors.black45, fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        '${record.effectivePricePerUnit.toStringAsFixed(0)} ฿',
                                        style: TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.bold,
                                          color: isBest ? AppTheme.primaryColor : Colors.black87,
                                        ),
                                      ),
                                      Text(
                                        'ต่อ${widget.product.defaultUnit}',
                                        style: const TextStyle(fontSize: 11, color: Colors.black45),
                                      ),
                                    ],
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                                    onPressed: () => _deleteRecord(record),
                                  ),
                                ],
                              ),
                              if (record.promoType != 'normal') ...[
                                const Divider(height: 16),
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: Colors.amber.shade100,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        record.promoLabel,
                                        style: TextStyle(fontSize: 12, color: Colors.brown.shade800, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'ราคาป้าย: ${record.price.toStringAsFixed(0)} บาท',
                                      style: const TextStyle(fontSize: 13, color: Colors.black54),
                                    ),
                                  ],
                                ),
                              ],
                              if (record.normalizedPrice != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'เฉลี่ย 100 ${record.unitType ?? 'มล.'}: ${record.normalizedPrice!.toStringAsFixed(2)} บาท',
                                  style: const TextStyle(fontSize: 12, color: Colors.black45),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final res = await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => AddPriceScreen(initialProduct: widget.product)),
          );
          if (res == true) _loadRecords();
        },
        backgroundColor: AppTheme.primaryColor,
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('จดราคาของสินค้านี้เพิ่ม', style: TextStyle(color: Colors.white)),
      ),
    );
  }
}
