import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:pdf/pdf.dart';

import '../../models/product.dart';
import '../../models/stock_claim_model.dart';
import '../../models/supplier.dart';
import '../../repositories/product_repository.dart';
import '../../repositories/stock_repository.dart';
import '../../repositories/supplier_repository.dart';
import '../../services/alert_service.dart';
import '../../services/api_service.dart';
import '../../services/pdf/claim_slip_pdf.dart';
import '../../services/printing/core/print_core_service.dart';
import '../../state/auth_provider.dart';
import '../../widgets/common/custom_buttons.dart';
import 'product_selection_dialog.dart';

class StockWriteOffClaimsScreen extends ConsumerStatefulWidget {
  const StockWriteOffClaimsScreen({super.key});

  @override
  ConsumerState<StockWriteOffClaimsScreen> createState() =>
      _StockWriteOffClaimsScreenState();
}

class _StockWriteOffClaimsScreenState
    extends ConsumerState<StockWriteOffClaimsScreen> {
  final StockRepository _stockRepo = StockRepository();
  final ProductRepository _productRepo = ProductRepository();
  final SupplierRepository _supplierRepo = SupplierRepository();

  // --- Form State ---
  SpecialStockType _selectedType = SpecialStockType.claimPending;
  Product? _selectedProduct;
  final TextEditingController _qtyCtrl = TextEditingController(text: '1');
  final TextEditingController _reasonCtrl = TextEditingController();
  final TextEditingController _serialCtrl = TextEditingController();

  Supplier? _selectedSupplier;
  List<Supplier> _suppliers = [];

  Uint8List? _attachedImageBytes;
  bool _isSubmitting = false;

  // --- Board State ---
  List<StockClaim> _claims = [];
  bool _isLoadingClaims = false;
  String _selectedStatusFilter = 'ALL';
  final TextEditingController _boardSearchCtrl = TextEditingController();

  // Quick Chips
  final Map<SpecialStockType, List<String>> _quickChips = {
    SpecialStockType.useInternal: [
      'หลอดไฟหน้าร้าน',
      'เทปใสแพ็คของ',
      'ปูนซ่อมพื้นร้าน',
      'ถุงขยะ/อุปกรณ์ทำความสะอาด',
      'สายไฟ/ปลั๊กไฟชำรุด',
      'ใบตัด/ใบเจียรใช้ในโกดัง',
    ],
    SpecialStockType.damageLoss: [
      'ปูนถุงแตกแข็งตัว',
      'สีหก/กระป๋องบุบรั่ว',
      'กระเบื้องแตกหัก',
      'ท่อ PVC หัก/บุบ',
      'สนิมขึ้น/เปียกชื้น',
      'หมดอายุการใช้งาน',
    ],
    SpecialStockType.claimPending: [
      'มอเตอร์ไหม้/มีควัน',
      'เปิดไม่ติด/ไฟไม่เข้า',
      'สวิตช์ค้าง/ปุ่มหลุด',
      'น้ำรั่วซึม/แรงดันตก',
      'ชำรุดตั้งแต่เปิดกล่อง',
      'ใบพัดแตกหักในประกัน',
    ],
  };

  @override
  void initState() {
    super.initState();
    _loadSuppliers();
    _loadClaims();
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _reasonCtrl.dispose();
    _serialCtrl.dispose();
    _boardSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSuppliers() async {
    try {
      final list = await _supplierRepo.getAllSuppliers();
      if (mounted) setState(() => _suppliers = list);
    } catch (_) {}
  }

  Future<void> _loadClaims() async {
    setState(() => _isLoadingClaims = true);
    try {
      final rows = await _stockRepo.getStockClaims(
        status: _selectedStatusFilter == 'ALL' ? null : _selectedStatusFilter,
        search: _boardSearchCtrl.text.trim().isEmpty
            ? null
            : _boardSearchCtrl.text.trim(),
      );
      if (mounted) {
        setState(() {
          _claims = rows.map((r) => StockClaim.fromMap(r)).toList();
        });
      }
    } catch (e) {
      debugPrint('Error loading claims: $e');
    }
    if (mounted) setState(() => _isLoadingClaims = false);
  }

  // --- Handlers ---
  Future<void> _selectProduct() async {
    final product = await showDialog<Product>(
      context: context,
      builder: (_) => ProductSelectionDialog(repo: _productRepo),
    );
    if (product != null) {
      setState(() {
        _selectedProduct = product;
        _qtyCtrl.text = '1';
      });
    }
  }

  Future<void> _pickImageFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
      );
      if (result != null && result.files.isNotEmpty) {
        final path = result.files.first.path;
        if (path != null) {
          final bytes = await File(path).readAsBytes();
          setState(() {
            _attachedImageBytes = bytes;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'ไม่สามารถเลือกรูปได้: $e',
          type: 'error',
        );
      }
    }
  }

  Future<void> _pasteImageFromClipboard() async {
    try {
      final imageBytes = await Pasteboard.image;
      if (imageBytes != null && imageBytes.isNotEmpty) {
        setState(() {
          _attachedImageBytes = imageBytes;
        });
        SystemSound.play(SystemSoundType.click);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('📋 แปะรูปจากคลิปบอร์ดสำเร็จ!'),
              duration: Duration(seconds: 2),
              backgroundColor: Colors.teal,
            ),
          );
        }
      } else {
        if (mounted) {
          AlertService.show(
            context: context,
            message: 'ไม่พบรูปภาพในคลิปบอร์ด (ลองกด Copy รูปภาพจาก LINE หรือ Browser ก่อนครับ)',
            type: 'info',
          );
        }
      }
    } catch (e) {
      debugPrint('Pasteboard error: $e');
    }
  }

  Future<void> _submitForm() async {
    if (_isSubmitting) return;

    if (_selectedProduct == null) {
      AlertService.show(
        context: context,
        message: 'กรุณาเลือกสินค้าก่อนทำรายการ',
        type: 'warning',
      );
      return;
    }

    final double qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    if (qty <= 0) {
      AlertService.show(
        context: context,
        message: 'กรุณาระบุจำนวนสินค้าที่ถูกต้อง (มากกว่า 0)',
        type: 'warning',
      );
      return;
    }

    final reason = _reasonCtrl.text.trim();
    if (reason.isEmpty) {
      AlertService.show(
        context: context,
        message: 'กรุณาระบุเหตุผลหรือสาเหตุ',
        type: 'warning',
      );
      return;
    }

    final auth = ref.read(authProvider);
    final user = auth.currentUser;

    setState(() => _isSubmitting = true);

    try {
      String? uploadedUrl;
      // ถ้ามีรูปที่แนบมา ให้บันทึก/อัปโหลด
      if (_attachedImageBytes != null) {
        try {
          final tempDir = Directory.systemTemp;
          final tempFile = File(
              '${tempDir.path}/claim_${DateTime.now().millisecondsSinceEpoch}.jpg');
          await tempFile.writeAsBytes(_attachedImageBytes!);
          uploadedUrl = await ApiService()
              .uploadProductImage(_selectedProduct!.id, tempFile);
        } catch (_) {}
      }

      final result = await _stockRepo.recordSpecialStockOut(
        productId: _selectedProduct!.id,
        quantity: qty,
        typeCode: _selectedType.code,
        reason: reason,
        userId: user?.id,
        userName: user?.displayName ?? 'แคชเชียร์',
        serialNumber: _selectedType == SpecialStockType.claimPending
            ? _serialCtrl.text.trim()
            : null,
        supplierId: _selectedType == SpecialStockType.claimPending
            ? _selectedSupplier?.id
            : null,
        supplierName: _selectedType == SpecialStockType.claimPending
            ? _selectedSupplier?.name
            : null,
        imageUrl: uploadedUrl,
      );

      if (result['success'] == true) {
        final claimNo = result['claimNo']?.toString();
        final claimId = result['claimId'] as int?;

        if (mounted) {
          AlertService.show(
            context: context,
            message: 'บันทึกสำเร็จ: ${_selectedType.label} ($qty ${_selectedProduct!.unit})',
            type: 'success',
          );
        }

        // รีเฟรชกระดานเคลม
        _loadClaims();

        // ถามพิมพ์สลิป/สติกเกอร์
        if (mounted) {
          _promptPrint(
            type: _selectedType,
            productName: _selectedProduct!.name,
            quantity: qty,
            unit: _selectedProduct!.unit,
            reason: reason,
            claimNo: claimNo,
            claimId: claimId,
            staffName: user?.displayName ?? 'แคชเชียร์',
          );
        }

        // ล้างฟอร์ม
        setState(() {
          _selectedProduct = null;
          _qtyCtrl.text = '1';
          _reasonCtrl.clear();
          _serialCtrl.clear();
          _selectedSupplier = null;
          _attachedImageBytes = null;
        });
      } else {
        if (mounted) {
          AlertService.show(
            context: context,
            message: result['error']?.toString() ?? 'บันทึกไม่สำเร็จ',
            type: 'error',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'เกิดข้อผิดพลาด: $e',
          type: 'error',
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _promptPrint({
    required SpecialStockType type,
    required String productName,
    required double quantity,
    required String unit,
    required String reason,
    String? claimNo,
    int? claimId,
    required String staffName,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.print_rounded, color: type.color),
            const SizedBox(width: 8),
            const Text('พิมพ์เอกสารหลักฐาน'),
          ],
        ),
        content: Text(
          claimNo != null
              ? 'ต้องการพิมพ์ใบรับเคลม / สติกเกอร์แปะตัวเครื่อง ($claimNo) เลยหรือไม่?'
              : 'ต้องการพิมพ์ใบตัดสต็อกพิเศษเก็บเป็นหลักฐานหรือไม่?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ไม่พิมพ์'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.print),
            label: const Text('พิมพ์เอกสาร (80mm)'),
            style: ElevatedButton.styleFrom(
              backgroundColor: type.color,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await _executePrint(
                type: type,
                productName: productName,
                quantity: quantity,
                unit: unit,
                reason: reason,
                claimNo: claimNo,
                staffName: staffName,
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _executePrint({
    required SpecialStockType type,
    required String productName,
    required double quantity,
    required String unit,
    required String reason,
    String? claimNo,
    required String staffName,
  }) async {
    try {
      Uint8List bytes;
      if (type == SpecialStockType.claimPending && claimNo != null) {
        final mockClaim = StockClaim(
          id: 0,
          claimNo: claimNo,
          productId: 0,
          productName: productName,
          quantity: quantity,
          unit: unit,
          serialNumber: _serialCtrl.text.trim(),
          supplierName: _selectedSupplier?.name,
          reason: reason,
          status: StockClaimStatus.pending,
          createdByName: staffName,
          createdAt: DateTime.now(),
        );
        bytes = await ClaimSlipPdf.generateClaimSlip(
          claim: mockClaim,
          pageFormat: PdfPageFormat.roll80,
          cashierName: staffName,
        );
      } else {
        bytes = await ClaimSlipPdf.generateWriteOffSlip(
          title: type.label,
          productName: productName,
          quantity: quantity,
          unit: unit,
          reason: reason,
          staffName: staffName,
          pageFormat: PdfPageFormat.roll80,
        );
      }

      await PrintCoreService.printDocument(
        bytes: bytes,
        docName: claimNo ?? 'WriteOffSlip',
        format: PdfPageFormat.roll80,
      );
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'พิมพ์เอกสารไม่สำเร็จ: $e',
          type: 'warning',
        );
      }
    }
  }

  // --- Board Actions ---
  Future<void> _updateClaimStatus(StockClaim claim, String newStatus) async {
    final ok = await _stockRepo.updateClaimStatus(
      claimId: claim.id,
      status: newStatus,
    );
    if (ok) {
      _loadClaims();
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'อัปเดตสถานะสำเร็จ: ${StockClaimStatus.fromCode(newStatus).label}',
          type: 'success',
        );
      }
    }
  }

  void _showResolveClaimDialog(StockClaim claim) {
    String resolution = 'RESOLVED_REPLACED';
    final noteCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.fact_check_rounded, color: Colors.green),
                const SizedBox(width: 8),
                Text('ปิดงานเคลม: ${claim.claimNo}'),
              ],
            ),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('สินค้า: ${claim.productName} (${claim.quantity.toStringAsFixed(0)} ${claim.unit})',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 16),
                  const Text('เลือกผลการเคลม:',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  _buildResolutionOption(
                    title: '🟢 ได้ของใหม่มาเปลี่ยน (รับสต็อกกลับเข้าคลังอัตโนมัติ)',
                    subtitle: 'ระบบจะบวกยอดสต็อกกลับเข้า shelf ให้ทันที',
                    value: 'RESOLVED_REPLACED',
                    groupValue: resolution,
                    activeColor: Colors.green,
                    onTap: () => setModalState(() => resolution = 'RESOLVED_REPLACED'),
                  ),
                  const SizedBox(height: 8),
                  _buildResolutionOption(
                    title: '🔵 ได้ใบลดหนี้ / คืนเป็นเงิน (สต็อกไม่ขยับ)',
                    subtitle: 'ซัพพลายเออร์คืนเงินหรือหักยอดหนี้ ไม่ได้รับสินค้ากลับ',
                    value: 'RESOLVED_REFUNDED',
                    groupValue: resolution,
                    activeColor: Colors.blue,
                    onTap: () => setModalState(() => resolution = 'RESOLVED_REFUNDED'),
                  ),
                  const SizedBox(height: 8),
                  _buildResolutionOption(
                    title: '🔴 เคลมไม่ได้ / โรงงานตีกลับ',
                    subtitle: 'สินค้าหมดประกัน หรือใช้งานผิดประเภท',
                    value: 'REJECTED',
                    groupValue: resolution,
                    activeColor: Colors.red,
                    onTap: () => setModalState(() => resolution = 'REJECTED'),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'บันทึกเพิ่มเติม (เลขใบลดหนี้, หมายเหตุ)',
                      border: OutlineInputBorder(),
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
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  final auth = ref.read(authProvider);
                  final user = auth.currentUser;

                  final res = await _stockRepo.resolveClaim(
                    claimId: claim.id,
                    resolutionType: resolution,
                    resolvedBy: user?.id,
                    resolvedByName: user?.displayName ?? 'แคชเชียร์',
                    resolvedNote: noteCtrl.text.trim(),
                  );

                  if (!mounted) return;
                  if (res['success'] == true) {
                    _loadClaims();
                    AlertService.show(
                      context: this.context,
                      message: 'ปิดงานเคลมสำเร็จเรียบร้อย',
                      type: 'success',
                    );
                  } else {
                    AlertService.show(
                      context: this.context,
                      message: res['error']?.toString() ?? 'ปิดงานเคลมไม่สำเร็จ',
                      type: 'error',
                    );
                  }
                },
                child: const Text('ยืนยันปิดเคสเคลม'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildResolutionOption({
    required String title,
    required String subtitle,
    required String value,
    required String groupValue,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    final isSelected = value == groupValue;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? activeColor.withValues(alpha: 0.08) : Colors.white,
          border: Border.all(
            color: isSelected ? activeColor : Colors.grey.shade300,
            width: isSelected ? 1.5 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(
              isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: isSelected ? activeColor : Colors.grey,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: isSelected ? activeColor : Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- Keyboard Shortcuts ---
  void _cycleStockType() {
    setState(() {
      if (_selectedType == SpecialStockType.useInternal) {
        _selectedType = SpecialStockType.damageLoss;
      } else if (_selectedType == SpecialStockType.damageLoss) {
        _selectedType = SpecialStockType.claimPending;
      } else {
        _selectedType = SpecialStockType.useInternal;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f2): _selectProduct,
        const SingleActivator(LogicalKeyboardKey.f3): _cycleStockType,
        const SingleActivator(LogicalKeyboardKey.f10): _submitForm,
        const SingleActivator(LogicalKeyboardKey.keyV, control: true):
            _pasteImageFromClipboard,
      },
      child: Focus(
        autofocus: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Left Pane: Form (420px)
            SizedBox(
              width: 440,
              child: _buildFormPane(),
            ),
            const VerticalDivider(width: 1, thickness: 1),
            // Right Pane: Board
            Expanded(
              child: _buildBoardPane(),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------
  // 📝 Left Pane: Form
  // ---------------------------------------------------------
  Widget _buildFormPane() {
    return Container(
      color: Colors.grey.shade50,
      padding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Category Segment
            Text(
              'เลือกหมวดการตัดสต็อก [F3]:',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade800,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<SpecialStockType>(
              segments: SpecialStockType.values.map((t) {
                return ButtonSegment<SpecialStockType>(
                  value: t,
                  icon: Icon(t.icon, size: 16),
                  label: Text(
                    t == SpecialStockType.useInternal
                        ? 'ใช้เอง'
                        : t == SpecialStockType.damageLoss
                            ? 'ชำรุด'
                            : 'รอเคลม',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                );
              }).toList(),
              selected: {_selectedType},
              onSelectionChanged: (set) {
                setState(() => _selectedType = set.first);
              },
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return _selectedType.color.withValues(alpha: 0.15);
                  }
                  return Colors.white;
                }),
                foregroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return _selectedType.color;
                  }
                  return Colors.grey.shade700;
                }),
              ),
            ),
            const SizedBox(height: 16),

            // Product Selector Card
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _selectedProduct != null
                      ? _selectedType.color
                      : Colors.grey.shade300,
                  width: _selectedProduct != null ? 1.5 : 1,
                ),
              ),
              child: _selectedProduct == null
                  ? Column(
                      children: [
                        Icon(Icons.qr_code_scanner_rounded,
                            size: 36, color: Colors.grey.shade400),
                        const SizedBox(height: 8),
                        const Text(
                          'ยังไม่ได้เลือกสินค้า',
                          style: TextStyle(color: Colors.grey, fontSize: 13),
                        ),
                        const SizedBox(height: 8),
                        CustomButton(
                          label: 'ค้นหาสินค้า / บาร์โค้ด [F2]',
                          icon: Icons.search,
                          onPressed: _selectProduct,
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: _selectedType.color.withValues(alpha: 0.1),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(Icons.inventory_2_rounded,
                                  color: _selectedType.color, size: 20),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _selectedProduct!.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (_selectedProduct!.barcode != null)
                                    Text(
                                      'บาร์โค้ด: ${_selectedProduct!.barcode}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey.shade600,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.edit, size: 18),
                              tooltip: 'เปลี่ยนสินค้า',
                              onPressed: _selectProduct,
                            ),
                          ],
                        ),
                        const Divider(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'สต็อกคงเหลือปัจจุบัน:',
                              style: TextStyle(
                                  fontSize: 12, color: Colors.grey.shade600),
                            ),
                            Text(
                              '${_selectedProduct!.stockQuantity.toStringAsFixed(0)} ${_selectedProduct!.unit}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.blueGrey,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 16),

            // Quantity Input
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qtyCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'จำนวนที่ตัดออก',
                      suffixText: _selectedProduct?.unit ?? 'หน่วย',
                      border: const OutlineInputBorder(),
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  icon: const Icon(Icons.remove),
                  onPressed: () {
                    final cur = double.tryParse(_qtyCtrl.text) ?? 1.0;
                    if (cur > 1) _qtyCtrl.text = (cur - 1).toStringAsFixed(0);
                  },
                ),
                IconButton.filledTonal(
                  icon: const Icon(Icons.add),
                  onPressed: () {
                    final cur = double.tryParse(_qtyCtrl.text) ?? 1.0;
                    _qtyCtrl.text = (cur + 1).toStringAsFixed(0);
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Quick Chips
            Text(
              'เหตุผลด่วน (แตะเลือก):',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: (_quickChips[_selectedType] ?? []).map((chip) {
                return ActionChip(
                  label: Text(chip, style: const TextStyle(fontSize: 11)),
                  backgroundColor: Colors.white,
                  side: BorderSide(color: Colors.grey.shade300),
                  onPressed: () => setState(() => _reasonCtrl.text = chip),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),

            // Reason Input
            TextField(
              controller: _reasonCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'สาเหตุ / จุดนำไปใช้งาน / อาการชำรุด *',
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
            const SizedBox(height: 14),

            // Conditional Inputs for CLAIM_PENDING
            if (_selectedType == SpecialStockType.claimPending) ...[
              TextField(
                controller: _serialCtrl,
                decoration: const InputDecoration(
                  labelText: 'Serial Number / หมายเลขเครื่อง (ถ้ามี)',
                  prefixIcon: Icon(Icons.tag_rounded),
                  border: OutlineInputBorder(),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<Supplier>(
                initialValue: _selectedSupplier,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'ซัพพลายเออร์ / ตัวแทนจำหน่าย',
                  prefixIcon: Icon(Icons.business_rounded),
                  border: OutlineInputBorder(),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
                items: _suppliers.map((s) {
                  return DropdownMenuItem<Supplier>(
                    value: s,
                    child: Text(s.name, overflow: TextOverflow.ellipsis),
                  );
                }).toList(),
                onChanged: (val) => setState(() => _selectedSupplier = val),
              ),
              const SizedBox(height: 14),
            ],

            // Image Attachment Box (With Pasteboard Ctrl+V support)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'รูปถ่ายสภาพสินค้า / หลักฐาน:',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      if (_attachedImageBytes != null)
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                          tooltip: 'ลบรูป',
                          onPressed: () => setState(() {
                            _attachedImageBytes = null;
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_attachedImageBytes != null)
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          _attachedImageBytes!,
                          height: 120,
                          fit: BoxFit.cover,
                        ),
                      ),
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.paste_rounded, size: 16),
                            label: const Text('วางรูป [Ctrl+V]', style: TextStyle(fontSize: 11)),
                            onPressed: _pasteImageFromClipboard,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.folder_open, size: 16),
                            label: const Text('เลือกไฟล์', style: TextStyle(fontSize: 11)),
                            onPressed: _pickImageFile,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Submit Button
            ElevatedButton.icon(
              icon: _isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.check_circle_outline),
              label: Text(
                _isSubmitting
                    ? 'กำลังบันทึก...'
                    : 'ยืนยันตัดสต็อก ${_selectedType.label} [F10]',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _selectedType.color,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: _isSubmitting ? null : _submitForm,
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------
  // 📋 Right Pane: Claims Board
  // ---------------------------------------------------------
  Widget _buildBoardPane() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Bar
          Row(
            children: [
              Icon(Icons.dashboard_customize_rounded,
                  color: Colors.indigo.shade700),
              const SizedBox(width: 8),
              const Text(
                'กระดานติดตามของรอเคลมโรงงาน (Claim Pipeline)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'รีเฟรชข้อมูล',
                onPressed: _loadClaims,
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Filters Row
          Row(
            children: [
              // Search Input
              Expanded(
                child: TextField(
                  controller: _boardSearchCtrl,
                  decoration: InputDecoration(
                    hintText: 'ค้นหาเลขที่เคลม, สินค้า, S/N, ซัพพลายเออร์...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _boardSearchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 16),
                            onPressed: () {
                              _boardSearchCtrl.clear();
                              _loadClaims();
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onSubmitted: (_) => _loadClaims(),
                ),
              ),
              const SizedBox(width: 12),
              // Status Filter Chips
              Wrap(
                spacing: 6,
                children: [
                  _buildFilterChip('ทั้งหมด', 'ALL'),
                  _buildFilterChip('🟡 รอส่งโรงงาน', 'PENDING'),
                  _buildFilterChip('🔵 ส่งโรงงานแล้ว', 'SENT_SUPPLIER'),
                  _buildFilterChip('🟢 เคลมสำเร็จ', 'RESOLVED_REPLACED'),
                  _buildFilterChip('🔴 เคลมไม่ได้', 'REJECTED'),
                ],
              ),
            ],
          ),
          const Divider(height: 24),

          // Claims Content
          Expanded(
            child: _isLoadingClaims
                ? const Center(child: CircularProgressIndicator())
                : _claims.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.inventory_rounded,
                                size: 54, color: Colors.grey.shade300),
                            const SizedBox(height: 12),
                            Text(
                              'ไม่มีรายการของรอเคลมในสถานะนี้',
                              style: TextStyle(
                                  color: Colors.grey.shade500, fontSize: 14),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        itemCount: _claims.length,
                        itemBuilder: (context, index) {
                          final claim = _claims[index];
                          return _buildClaimCard(claim);
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, String statusCode) {
    final isSelected = _selectedStatusFilter == statusCode;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      selected: isSelected,
      onSelected: (val) {
        if (val) {
          setState(() => _selectedStatusFilter = statusCode);
          _loadClaims();
        }
      },
    );
  }

  Widget _buildClaimCard(StockClaim claim) {
    return Card(
      elevation: 1.5,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: claim.isOverdue ? Colors.red.shade400 : Colors.grey.shade200,
          width: claim.isOverdue ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Claim No & Status Badge & SLA
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    claim.claimNo,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: Colors.indigo.shade800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: claim.status.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Icon(claim.status.icon,
                          size: 14, color: claim.status.color),
                      const SizedBox(width: 4),
                      Text(
                        claim.status.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: claim.status.color,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                // SLA Tag
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: claim.slaColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: claim.slaColor.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.schedule_rounded,
                          size: 13, color: claim.slaColor),
                      const SizedBox(width: 4),
                      Text(
                        '⏱️ ${claim.slaLabel} ${claim.isOverdue ? "(ตามเซลส์ด่วน!)" : ""}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: claim.slaColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Product Details
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        claim.productName,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'จำนวน: ${claim.quantity.toStringAsFixed(0)} ${claim.unit}'
                        '${claim.serialNumber != null && claim.serialNumber!.isNotEmpty ? " | S/N: ${claim.serialNumber}" : ""}'
                        '${claim.supplierName != null && claim.supplierName!.isNotEmpty ? " | ซัพพลายเออร์: ${claim.supplierName}" : ""}',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'สาเหตุ: ${claim.reason}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.blueGrey,
                        ),
                      ),
                    ],
                  ),
                ),
                // Actions Toolbar
                Row(
                  children: [
                    // พิมพ์สลิป
                    IconButton(
                      icon: const Icon(Icons.print_outlined, size: 20),
                      tooltip: 'พิมพ์ใบเคลม / สติกเกอร์',
                      onPressed: () {
                        _executePrint(
                          type: SpecialStockType.claimPending,
                          productName: claim.productName,
                          quantity: claim.quantity,
                          unit: claim.unit,
                          reason: claim.reason,
                          claimNo: claim.claimNo,
                          staffName: claim.createdByName ?? 'แคชเชียร์',
                        );
                      },
                    ),
                    // ปุ่มเปลี่ยนสถานะเป็นส่งโรงงาน
                    if (claim.status == StockClaimStatus.pending)
                      ElevatedButton.icon(
                        icon: const Icon(Icons.local_shipping_rounded, size: 14),
                        label: const Text('ส่งโรงงานแล้ว', style: TextStyle(fontSize: 11)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue.shade700,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                        onPressed: () => _updateClaimStatus(claim, 'SENT_SUPPLIER'),
                      ),
                    // ปุ่มปิดงานเคลม
                    if (claim.status == StockClaimStatus.pending ||
                        claim.status == StockClaimStatus.sentSupplier) ...[
                      const SizedBox(width: 6),
                      ElevatedButton.icon(
                        icon: const Icon(Icons.check_circle_rounded, size: 14),
                        label: const Text('ปิดงานเคลม', style: TextStyle(fontSize: 11)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green.shade700,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                        onPressed: () => _showResolveClaimDialog(claim),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
