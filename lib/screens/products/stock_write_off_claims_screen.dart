import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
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
import '../../widgets/common/slip_attachment_widget.dart';
import 'product_selection_dialog.dart';
part 'stock_claims_actions_part.dart';
part 'stock_claims_panes_part.dart';
part 'stock_claims_history_part.dart';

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
  bool _hasExtraExpense = false;
  final TextEditingController _expenseAmountCtrl = TextEditingController();
  final TextEditingController _expenseNoteCtrl = TextEditingController();

  Supplier? _selectedSupplier;
  List<Supplier> _suppliers = [];

  Uint8List? _attachedImageBytes;
  bool _isSubmitting = false;

  // --- Board & History State ---
  int _rightTabIndex = 0; // 0 = กระดานรอเคลม, 1 = ประวัติตัดสต็อกทั้งหมด
  List<StockClaim> _claims = [];
  bool _isLoadingClaims = false;
  String _selectedStatusFilter = 'ALL';
  final TextEditingController _boardSearchCtrl = TextEditingController();

  List<Map<String, dynamic>> _historyRows = [];
  bool _isLoadingHistory = false;
  String _historyTypeFilter = 'ALL';
  bool _onlyWithExpenseFilter = false;
  final TextEditingController _historySearchCtrl = TextEditingController();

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
    _loadHistory();
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _reasonCtrl.dispose();
    _serialCtrl.dispose();
    _expenseAmountCtrl.dispose();
    _expenseNoteCtrl.dispose();
    _boardSearchCtrl.dispose();
    _historySearchCtrl.dispose();
    super.dispose();
  }

  void _applyState(VoidCallback fn) { if (mounted) setState(fn); }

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

}
