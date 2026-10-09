import 'package:flutter/material.dart';
import '../models/product.dart';
import '../models/price_record.dart';
import '../services/database_helper.dart';
import '../services/price_calculator.dart';
import '../theme/app_theme.dart';
import 'add_price_screen.dart';
import 'price_history_screen.dart';
import 'cart_screen.dart';
import 'scanner_screen.dart';
import '../services/product_lookup_service.dart';
import 'package:image_picker/image_picker.dart';
import '../services/receipt_ai_service.dart';
import 'receipt_review_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentTabIndex = 0;

  // Search & Product State
  List<Product> _allProducts = [];
  Product? _selectedProduct;
  List<PriceRecord> _productRecords = [];
  PriceRecommendation? _recommendation;
  bool _isLoading = true;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    final products = await DatabaseHelper.instance.getAllProducts();
    setState(() {
      _allProducts = products;
      _isLoading = false;
    });
  }

  Future<void> _selectProduct(Product product) async {
    final records = await DatabaseHelper.instance.getPriceRecordsForProduct(product.id);
    final rec = PriceCalculator.analyzeProductDeals(records);

    setState(() {
      _selectedProduct = product;
      _searchController.text = product.name;
      _productRecords = records;
      _recommendation = rec;
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedProduct = null;
      _searchController.clear();
      _productRecords = [];
      _recommendation = null;
    });
  }

  Future<void> _openAddPriceScreen({Product? product}) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddPriceScreen(initialProduct: product),
      ),
    );

    if (result == true) {
      await _loadInitialData();
      if (_selectedProduct != null) {
        _selectProduct(_selectedProduct!);
      }
    }
  }

  Future<void> _scanBarcodeAndAutoSearch() async {
    final scannedCode = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const ScannerScreen()),
    );

    if (scannedCode != null && scannedCode.isNotEmpty) {
      await _handleBarcodeAutoSearch(scannedCode);
    }
  }

  Future<void> _handleBarcodeAutoSearch(String query) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return;

    // 1. ตรวจสอบใน SQLite เครื่องเราก่อน ว่ามีบาร์โค้ดนี้หรือยัง
    final localProduct = await DatabaseHelper.instance.getProductByBarcode(cleanQuery);
    if (localProduct != null) {
      await _selectProduct(localProduct);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('พบข้อมูล: ${localProduct.name}'),
            backgroundColor: AppTheme.primaryColor,
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    // ตรวจสอบว่าตรงกับชื่อสินค้าที่มีในเครื่องหรือไม่
    final nameMatches = await DatabaseHelper.instance.searchProducts(cleanQuery);
    if (nameMatches.isNotEmpty) {
      await _selectProduct(nameMatches.first);
      return;
    }

    // 2. ถ้าไม่พบในเครื่อง -> ค้นหาชื่อสินค้าออนไลน์อัตโนมัติ
    if (!mounted) return;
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
            Text('กำลังค้นหาชื่อสินค้าจากบาร์โค้ดออนไลน์...'),
          ],
        ),
        duration: Duration(seconds: 3),
      ),
    );

    final onlineResult = await ProductLookupService.lookup(cleanQuery);

    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    // 3. เปิดหน้าจดราคาใหม่ พร้อมกรอกชื่อสินค้าและขนาดให้อัตโนมัติ!
    final addResult = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AddPriceScreen(
          initialBarcode: cleanQuery,
          initialProductName: onlineResult?.productName,
          initialUnitSize: onlineResult?.unitSize,
          initialUnitType: onlineResult?.unitType,
        ),
      ),
    );

    if (addResult == true && mounted) {
      await _loadInitialData();
      final newlyAdded = await DatabaseHelper.instance.getProductByBarcode(cleanQuery);
      if (newlyAdded != null) {
        await _selectProduct(newlyAdded);
      }
    }
  }

  final ImagePicker _imagePicker = ImagePicker();

  Future<void> _openReceiptScannerSheet() async {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.receipt_long_rounded, color: AppTheme.primaryColor),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'สแกนใบเสร็จด้วย AI',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'ดึงรายการสินค้า ราคา และโปรโมชันท้ายบิลอัตโนมัติ',
                            style: TextStyle(fontSize: 12, color: Colors.black54),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.camera_alt_rounded, color: Colors.blue),
                  ),
                  title: const Text('ถ่ายรูปใบเสร็จใหม่ (กล้อง)'),
                  subtitle: const Text('ถ่ายสลิปชัดๆ แล้วให้ AI ช่วยแกะข้อมูล'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickReceiptImage(ImageSource.camera);
                  },
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.teal.shade50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.photo_library_rounded, color: Colors.teal),
                  ),
                  title: const Text('เลือกรูปใบเสร็จจากคลังภาพ'),
                  subtitle: const Text('เลือกภาพถ่ายสลิปที่มีอยู่ในเครื่อง'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickReceiptImage(ImageSource.gallery);
                  },
                ),
                const Divider(),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.science_outlined, color: Colors.orange),
                  ),
                  title: const Text('ทดสอบด้วยใบเสร็จตัวอย่าง (Demo)'),
                  subtitle: const Text("ทดลองดูผลลัพธ์บิล Lotus's + คูปองท้ายบิล"),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openDemoReceipt();
                  },
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.purple.shade50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.vpn_key_outlined, color: Colors.purple),
                  ),
                  title: const Text('ตั้งค่า Gemini AI Key'),
                  subtitle: const Text('ใส่ API Key สำหรับเชื่อมต่อ AI โดยตรง'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openApiKeyDialog();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickReceiptImage(ImageSource source) async {
    try {
      final XFile? file = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1920,
        maxHeight: 2560,
        imageQuality: 85,
      );

      if (file != null) {
        await _processReceiptImage(file.path);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('เปิดกล้องหรือรูปภาพไม่สำเร็จ: $e')),
        );
      }
    }
  }

  Future<void> _processReceiptImage(String imagePath) async {
    // แสดง Dialog Loading
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: AppTheme.primaryColor),
                SizedBox(height: 20),
                Text(
                  '🤖 น้อง AI กำลังอ่านใบเสร็จ...',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                SizedBox(height: 8),
                Text(
                  'กำลังสกัดรายการสินค้า ราคา และโปรโมชันท้ายบิล...',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      final receiptData = await ReceiptAiService.parseReceiptImage(imagePath);

      if (mounted) {
        Navigator.pop(context); // ปิด Dialog Loading
        final result = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => ReceiptReviewScreen(receiptData: receiptData),
          ),
        );

        if (result == true && mounted) {
          await _loadInitialData();
        }
      }
    } on MissingApiKeyException {
      if (mounted) {
        Navigator.pop(context); // ปิด Dialog Loading
        _openApiKeyDialog(
          initialMessage: 'กรุณาใส่ Gemini API Key ก่อนเริ่มอ่านใบเสร็จด้วย AI',
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // ปิด Dialog Loading
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('อ่านใบเสร็จไม่สำเร็จ'),
            content: Text('$e\n\nสามารถลองสแกนใหม่อีกครั้ง หรือทดสอบด้วยบิลตัวอย่าง (Demo) ได้ครับ'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('ปิด'),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _openDemoReceipt();
                },
                child: const Text('ลองบิลตัวอย่าง'),
              ),
            ],
          ),
        );
      }
    }
  }

  void _openDemoReceipt() async {
    final mockData = ReceiptAiService.getMockReceiptData();
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ReceiptReviewScreen(receiptData: mockData),
      ),
    );

    if (result == true && mounted) {
      await _loadInitialData();
    }
  }

  Future<void> _openApiKeyDialog({String? initialMessage}) async {
    final currentKey = await ReceiptAiService.getApiKey() ?? '';
    final controller = TextEditingController(text: currentKey);

    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.vpn_key_rounded, color: AppTheme.primaryColor),
            SizedBox(width: 8),
            Text('ตั้งค่า Gemini AI Key'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (initialMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(8),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.amber.shade300),
                ),
                child: Text(
                  initialMessage,
                  style: TextStyle(fontSize: 12, color: Colors.brown.shade800),
                ),
              ),
            ],
            const Text(
              'ใส่ Gemini API Key จาก Google AI Studio เพื่อใช้ความสามารถในการอ่านสลิปและคูปองท้ายบิล (สมัครและรับคีย์ฟรีได้ที่ aistudio.google.com)',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'Gemini API Key',
                hintText: 'AIzaSy...',
                border: OutlineInputBorder(),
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
            onPressed: () async {
              final newKey = controller.text.trim();
              await ReceiptAiService.saveApiKey(newKey);
              if (ctx.mounted) {
                Navigator.pop(ctx);
              }
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('บันทึก Gemini API Key เรียบร้อยแล้ว!'),
                    backgroundColor: AppTheme.successColor,
                  ),
                );
              }
            },
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentTabIndex,
        children: [
          _buildSearchFirstView(),
          const CartScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentTabIndex,
        onDestinationSelected: (index) {
          setState(() => _currentTabIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.search_rounded),
            selectedIcon: Icon(Icons.search_rounded, color: AppTheme.primaryColor),
            label: 'ค้นหา/เช็คราคา',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_basket_outlined),
            selectedIcon: Icon(Icons.shopping_basket, color: AppTheme.primaryColor),
            label: 'ตะกร้าช่วยคำนวณ',
          ),
        ],
      ),
      floatingActionButton: _currentTabIndex == 0
          ? FloatingActionButton.extended(
              onPressed: () => _openAddPriceScreen(),
              backgroundColor: AppTheme.primaryColor,
              icon: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
              label: const Text('จดราคา', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            )
          : null,
    );
  }

  Widget _buildSearchFirstView() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return SafeArea(
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(height: 10),
              // หัวเรื่องแอปมินิมอล
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryColor.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.savings_rounded, color: AppTheme.primaryColor, size: 24),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'ช่วยกันเช็คราคา',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.black87),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'ค้นหารายการ แล้วดูว่าซื้อที่ไหนคุ้มสุด',
                style: TextStyle(fontSize: 13, color: Colors.black45),
              ),
              const SizedBox(height: 24),

              // ช่องค้นหาแบบ Dropdown Autocomplete
              Autocomplete<Product>(
                displayStringForOption: (Product p) => p.name,
                optionsBuilder: (TextEditingValue textEditingValue) {
                  if (textEditingValue.text.isEmpty) {
                    return _allProducts;
                  }
                  return _allProducts.where((Product p) {
                    return p.name.toLowerCase().contains(textEditingValue.text.toLowerCase()) ||
                           (p.barcode != null && p.barcode!.contains(textEditingValue.text));
                  });
                },
                onSelected: (Product p) {
                  _selectProduct(p);
                  FocusScope.of(context).unfocus();
                },
                fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
                  // เชื่อม controller ให้แสดงผลชื่อสินค้าที่ถูกเลือก
                  if (_selectedProduct != null && controller.text.isEmpty) {
                    controller.text = _selectedProduct!.name;
                  }
                  return TextField(
                    controller: controller,
                    focusNode: focusNode,
                    onSubmitted: (val) {
                      if (val.trim().isNotEmpty) {
                        _handleBarcodeAutoSearch(val.trim());
                      }
                    },
                    decoration: InputDecoration(
                      hintText: 'พิมพ์ค้นหา หรือยิงบาร์โค้ด...',
                      prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.primaryColor, size: 24),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (controller.text.isNotEmpty)
                            IconButton(
                              icon: const Icon(Icons.cancel, color: Colors.black38, size: 20),
                              onPressed: () {
                                controller.clear();
                                _clearSelection();
                              },
                            ),
                          IconButton(
                            icon: const Icon(Icons.receipt_long_rounded, color: AppTheme.primaryColor),
                            tooltip: 'สแกนใบเสร็จด้วย AI',
                            onPressed: _openReceiptScannerSheet,
                          ),
                          IconButton(
                            icon: const Icon(Icons.qr_code_scanner_rounded, color: AppTheme.primaryColor),
                            tooltip: 'ยิงบาร์โค้ดสินค้า',
                            onPressed: _scanBarcodeAndAutoSearch,
                          ),
                        ],
                      ),
                    ),
                  );
                },
                optionsViewBuilder: (context, onSelected, options) {
                  return Align(
                    alignment: Alignment.topLeft,
                    child: Material(
                      elevation: 4.0,
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        width: MediaQuery.of(context).size.width - 40,
                        constraints: const BoxConstraints(maxHeight: 250),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          shrinkWrap: true,
                          itemCount: options.length,
                          separatorBuilder: (context, index) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final product = options.elementAt(index);
                            final unitText = product.unitType ?? '';
                            return ListTile(
                              leading: const Icon(Icons.shopping_bag_outlined, color: AppTheme.primaryColor),
                              title: Text(product.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                              subtitle: product.unitSize != null
                                  ? Text('${product.unitSize!.toStringAsFixed(0)} $unitText', style: const TextStyle(fontSize: 12))
                                  : null,
                              onTap: () => onSelected(product),
                            );
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),

              const SizedBox(height: 14),

              // ปุ่มคำสั่งด่วน (สแกนใบเสร็จ AI / ยิงบาร์โค้ด / ตั้งค่า AI Key)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.receipt_long_rounded, size: 18, color: AppTheme.primaryColor),
                      label: const Text('สแกนใบเสร็จ (AI)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      backgroundColor: AppTheme.primaryColor.withValues(alpha: 0.08),
                      side: BorderSide(color: AppTheme.primaryColor.withValues(alpha: 0.3)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      onPressed: _openReceiptScannerSheet,
                    ),
                    const SizedBox(width: 8),
                    ActionChip(
                      avatar: const Icon(Icons.qr_code_scanner_rounded, size: 18, color: AppTheme.primaryColor),
                      label: const Text('ยิงบาร์โค้ด', style: TextStyle(fontSize: 13)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      onPressed: _scanBarcodeAndAutoSearch,
                    ),
                    const SizedBox(width: 8),
                    ActionChip(
                      avatar: const Icon(Icons.vpn_key_outlined, size: 16, color: Colors.black54),
                      label: const Text('ตั้งค่า AI Key', style: TextStyle(fontSize: 13)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      onPressed: _openApiKeyDialog,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // การ์ดคำแนะนำ (แสดงเฉพาะตอนกดค้นหา/เลือกสินค้า)
              if (_selectedProduct != null && _recommendation != null) ...[
                _buildRecommendationCard(),
                const SizedBox(height: 80),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecommendationCard() {
    final best = _recommendation!.bestSingleDeal;

    return Column(
      children: [
        Card(
          elevation: 2.0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: Colors.green.shade300, width: 1.5),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // หัวการ์ด
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.green.shade100,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.workspace_premium, color: Colors.green, size: 16),
                          SizedBox(width: 4),
                          Text('คุ้มที่สุด', style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12)),
                        ],
                      ),
                    ),
                    if (best != null)
                      Text(
                        best.timeAgoText,
                        style: const TextStyle(color: Colors.black45, fontSize: 12),
                      ),
                  ],
                ),
                const SizedBox(height: 14),

                // สรุปชื่อร้านและราคา
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        _selectedProduct!.name,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (_productRecords.isNotEmpty)
                      Text(
                        '(${_productRecords.length} ห้าง)',
                        style: const TextStyle(fontSize: 12, color: Colors.black45),
                      ),
                  ],
                ),
                const SizedBox(height: 8),

                if (best != null) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      const Text('แนะนำซื้อที่ ', style: TextStyle(fontSize: 16, color: Colors.black54)),
                      Text(
                        best.storeName,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppTheme.primaryColor),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        best.effectivePricePerUnit.toStringAsFixed(0),
                        style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: AppTheme.primaryColor),
                      ),
                      const Text(' ฿', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppTheme.primaryColor)),
                      Text(' / ${_selectedProduct!.defaultUnit}', style: const TextStyle(fontSize: 14, color: Colors.black54)),
                    ],
                  ),
                ] else ...[
                  const Text('ยังไม่มีข้อมูลราคา', style: TextStyle(fontSize: 16, color: Colors.black54)),
                ],

                const Divider(height: 24),

                // คำแนะนำเพิ่มเติม / โปรโมชั่น
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.tips_and_updates_outlined, color: Colors.amber, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _recommendation!.recommendationSummary,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.black87),
                          ),
                          if (_recommendation!.promoNote != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              _recommendation!.promoNote!,
                              style: TextStyle(fontSize: 13, color: Colors.green.shade900),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // ปุ่มแอคชั่น
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          side: const BorderSide(color: AppTheme.primaryColor),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => PriceHistoryScreen(product: _selectedProduct!),
                            ),
                          ).then((_) => _selectProduct(_selectedProduct!));
                        },
                        icon: const Icon(Icons.list_alt_rounded, color: AppTheme.primaryColor),
                        label: const Text('ดูเปรียบเทียบทุกห้าง', style: TextStyle(color: AppTheme.primaryColor, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () async {
                          await DatabaseHelper.instance.addToCart(_selectedProduct!);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('เพิ่ม "${_selectedProduct!.name}" ลงในตะกร้าแล้ว'),
                                backgroundColor: AppTheme.primaryColor,
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.add_shopping_cart, size: 20),
                        label: const Text('ใส่ตะกร้า', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
