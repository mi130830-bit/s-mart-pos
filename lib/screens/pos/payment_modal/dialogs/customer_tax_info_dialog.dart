import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../models/customer.dart';
import '../../../../services/tax_invoice_service.dart';
import '../../../../repositories/customer_repository.dart';

class CustomerTaxInfoDialog extends StatefulWidget {
  final Customer? customer;

  const CustomerTaxInfoDialog({super.key, this.customer});

  static Future<Customer?> show(BuildContext context, {Customer? customer}) {
    return showDialog<Customer>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CustomerTaxInfoDialog(customer: customer),
    );
  }

  @override
  State<CustomerTaxInfoDialog> createState() => _CustomerTaxInfoDialogState();
}

class _CustomerTaxInfoDialogState extends State<CustomerTaxInfoDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _taxIdController;
  late TextEditingController _addressController;
  late TextEditingController _branchController;
  late TextEditingController _phoneController;

  bool _isHeadOffice = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.customer;
    final initialName = (c != null && c.id != 0 && c.firstName != 'ลูกค้าทั่วไป (สด)')
        ? (c.name.isNotEmpty ? c.name : '${c.firstName} ${c.lastName ?? ""}'.trim())
        : '';

    _nameController = TextEditingController(text: initialName);
    _taxIdController = TextEditingController(text: c?.taxId ?? c?.nationalId ?? '');
    _addressController = TextEditingController(text: c?.address ?? '');
    _branchController = TextEditingController(text: 'สำนักงานใหญ่');
    _phoneController = TextEditingController(text: c?.phone ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _taxIdController.dispose();
    _addressController.dispose();
    _branchController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  bool _isValid13Digits(String val) {
    final clean = val.replaceAll(RegExp(r'\D'), '');
    return clean.length == 13;
  }

  Future<void> _handleSave() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);
    try {
      final name = _nameController.text.trim();
      final taxId = _taxIdController.text.replaceAll(RegExp(r'\D'), '').trim();
      final address = _addressController.text.trim();
      final phone = _phoneController.text.trim();
      final branch = _isHeadOffice
          ? 'สำนักงานใหญ่'
          : 'สาขาที่ ${_branchController.text.trim()}';

      Customer updatedCustomer;

      if (widget.customer != null && widget.customer!.id > 0) {
        // อัปเดตลูกค้าเดิมในฐานข้อมูล
        await TaxInvoiceService().updateCustomerTaxInfo(
          customerId: widget.customer!.id,
          name: name,
          taxId: taxId,
          address: address,
          phone: phone.isNotEmpty ? phone : null,
        );

        updatedCustomer = widget.customer!.copyWith(
          firstName: name,
          lastName: '',
          taxId: taxId,
          nationalId: taxId,
          address: address,
          phone: phone.isNotEmpty ? phone : widget.customer!.phone,
          branch: branch,
        );
      } else {
        // ลูกค้าใหม่ หรือลูกค้าทั่วไป -> สร้างลูกค้าใหม่ในระบบฐานข้อมูลเพื่อให้มี ID ถาวร
        try {
          final newCust = Customer(
            id: 0,
            memberCode: 'TAX-${DateTime.now().millisecondsSinceEpoch % 10000}',
            firstName: name,
            phone: phone.isNotEmpty ? phone : null,
            taxId: taxId,
            nationalId: taxId,
            address: address,
            currentPoints: 0,
            branch: branch,
          );
          final newId = await CustomerRepository().saveCustomer(newCust);
          updatedCustomer = newCust.copyWith(id: newId);
        } catch (_) {
          // Fallback ในหน่วยความจำหากสร้างในฐานข้อมูลไม่สำเร็จ
          updatedCustomer = Customer(
            id: 999999,
            memberCode: 'TAX-${DateTime.now().millisecondsSinceEpoch % 10000}',
            firstName: name,
            taxId: taxId,
            nationalId: taxId,
            address: address,
            phone: phone,
            currentPoints: 0,
            branch: branch,
          );
        }
      }

      if (mounted) {
        Navigator.of(context).pop(updatedCustomer);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('เกิดข้อผิดพลาดในการบันทึก: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Row(
        children: [
          Icon(Icons.business, color: Colors.blue, size: 28),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'ข้อมูลผู้ซื้อสำหรับออกใบกำกับภาษีเต็มรูป',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ข้อมูลนี้จะถูกพิมพ์ลงบนใบกำกับภาษีเต็มรูป และบันทึกเข้าประวัติลูกค้าอัตโนมัติ',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 14),

                // 1. ชื่อผู้ซื้อ / นิติบุคคล
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'ชื่อผู้ซื้อ / บริษัท / หจก. *',
                    hintText: 'เช่น บริษัท สมชายก่อสร้าง จำกัด หรือ นายสมศักดิ์ รักดี',
                    prefixIcon: Icon(Icons.person),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'กรุณาระบุชื่อผู้ซื้อหรือบริษัท';
                    }
                    if (v.trim() == 'ลูกค้าทั่วไป (สด)' || v.trim() == 'ลูกค้าทั่วไป') {
                      return 'ใบกำกับภาษีเต็มรูปต้องระบุชื่อผู้ซื้อจริง';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // 2. เลขประจำตัวผู้เสียภาษี 13 หลัก
                TextFormField(
                  controller: _taxIdController,
                  keyboardType: TextInputType.number,
                  maxLength: 13,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'เลขประจำตัวผู้เสียภาษี 13 หลัก *',
                    hintText: 'เลขประจำตัวผู้เสียภาษี หรือ เลขบัตรประชาชน',
                    prefixIcon: const Icon(Icons.badge),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: _isValid13Digits(_taxIdController.text)
                        ? const Icon(Icons.check_circle, color: Colors.green)
                        : null,
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (v) {
                    final clean = (v ?? '').replaceAll(RegExp(r'\D'), '');
                    if (clean.isEmpty) {
                      return 'กรุณากรอกเลขประจำตัวผู้เสียภาษี 13 หลัก';
                    }
                    if (clean.length != 13) {
                      return 'เลขประจำตัวผู้เสียภาษีต้องครบ 13 หลักพอดี (ปัจจุบันมี ${clean.length} หลัก)';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 6),

                // 3. สาขา
                Row(
                  children: [
                    const Text('สาขา:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('สำนักงานใหญ่'),
                      selected: _isHeadOffice,
                      onSelected: (sel) {
                        setState(() {
                          _isHeadOffice = true;
                          _branchController.text = 'สำนักงานใหญ่';
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('สาขาที่...'),
                      selected: !_isHeadOffice,
                      onSelected: (sel) {
                        setState(() {
                          _isHeadOffice = false;
                          if (_branchController.text == 'สำนักงานใหญ่') {
                            _branchController.text = 'สาขาที่ 1';
                          }
                        });
                      },
                    ),
                    if (!_isHeadOffice) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          controller: _branchController,
                          decoration: const InputDecoration(
                            hintText: 'เช่น สาขาที่ 00001',
                            border: OutlineInputBorder(),
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),

                // 4. ที่อยู่ผู้ซื้อ
                TextFormField(
                  controller: _addressController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'ที่อยู่ตามทะเบียนภาษี *',
                    hintText: 'เลขที่ อาคาร หมู่ ถนน ตำบล อำเภอ จังหวัด รหัสไปรษณีย์',
                    prefixIcon: Icon(Icons.location_on),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'กรุณาระบุที่อยู่ผู้ซื้อตามประมวลรัษฎากร ม.86/4';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // 5. เบอร์โทรศัพท์
                TextFormField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'เบอร์โทรศัพท์ (ถ้ามี)',
                    prefixIcon: Icon(Icons.phone),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(null),
          child: const Text('ยกเลิก'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.blue.shade700,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          ),
          onPressed: _isSaving ? null : _handleSave,
          icon: _isSaving
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.check),
          label: const Text('บันทึกและใช้ข้อมูลนี้'),
        ),
      ],
    );
  }
}
