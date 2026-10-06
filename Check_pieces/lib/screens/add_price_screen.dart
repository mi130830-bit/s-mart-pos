import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../models/product.dart';
import '../models/store.dart';
import '../models/price_record.dart';
import '../services/database_helper.dart';
import '../services/price_calculator.dart';
import '../theme/app_theme.dart';

import '../services/product_lookup_service.dart';
import 'scanner_screen.dart';

class AddPriceScreen extends StatefulWidget {
  final Product? initialProduct;
  final String? initialBarcode;
  final String? initialProductName;
  final double? initialUnitSize;
  final String? initialUnitType;

  const AddPriceScreen({
    super.key,
    this.initialProduct,
    this.initialBarcode,
    this.initialProductName,
    this.initialUnitSize,
    this.initialUnitType,
  });

  @override
  State<AddPriceScreen> createState() => _AddPriceScreenState();
}

class _AddPriceScreenState extends State<AddPriceScreen> {
  final _formKey = GlobalKey<FormState>();
  final _uuid = const Uuid();

  // Controllers
  final _productNameController = TextEditingController();
  final _priceController = TextEditingController();
  final _unitSizeController = TextEditingController();
  final _barcodeController = TextEditingController();
  final _noteController = TextEditingController();

  // Promo custom controllers
  final _customPromoNameController = TextEditingController();
  final _bundleQtyController = TextEditingController(text: '2');
  final _secondDiscountPercentController = TextEditingController(text: '50');

  // State
  List<Store> _stores = [];
  Store? _selectedStore;
  String _selectedPromoType = 'normal'; // 'normal', 'bogo', 'second_discount', 'bundle', 'member', 'custom'
  String? _customPromoDetail;
  String _unitType = 'ml'; // ml, g, ชิ้น
  bool _isLoading = true;

