import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/supplier.dart';
import '../../repositories/supplier_repository.dart';
import '../../widgets/common/custom_text_field.dart';
import '../../widgets/common/custom_buttons.dart';
import '../../services/alert_service.dart';

class SupplierFormDialog extends StatefulWidget {
  final Supplier? supplier;

  const SupplierFormDialog({super.key, this.supplier});

  @override
  State<SupplierFormDialog> createState() => _SupplierFormDialogState();
}

class _SupplierFormDialogState extends State<SupplierFormDialog> {
  late TextEditingController _nameCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _addrCtrl;
  late TextEditingController _saleNameCtrl;
  late TextEditingController _saleLineIdCtrl;
  // ✅ [TAX-PHASE1] ข้อมูลภาษีซัพพลายเออร์
  late TextEditingController _taxIdCtrl;
  late TextEditingController _taxBranchCtrl;
  final SupplierRepository _repo = SupplierRepository();

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.supplier?.name ?? '');
    _phoneCtrl = TextEditingController(text: widget.supplier?.phone ?? '');
    _addrCtrl = TextEditingController(text: widget.supplier?.address ?? '');
    _saleNameCtrl =
        TextEditingController(text: widget.supplier?.saleName ?? '');
    _saleLineIdCtrl =
        TextEditingController(text: widget.supplier?.saleLineId ?? '');
    _taxIdCtrl = TextEditingController(text: widget.supplier?.taxId ?? '');
    _taxBranchCtrl = TextEditingController(
        text: widget.supplier?.taxBranch ?? 'สำนักงานใหญ่');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addrCtrl.dispose();
    _saleNameCtrl.dispose();
    _saleLineIdCtrl.dispose();
    _taxIdCtrl.dispose();
    _taxBranchCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_nameCtrl.text.isEmpty) {
      AlertService.show(
        context: context,
        message: 'กรุณากรอกชื่อผู้ขาย',
        type: 'warning',
      );
      return;
    }

    // ✅ ตรวจสอบเลข taxId ถ้ากรอกมา ต้องเป็น 13 หลักเท่านั้น
    final taxIdRaw = _taxIdCtrl.text.trim().replaceAll('-', '');
    if (taxIdRaw.isNotEmpty && taxIdRaw.length != 13) {
      AlertService.show(
        context: context,
        message: 'เลขประจำตัวผู้เสียภาษีต้องมี 13 หลัก (ปัจจุบัน ${taxIdRaw.length} หลัก)',
        type: 'warning',
      );
      return;
    }

    // Ensure columns exist (lazy migration)
    await _repo.ensureTaxColumns();

    final sup = Supplier(
      id: widget.supplier?.id ?? 0,
      name: _nameCtrl.text.trim(),
      phone: _phoneCtrl.text.trim(),
      address: _addrCtrl.text.trim(),
      saleName: _saleNameCtrl.text.trim(),
      saleLineId: _saleLineIdCtrl.text.trim(),
      taxId: taxIdRaw.isEmpty ? null : taxIdRaw,
      taxBranch: _taxBranchCtrl.text.trim().isEmpty
          ? null
          : _taxBranchCtrl.text.trim(),
    );

    final newSupplier = await _repo.saveSupplier(sup);
    if (mounted) {
      if (newSupplier != null) {
        Navigator.pop(context, newSupplier);
      } else {
        AlertService.show(
          context: context,
          message: 'บันทึกไม่สำเร็จ',
          type: 'error',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.supplier == null ? 'เพิ่มผู้ขาย' : 'แก้ไขผู้ขาย'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CustomTextField(
                controller: _nameCtrl,
                label: 'ชื่อ *',
                autofocus: true,
              ),
              const SizedBox(height: 8),
              CustomTextField(
                controller: _phoneCtrl,
                label: 'โทรศัพท์',
              ),
              const SizedBox(height: 8),
              CustomTextField(
                controller: _addrCtrl,
                label: 'ที่อยู่',
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: CustomTextField(
                      controller: _saleNameCtrl,
                      label: 'ชื่อเซลล์',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: CustomTextField(
                      controller: _saleLineIdCtrl,
                      label: 'ไลน์ของเซล',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // ✅ [TAX-PHASE1] ส่วนข้อมูลภาษี — กรอกครั้งเดียว ใช้ตลอดในรายงานภาษีซื้อ
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  border: Border.all(color: Colors.blue.shade200),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.receipt_long,
                            size: 16, color: Colors.blue.shade700),
                        const SizedBox(width: 6),
                        Text(
                          'ข้อมูลภาษี (สำหรับรายงานภาษีซื้อ ม.87)',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.blue.shade700,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _taxIdCtrl,
                      decoration: const InputDecoration(
                        labelText: 'เลขประจำตัวผู้เสียภาษี 13 หลัก',
                        hintText: 'เช่น 0105556057562',
                        border: OutlineInputBorder(),
                        isDense: true,
                        prefixIcon: Icon(Icons.numbers, size: 18),
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(13),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _taxBranchCtrl,
                      decoration: const InputDecoration(
                        labelText: 'สาขา',
                        hintText: 'เช่น สำนักงานใหญ่ หรือ 00001',
                        border: OutlineInputBorder(),
                        isDense: true,
                        prefixIcon: Icon(Icons.business, size: 18),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        CustomButton(
          onPressed: () => Navigator.pop(context, null),
          label: 'ยกเลิก',
          type: ButtonType.secondary,
        ),
        CustomButton(
          onPressed: _save,
          label: 'บันทึก',
          type: ButtonType.primary,
        ),
      ],
    );
  }
}
