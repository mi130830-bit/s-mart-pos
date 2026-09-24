import 'package:flutter/material.dart';
import '../models/cart_item.dart';
import '../services/database_helper.dart';
import '../services/cart_service.dart';
import '../theme/app_theme.dart';

class CartScreen extends StatefulWidget {
  const CartScreen({super.key});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  List<CartItem> _cartItems = [];
  TripAnalysisResult? _analysisResult;
  bool _isLoading = true;
  bool _isAnalyzing = false;

  @override
  void initState() {
    super.initState();
    _loadCart();
  }

  Future<void> _loadCart() async {
    final items = await DatabaseHelper.instance.getCartItems();
    setState(() {
      _cartItems = items;
      _isLoading = false;
      _analysisResult = null; // รีเซ็ตผลการวิเคราะห์เมื่อรายการเปลี่ยน
    });
    if (items.isNotEmpty) {
      _runAnalysis();
    }
  }

  Future<void> _runAnalysis() async {
    setState(() => _isAnalyzing = true);
    final result = await CartService.analyzeTripOptions(_cartItems);
    setState(() {
      _analysisResult = result;
      _isAnalyzing = false;
    });
  }

  Future<void> _updateQty(CartItem item, int delta) async {
    final newQty = item.targetQuantity + delta;
    await DatabaseHelper.instance.updateCartQuantity(item.id, newQty);
    _loadCart();
  }

  Future<void> _removeItem(CartItem item) async {
    await DatabaseHelper.instance.removeFromCart(item.id);
    _loadCart();
  }

  Future<void> _clearAll() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ล้างตะกร้าทั้งหมด?'),
        content: const Text('ต้องการลบรายการทั้งหมดในตะกร้าใช่หรือไม่?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ล้างตะกร้า'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await DatabaseHelper.instance.clearCart();
      _loadCart();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('🧺 ตะกร้าช่วยคำนวณ'),
        actions: [
          if (_cartItems.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep_outlined, color: Colors.redAccent),
              tooltip: 'ล้างตะกร้า',
              onPressed: _clearAll,
            ),
        ],
      ),
      body: _cartItems.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: const [
                  Icon(Icons.shopping_basket_outlined, size: 72, color: Colors.grey),
                  SizedBox(height: 16),
                  Text('ยังไม่มีสินค้าในตะกร้า', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black54)),
                  SizedBox(height: 8),
                  Text('ค้นหาหรือเลือกสินค้า แล้วกด "ใส่ตะกร้า" เพื่อคำนวณความคุ้มค่า', style: TextStyle(color: Colors.grey)),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: _loadCart,
              child: ListView(
                padding: const EdgeInsets.all(16.0),
                children: [
                  // ส่วนหัวรายการ
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'ของที่จะซื้อรอบนี้ (${_cartItems.length} รายการ)',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      if (_isAnalyzing)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // รายการสินค้าในตะกร้า
                  ..._cartItems.map((item) {
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.productName,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                              ),
                            ),
                            Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline, size: 22, color: Colors.black54),
                                  onPressed: () => _updateQty(item, -1),
                                ),
                                Text(
                                  '${item.targetQuantity}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.add_circle_outline, size: 22, color: AppTheme.primaryColor),
                                  onPressed: () => _updateQty(item, 1),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close, size: 20, color: Colors.grey),
                                  onPressed: () => _removeItem(item),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),

                  const SizedBox(height: 16),

                  // ผลการวิเคราะห์เปรียบเทียบ
                  if (_analysisResult != null) ...[
                    const Divider(height: 32),
                    const Text(
                      '💡 ผลการวิเคราะห์ความคุ้มค่า',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.black87),
                    ),
                    const SizedBox(height: 12),

                    // ทางเลือก A: ไปที่เดียวจบ
                    if (_analysisResult!.bestSingleStore != null) ...[
                      Card(
                        color: Colors.blue.shade50,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(color: Colors.blue.shade200),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.local_shipping_outlined, color: Colors.blue, size: 24),
                                  const SizedBox(width: 8),
                                  const Text('ทางเลือก A: ไปที่เดียวจบ (ประหยัดเวลา)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.blue)),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'ไปที่ ${_analysisResult!.bestSingleStore!.storeName} ที่เดียว',
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'ยอดรวมประมาณ: ${_analysisResult!.bestSingleStore!.totalCost.toStringAsFixed(0)} บาท',
                                style: TextStyle(fontSize: 16, color: Colors.blue.shade900, fontWeight: FontWeight.w600),
                              ),
                              if (!_analysisResult!.bestSingleStore!.isComplete) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '⚠️ ขาด ${_analysisResult!.bestSingleStore!.missingItemNames.join(", ")} (ยังไม่มีบันทึกราคา)',
                                  style: const TextStyle(fontSize: 12, color: Colors.deepOrange),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // ทางเลือก B: แยกซื้อประหยัดสูงสุด
                    Card(
                      color: Colors.green.shade50,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(color: Colors.green.shade300, width: 1.5),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.savings_outlined, color: Colors.green, size: 24),
                                const SizedBox(width: 8),
                                const Text('ทางเลือก B: แยกซื้อ (ประหยัดเงินสูงสุด 🏆)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.green)),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'ยอดรวม: ${_analysisResult!.splitTotalCost.toStringAsFixed(0)} บาท',
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.green),
                            ),
                            if (_analysisResult!.maxSavings != null && _analysisResult!.maxSavings! > 0) ...[
                              const SizedBox(height: 2),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.green.shade200,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '🎉 ประหยัดเพิ่มได้ ${_analysisResult!.maxSavings!.toStringAsFixed(0)} บาท เมื่อเทียบกับไปที่เดียว!',
                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.green.shade900),
                                ),
                              ),
                            ],
                            const Divider(height: 20),
                            const Text('แผนการซื้อแยกตามร้าน:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            const SizedBox(height: 6),
                            ..._analysisResult!.splitPlanByStore.entries.map((entry) {
                              final store = entry.key;
                              final items = entry.value;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 6.0),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('📍 $store:', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                    ...items.map((it) => Padding(
                                      padding: const EdgeInsets.only(left: 14.0),
                                      child: Text(
                                        '• ${it.cartItem.productName} x${it.cartItem.targetQuantity} (${it.lineTotal.toStringAsFixed(0)} บ.)',
                                        style: const TextStyle(fontSize: 13, color: Colors.black87),
                                      ),
                                    )),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}