  final List<Map<String, String>> _presetPromos = [
    {'type': 'normal', 'label': 'ราคาปกติ'},
    {'type': 'bogo', 'label': '🎁 1 แถม 1'},
    {'type': 'second_discount', 'label': '🏷️ ชิ้นที่ 2 ลด 50%'},
    {'type': 'bundle', 'label': '📦 ซื้อคู่/หลายชิ้น'},
    {'type': 'member', 'label': '💳 ราคาสมาชิก'},
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialProduct != null) {
      _productNameController.text = widget.initialProduct!.name;
      _barcodeController.text = widget.initialProduct!.barcode ?? '';
      if (widget.initialProduct!.unitSize != null) {
        _unitSizeController.text = widget.initialProduct!.unitSize!.toStringAsFixed(0);
      }
      if (widget.initialProduct!.unitType != null) {
        _unitType = widget.initialProduct!.unitType!;
      }
    } else {
      if (widget.initialBarcode != null) {
        _barcodeController.text = widget.initialBarcode!;
      }
      if (widget.initialProductName != null) {
        _productNameController.text = widget.initialProductName!;
      }
      if (widget.initialUnitSize != null) {
        _unitSizeController.text = widget.initialUnitSize!.toStringAsFixed(0);
      }
      if (widget.initialUnitType != null) {
        _unitType = widget.initialUnitType!;
      }
    }
    _loadStores();
  }

  Future<void> _scanBarcode() async {
    final scannedCode = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const ScannerScreen()),
    );

    if (scannedCode != null && scannedCode.isNotEmpty) {
      if (!mounted) return;
      setState(() {
        _barcodeController.text = scannedCode;
      });

      // ถ้ายังไม่ได้กรอกชื่อสินค้า ให้ดึงชื่อสินค้าออนไลน์อัตโนมัติ
      if (_productNameController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                ),
                SizedBox(width: 12),
                Text('กำลังค้นหาชื่อสินค้าจากบาร์โค้ด...'),
              ],
            ),
            duration: Duration(seconds: 2),
          ),
        );

        final result = await ProductLookupService.lookup(scannedCode);
        if (result != null && mounted) {
          setState(() {
            _productNameController.text = result.productName;
            if (result.unitSize != null) {
              _unitSizeController.text = result.unitSize!.toStringAsFixed(0);
            }
            if (result.unitType != null) {
              _unitType = result.unitType!;
            }
          });

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('พบสินค้า: ${result.productName} (${result.source})'),
              backgroundColor: AppTheme.primaryColor,
            ),
          );
        }
      }
    }
  }

  @override
  void dispose() {
    _productNameController.dispose();
    _priceController.dispose();
    _unitSizeController.dispose();
    _barcodeController.dispose();
    _noteController.dispose();
    _customPromoNameController.dispose();
    _bundleQtyController.dispose();
    _secondDiscountPercentController.dispose();
    super.dispose();
  }

  Future<void> _loadStores() async {
    final stores = await DatabaseHelper.instance.getAllStores();
    setState(() {
      _stores = stores;
      if (_stores.isNotEmpty && _selectedStore == null) {
        _selectedStore = _stores.first;
      }
      _isLoading = false;
    });
  }

  Future<void> _showAddCustomStoreDialog() async {
    final storeNameCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('เพิ่มร้านค้า / แหล่งซื้อใหม่'),
        content: TextField(
          controller: storeNameCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'เช่น ร้านป้าณี, ตลาดนัด, ซุปเปอร์แถวบ้าน',
            labelText: 'ชื่อร้านค้า',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            onPressed: () async {
              final name = storeNameCtrl.text.trim();
              if (name.isNotEmpty) {
                final newStore = await DatabaseHelper.instance.insertCustomStore(name);
                if (ctx.mounted) Navigator.pop(ctx);
                if (!mounted) return;
                await _loadStores();
                setState(() {
                  _selectedStore = newStore;
                });
              }
            },
            child: const Text('เพิ่มร้าน'),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddCustomPromoDialog() async {
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('กำหนดโปรโมชั่นเอง'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _customPromoNameController,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'เช่น ลด 20 บาทเมื่อซื้อครบ 200, แถมกระเป๋า',
                labelText: 'ชื่อ/รายละเอียดโปรโมชั่น',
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
              final name = _customPromoNameController.text.trim();
              if (name.isNotEmpty) {
                setState(() {
                  _selectedPromoType = 'custom';
                  _customPromoDetail = name;
                });
                Navigator.pop(ctx);
              }
            },
            child: const Text('ตกลง'),
          ),
        ],
      ),
    );
  }

  Future<void> _savePriceRecord() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedStore == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('กรุณาเลือกร้านค้า')),
      );
      return;
    }

    final db = DatabaseHelper.instance;
    final productName = _productNameController.text.trim();
    final price = double.parse(_priceController.text.trim());
    final unitSize = double.tryParse(_unitSizeController.text.trim());

    // 1. ตรวจสอบสินค้า หากไม่มีให้สร้างใหม่
    Product? product = widget.initialProduct;
    if (product == null) {
      final existingProducts = await db.searchProducts(productName);
      final exactMatch = existingProducts.where(
        (p) => p.name.toLowerCase() == productName.toLowerCase()
      ).toList();

      if (exactMatch.isNotEmpty) {
        product = exactMatch.first;
      } else {
        product = Product(
          id: _uuid.v4(),
          name: productName,
          barcode: _barcodeController.text.trim().isEmpty ? null : _barcodeController.text.trim(),
          unitSize: unitSize,
          unitType: _unitType,
          createdAt: DateTime.now(),
        );
        await db.insertProduct(product);
      }
    }

    // 2. คำนวณราคาเฉลี่ยต่อชิ้นจริง
    double? promoQty;
    double? promoTotalCost;
    double? secondDiscount;

    if (_selectedPromoType == 'bundle') {
      promoQty = double.tryParse(_bundleQtyController.text.trim()) ?? 2.0;
      promoTotalCost = price; // ราคารวมของแพ็ค
    } else if (_selectedPromoType == 'second_discount') {
      secondDiscount = double.tryParse(_secondDiscountPercentController.text.trim()) ?? 50.0;
    }

    final calculation = PriceCalculator.calculateEffectivePrice(
      stickerPrice: price,
      promoType: _selectedPromoType,
      promoQty: promoQty,
      promoTotalCost: promoTotalCost,
      secondDiscountPercent: secondDiscount,
      unitSize: unitSize,
    );

    String? promoDetailText;
    if (_selectedPromoType == 'bogo') {
      promoDetailText = '1 แถม 1';
    } else if (_selectedPromoType == 'second_discount') {
      promoDetailText = 'ชิ้นที่ 2 ลด ${_secondDiscountPercentController.text}%';
    } else if (_selectedPromoType == 'bundle') {
      promoDetailText = 'ซื้อ ${_bundleQtyController.text} ชิ้น ราคา $price บ.';
    } else if (_selectedPromoType == 'member') {
      promoDetailText = 'ราคาสมาชิก';
    } else if (_selectedPromoType == 'custom') {
      promoDetailText = _customPromoDetail;
    }

    final record = PriceRecord(
      id: _uuid.v4(),
      productId: product.id,
      productName: product.name,
      storeId: _selectedStore!.id,
      storeName: _selectedStore!.name,
      price: price,
      promoType: _selectedPromoType,
      promoDetail: promoDetailText,
      effectiveQuantity: calculation.effectiveQty,
      effectivePricePerUnit: calculation.effectivePricePerUnit,
      unitSize: unitSize,
      unitType: _unitType,
      normalizedPrice: calculation.normalizedPrice,
      recordedAt: DateTime.now(),
      note: _noteController.text.trim().isEmpty ? null : _noteController.text.trim(),
    );

    await db.insertPriceRecord(record);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('บันทึกราคา "${product.name}" สำเร็จแล้ว!'),
          backgroundColor: AppTheme.primaryColor,
        ),
      );
      Navigator.pop(context, true); // เด้งกลับหน้าแรกทันที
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
        title: const Text('จดราคาใหม่'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. ชื่อสินค้า
              const Text('📦 ข้อมูลสินค้า', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 8),
              TextFormField(
                controller: _barcodeController,
                decoration: InputDecoration(
                  labelText: 'บาร์โค้ด (ยิงเพื่อดึงชื่ออัตโนมัติ)',
                  hintText: 'เช่น 8851932356789',
                  prefixIcon: const Icon(Icons.qr_code_2_rounded),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.qr_code_scanner_rounded, color: AppTheme.primaryColor),
                    tooltip: 'ยิงบาร์โค้ด',
                    onPressed: _scanBarcode,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _productNameController,
                decoration: const InputDecoration(
                  labelText: 'ชื่อสินค้า *',
                  hintText: 'เช่น น้ำยาซักผ้า บรีส เอกเซล, สบู่นกแก้ว',
                  prefixIcon: Icon(Icons.shopping_bag_outlined),
                ),
                validator: (val) => (val == null || val.trim().isEmpty) ? 'กรุณากรอกชื่อสินค้า' : null,
              ),
              const SizedBox(height: 12),

              // ขนาดบรรจุ (ไม่บังคับ แต่ช่วยให้เทียบปริมาณได้)
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      controller: _unitSizeController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'ขนาดบรรจุ (ถ้ามี)',
                        hintText: 'เช่น 1400, 600',
                        prefixIcon: Icon(Icons.scale_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      initialValue: _unitType,
                      decoration: const InputDecoration(labelText: 'หน่วย'),
                      items: const [
                        DropdownMenuItem(value: 'ml', child: Text('มล. (ml)')),
                        DropdownMenuItem(value: 'g', child: Text('กรัม (g)')),
                        DropdownMenuItem(value: 'ชิ้น', child: Text('ชิ้น/อัน')),
                      ],
                      onChanged: (val) {
                        if (val != null) setState(() => _unitType = val);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // 2. สถานที่ซื้อ / ร้านค้า
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('🏪 ซื้อที่ไหน (สถานที่/ห้าง)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  TextButton.icon(
                    onPressed: _showAddCustomStoreDialog,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('เพิ่มร้านเอง'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _stores.map((store) {
                  final isSelected = _selectedStore?.id == store.id;
                  return ChoiceChip(
                    label: Text(store.name),
                    selected: isSelected,
                    selectedColor: AppTheme.primaryColor.withValues(alpha: 0.2),
                    checkmarkColor: AppTheme.primaryColor,
                    labelStyle: TextStyle(
                      color: isSelected ? AppTheme.primaryColor : Colors.black87,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    ),
                    onSelected: (selected) {
                      if (selected) setState(() => _selectedStore = store);
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 24),

              // 3. ราคา
              const Text('💰 ราคาที่เจอ', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 8),
              TextFormField(
                controller: _priceController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppTheme.primaryColor),
                decoration: const InputDecoration(
                  labelText: 'ราคา (บาท) *',
                  hintText: 'เช่น 140',
                  prefixIcon: Icon(Icons.attach_money_rounded),
                  suffixText: 'บาท',
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) return 'กรุณาใส่ราคา';
                  if (double.tryParse(val.trim()) == null) return 'ตัวเลขไม่ถูกต้อง';
                  return null;
                },
              ),
              const SizedBox(height: 24),

              // 4. โปรโมชั่น
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('🏷️ โปรโมชั่น', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  TextButton.icon(
                    onPressed: _showAddCustomPromoDialog,
                    icon: const Icon(Icons.edit_note, size: 18),
                    label: const Text('เพิ่มโปรเอง'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ..._presetPromos.map((p) {
                    final isSelected = _selectedPromoType == p['type'];
                    return ChoiceChip(
                      label: Text(p['label']!),
                      selected: isSelected,
                      selectedColor: Colors.amber.withValues(alpha: 0.3),
                      checkmarkColor: Colors.brown,
                      labelStyle: TextStyle(
                        color: isSelected ? Colors.brown.shade900 : Colors.black87,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      ),
                      onSelected: (selected) {
                        if (selected) {
                          setState(() {
                            _selectedPromoType = p['type']!;
                          });
                        }
                      },
                    );
                  }),
                  if (_selectedPromoType == 'custom')
                    ChoiceChip(
                      label: Text('⭐ ${_customPromoDetail ?? 'โปรกำหนดเอง'}'),
                      selected: true,
                      selectedColor: Colors.purple.withValues(alpha: 0.2),
                      onSelected: (_) {},
                    ),
                ],
              ),
              const SizedBox(height: 32),

              // 5. ปุ่มบันทึก
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _savePriceRecord,
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('บันทึกราคา', style: TextStyle(fontSize: 18)),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}
