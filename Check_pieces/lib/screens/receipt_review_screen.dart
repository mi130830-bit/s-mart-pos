import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../models/product.dart';
import '../models/price_record.dart';
import '../models/receipt_data.dart';
import '../services/database_helper.dart';
import '../theme/app_theme.dart';

class ReceiptReviewScreen extends StatefulWidget {
  final ReceiptData receiptData;

  const ReceiptReviewScreen({
    super.key,
    required this.receiptData,
  });

  @override
  State<ReceiptReviewScreen> createState() => _ReceiptReviewScreenState();
}

class _ReceiptReviewScreenState extends State<ReceiptReviewScreen> {
  static const _uuid = Uuid();

  late String _storeName;
  late String? _storeBranch;
  late DateTime _receiptDate;
  late List<ReceiptParsedItem> _items;
  late List<ReceiptPromoBottom> _bottomPromotions;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _storeName = widget.receiptData.storeName;
    _storeBranch = widget.receiptData.storeBranch;
    _receiptDate = widget.receiptData.receiptDate ?? DateTime.now();
    _items = List.from(widget.receiptData.items);
    _bottomPromotions = List.from(widget.receiptData.bottomPromotions);
  }

  int get _selectedCount => _items.where((i) => i.isSelected).length;

  double get _selectedTotal => _items
      .where((i) => i.isSelected)
      .fold(0.0, (sum, i) => sum + (i.price * i.quantity));

  void _toggleSelectAll(bool? value) {
    final target = value ?? true;
    setState(() {
      for (var item in _items) {
        item.isSelected = target;
      }
    });
  }

  void _editStoreDialog() {
    final nameController = TextEditingController(text: _storeName);
    final branchController = TextEditingController(text: _storeBranch ?? '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('แก้ไขข้อมูลร้านค้า'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(
                labelText: 'ชื่อร้าน / ห้าง',
                hintText: "เช่น Lotus's, Big C, CJ MORE",
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: branchController,
              decoration: const InputDecoration(
                labelText: 'สาขา (ถ้ามี)',
                hintText: 'เช่น สาขาท่าข้าม',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            onPressed: () {
              final newName = nameController.text.trim();
              if (newName.isNotEmpty) {
                setState(() {
                  _storeName = newName;
                  _storeBranch = branchController.text.trim().isEmpty
                      ? null
                      : branchController.text.trim();
                });
              }
              Navigator.pop(ctx);
            },
            child: const Text('ตกลง'),
          ),
        ],
      ),
    );
  }

  void _editItemDialog(int index) {
    final item = _items[index];
    final nameController = TextEditingController(text: item.name);
    final priceController = TextEditingController(text: item.price.toString());
    final qtyController = TextEditingController(text: item.quantity.toString());
    final promoController = TextEditingController(text: item.promoNote ?? '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('แก้ไขรายการสินค้า'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(labelText: 'ชื่อสินค้า'),
                maxLines: 2,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: priceController,
                      decoration: const InputDecoration(labelText: 'ราคา (บาท)'),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: qtyController,
                      decoration: const InputDecoration(labelText: 'จำนวน'),
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: promoController,
                decoration: const InputDecoration(
                  labelText: 'บันทึกโปรโมชัน (ถ้ามี)',
                  hintText: 'เช่น ซื้อ 2 แถม 1, ลด 5 บ.',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            onPressed: () {
              final newName = nameController.text.trim();
              final newPrice = double.tryParse(priceController.text) ?? item.price;
              final newQty = int.tryParse(qtyController.text) ?? item.quantity;
              if (newName.isNotEmpty) {
                setState(() {
                  item.name = newName;
                  item.price = newPrice;
                  item.quantity = newQty;
                  item.promoNote = promoController.text.trim().isEmpty
                      ? null
                      : promoController.text.trim();
                });
              }
              Navigator.pop(ctx);
            },
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
  }

  void _addItemDialog() {
    final nameController = TextEditingController();
    final priceController = TextEditingController();
    final promoController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('เพิ่มรายการสินค้าใหม่'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: 'ชื่อสินค้า'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: priceController,
              decoration: const InputDecoration(labelText: 'ราคา (บาท)'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: promoController,
              decoration: const InputDecoration(
                labelText: 'โปรโมชัน (ถ้ามี)',
                hintText: 'เช่น ลดพิเศษ, แถม 1',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            onPressed: () {
              final name = nameController.text.trim();
              final price = double.tryParse(priceController.text) ?? 0.0;
              if (name.isNotEmpty && price > 0) {
                setState(() {
                  _items.add(ReceiptParsedItem(
                    name: name,
                    price: price,
                    promoNote: promoController.text.trim().isEmpty
                        ? null
                        : promoController.text.trim(),
                  ));
                });
              }
              Navigator.pop(ctx);
            },
            child: const Text('เพิ่ม'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveAllSelectedItems() async {
    final selectedItems = _items.where((i) => i.isSelected).toList();
    if (selectedItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('กรุณาเลือกรายการสินค้าอย่างน้อย 1 รายการ')),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final db = DatabaseHelper.instance;

      // 1. ตรวจสอบหรือสร้างร้านค้า
      final fullStoreTitle = _storeBranch != null && _storeBranch!.isNotEmpty
          ? '$_storeName ($_storeBranch)'
          : _storeName;
      final store = await db.insertCustomStore(fullStoreTitle);

      int addedCount = 0;

      // 2. วนลูปบันทึกแต่ละรายการ
      for (final item in selectedItems) {
        // ค้นหาว่ามีสินค้าชื่อนี้ในระบบหรือยัง
        final matches = await db.searchProducts(item.name);
        String productId;

        if (matches.isNotEmpty) {
          // ใช้สินค้าเดิม
          productId = matches.first.id;
        } else {
          // สร้างสินค้าใหม่
          productId = _uuid.v4();
          final newProduct = Product(
            id: productId,
            name: item.name,
            defaultUnit: item.unit ?? 'ชิ้น',
            createdAt: DateTime.now(),
          );
          await db.insertProduct(newProduct);
        }

        // 3. สร้าง PriceRecord
        final priceRecord = PriceRecord(
          id: _uuid.v4(),
          productId: productId,
          productName: item.name,
          storeId: store.id,
          storeName: store.name,
          price: item.price,
          promoType: item.promoNote != null ? 'discount' : 'normal',
          promoDetail: item.promoNote,
          effectivePricePerUnit: item.price,
          effectiveQuantity: item.quantity.toDouble(),
          recordedAt: _receiptDate,
          note: 'สแกนจากใบเสร็จ AI',
        );

        await db.insertPriceRecord(priceRecord);
        addedCount++;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('🎉 บันทึกข้อมูลสำเร็จ $addedCount รายการเรียบร้อยแล้ว!'),
            backgroundColor: AppTheme.successColor,
            duration: const Duration(seconds: 3),
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('เกิดข้อผิดพลาดในการบันทึก: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat('dd/MM/yyyy HH:mm');

    return Scaffold(
      appBar: AppBar(
        title: const Text('ตรวจทานข้อมูลจากใบเสร็จ'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_circle_outline),
            tooltip: 'เพิ่มรายการเอง',
            onPressed: _addItemDialog,
          ),
        ],
      ),
      body: _isSaving
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('กำลังบันทึกข้อมูลสินค้าลงเครื่อง...'),
                ],
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _buildReceiptHeaderCard(dateFormat),
                      const SizedBox(height: 16),
                      if (_bottomPromotions.isNotEmpty) ...[
                        _buildBottomPromotionsCard(),
                        const SizedBox(height: 16),
                      ],
                      _buildItemsHeader(),
                      const SizedBox(height: 8),
                      if (_items.isEmpty)
                        const Center(
                          child: Padding(
                            padding: EdgeInsets.all(32),
                            child: Text(
                              'ไม่พบรายการสินค้าในใบเสร็จนี้\nแตะปุ่ม + ด้านบนเพื่อเพิ่มรายการเอง',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey),
                            ),
                          ),
                        )
                      else
                        ..._items.asMap().entries.map((entry) {
                          return _buildItemTile(entry.key, entry.value);
                        }),
                    ],
                  ),
                ),
                _buildStickyBottomBar(),
              ],
            ),
    );
  }

  Widget _buildReceiptHeaderCard(DateFormat dateFormat) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxStyle.subtle,
        ],
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.receipt_long, color: AppTheme.primaryColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _storeName,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (_storeBranch != null)
                      Text(
                        _storeBranch!,
                        style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                      ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 20),
                tooltip: 'แก้ไขร้าน',
                onPressed: _editStoreDialog,
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.calendar_today_outlined, size: 14, color: Colors.grey.shade600),
                  const SizedBox(width: 6),
                  Text(
                    dateFormat.format(_receiptDate),
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                  ),
                ],
              ),
              if (widget.receiptData.totalAmount != null)
                Text(
                  'ยอดบิล: ฿${widget.receiptData.totalAmount!.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primaryDark,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBottomPromotionsCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFFFFF8E1),
            const Color(0xFFFFECB3).withValues(alpha: 0.6),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFFD54F)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.confirmation_num_rounded, color: Color(0xFFE65100), size: 22),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'โปรโมชัน & คูปองท้ายบิล (AI ตรวจพบ)',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFE65100),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFE65100),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${_bottomPromotions.length} สิทธิ์',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ..._bottomPromotions.map((promo) {
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFFE082)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          promo.title,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: Color(0xFFBF360C),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy_rounded, size: 18, color: Colors.grey),
                        tooltip: 'คัดลอกข้อความ',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () {
                          final text = '${promo.title}\n${promo.description ?? ''} ${promo.expiryDate != null ? '(หมดเขต: ${promo.expiryDate})' : ''}';
                          Clipboard.setData(ClipboardData(text: text));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('คัดลอกข้อความโปรโมชันแล้ว!')),
                          );
                        },
                      ),
                    ],
                  ),
                  if (promo.description != null && promo.description!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      promo.description!,
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade800),
                    ),
                  ],
                  if (promo.expiryDate != null || promo.couponCode != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (promo.expiryDate != null) ...[
                          Icon(Icons.timer_outlined, size: 13, color: Colors.orange.shade800),
                          const SizedBox(width: 4),
                          Text(
                            'หมดเขต: ${promo.expiryDate}',
                            style: TextStyle(fontSize: 11, color: Colors.orange.shade900),
                          ),
                          const SizedBox(width: 12),
                        ],
                        if (promo.couponCode != null) ...[
                          Icon(Icons.qr_code, size: 13, color: Colors.grey.shade700),
                          const SizedBox(width: 4),
                          Text(
                            'รหัส: ${promo.couponCode}',
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade800, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildItemsHeader() {
    final allSelected = _items.isNotEmpty && _items.every((i) => i.isSelected);

    return Row(
      children: [
        Checkbox(
          value: allSelected,
          onChanged: _toggleSelectAll,
          activeColor: AppTheme.primaryColor,
        ),
        Text(
          'รายการสินค้าที่ตรวจพบ (${_items.length})',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        const Spacer(),
        Text(
          'เลือก $_selectedCount รายการ',
          style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
        ),
      ],
    );
  }

  Widget _buildItemTile(int index, ReceiptParsedItem item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: item.isSelected ? Colors.white : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: item.isSelected ? AppTheme.primaryColor.withValues(alpha: 0.3) : Colors.grey.shade300,
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        leading: Checkbox(
          value: item.isSelected,
          onChanged: (val) {
            setState(() => item.isSelected = val ?? false);
          },
          activeColor: AppTheme.primaryColor,
        ),
        title: Text(
          item.name,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
            decoration: item.isSelected ? null : TextDecoration.lineThrough,
            color: item.isSelected ? Colors.black87 : Colors.grey,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Row(
              children: [
                Text(
                  '฿${item.price.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primaryColor,
                    fontSize: 15,
                  ),
                ),
                if (item.quantity > 1) ...[
                  const SizedBox(width: 8),
                  Text(
                    'x${item.quantity} = ฿${(item.price * item.quantity).toStringAsFixed(2)}',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                ],
              ],
            ),
            if (item.promoNote != null) ...[
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '🏷️ ${item.promoNote!}',
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.red.shade700,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 20),
              tooltip: 'แก้ไข',
              onPressed: () => _editItemDialog(index),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 20, color: Colors.grey),
              tooltip: 'ลบแถวนี้',
              onPressed: () {
                setState(() => _items.removeAt(index));
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStickyBottomBar() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'เลือก $_selectedCount จาก ${_items.length} รายการ',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                  Text(
                    'รวม ฿${_selectedTotal.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primaryDark,
                    ),
                  ),
                ],
              ),
            ),
            ElevatedButton.icon(
              onPressed: _selectedCount == 0 ? null : _saveAllSelectedItems,
              icon: const Icon(Icons.save_rounded),
              label: Text('บันทึกเข้าเครื่อง ($_selectedCount)'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BoxStyle {
  static final subtle = BoxShadow(
    color: Colors.black.withValues(alpha: 0.04),
    blurRadius: 12,
    offset: const Offset(0, 4),
  );
}
