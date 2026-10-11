// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../models/customer.dart';
import '../../../models/customer_pallet_ledger_model.dart';
import '../../../repositories/pallet/pallet_repository.dart';
import '../../../services/system/hardware_service.dart';

class ReturnPalletDialog extends StatefulWidget {
  final Customer customer;
  final VoidCallback? onReturnCompleted;

  const ReturnPalletDialog({
    super.key,
    required this.customer,
    this.onReturnCompleted,
  });

  static Future<void> show(BuildContext context, {
    required Customer customer,
    VoidCallback? onReturnCompleted,
  }) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ReturnPalletDialog(
        customer: customer,
        onReturnCompleted: onReturnCompleted,
      ),
    );
  }

  @override
  State<ReturnPalletDialog> createState() => _ReturnPalletDialogState();
}

class _ReturnPalletDialogState extends State<ReturnPalletDialog> {
  final PalletRepository _palletRepo = PalletRepository();
  bool _isLoading = true;
  bool _isSaving = false;

  List<CustomerPalletBalance> _balances = [];
  List<CustomerPalletLedgerEntry> _history = [];

  // Return quantities
  PalletType _selectedType = PalletType.wooden;
  int _returnQty = 1;
  double _depositPerUnit = 200.0;
  String _refundMethod = 'CASH'; // 'CASH' or 'NOTE_ONLY'
  final TextEditingController _noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _depositPerUnit = _selectedType.defaultDeposit;
    _loadData();
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final balances = await _palletRepo.getCustomerPalletBalances(widget.customer.id);
    final history = await _palletRepo.getCustomerPalletHistory(widget.customer.id, limit: 5);
    if (!mounted) return;
    setState(() {
      _balances = balances;
      _history = history;
      _isLoading = false;

      // ถ้ามียอดค้างในประเภทไหน ให้ตั้งต้นประเภทนั้น
      if (_balances.isNotEmpty) {
        _selectedType = _balances.first.typeEnum;
        _depositPerUnit = _selectedType.defaultDeposit;
      }
    });
  }

  int get _currentBalanceForSelectedType {
    for (final b in _balances) {
      if (b.typeEnum == _selectedType) return b.balance;
    }
    return 0;
  }

  double get _totalRefundAmount => _returnQty * _depositPerUnit;

  Future<void> _submitReturn() async {
    if (_returnQty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('กรุณาระบุจำนวนที่รับคืนอย่างน้อย 1 ชิ้น')),
      );
      return;
    }

    setState(() => _isSaving = true);

    final success = await _palletRepo.recordPalletReturn(
      customerId: widget.customer.id,
      palletType: _selectedType.code,
      qtyIn: _returnQty,
      depositPerUnit: _depositPerUnit,
      note: _noteCtrl.text.trim().isEmpty ? 'รับคืนพาเลทหน้าร้าน' : _noteCtrl.text.trim(),
    );

    if (!mounted) return;
    setState(() => _isSaving = false);

    if (success) {
      // ถ้าเลือกจ่ายเงินสดคืน ให้เด้งลิ้นชักเก็บเงิน
      if (_refundMethod == 'CASH' && _totalRefundAmount > 0) {
        try {
          HardwareService().openDrawer();
        } catch (_) {}
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '✅ รับคืน ${_selectedType.label} $_returnQty อัน สำเร็จ!${_totalRefundAmount > 0 ? " (คืนเงิน ฿${NumberFormat("#,##0.00").format(_totalRefundAmount)})" : ""}',
          ),
          backgroundColor: Colors.green.shade700,
        ),
      );

      widget.onReturnCompleted?.call();
      Navigator.of(context).pop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('เกิดข้อผิดพลาดในการบันทึก กรุณาลองใหม่อีกครั้ง'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const Color amberBrown = Color(0xFFD97706);
    const Color amberBg = Color(0xFFFEF3C7);

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      actionsPadding: const EdgeInsets.all(16),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: amberBg, borderRadius: BorderRadius.circular(10)),
            child: const Icon(Icons.layers_rounded, color: amberBrown, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('รับคืนพาเลทไม้ & ถังมัดจำ', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                Text('ลูกค้า: ${widget.customer.name}',
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: _isLoading
            ? const SizedBox(
                height: 200,
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // สรุปยอดค้างปัจจุบัน
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: amberBg.withValues(alpha: 0.5),
                        border: Border.all(color: amberBrown.withValues(alpha: 0.5)),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.info_outline, color: amberBrown, size: 18),
                              SizedBox(width: 6),
                              Text('สถานะพาเลท/ถังค้างส่งปัจจุบัน:',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: amberBrown)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (_balances.isEmpty)
                            const Text('🎉 ลูกค้ารายนี้ไม่มียอดพาเลทค้างส่ง',
                                style: TextStyle(color: Colors.green, fontWeight: FontWeight.w600))
                          else
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: _balances.map((b) {
                                return Chip(
                                  backgroundColor: Colors.white,
                                  side: BorderSide(color: amberBrown.withValues(alpha: 0.4)),
                                  avatar: const Icon(Icons.layers, color: amberBrown, size: 16),
                                  label: Text(
                                    '${b.typeEnum.label}: ค้าง ${b.balance} อัน',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                  ),
                                );
                              }).toList(),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // เลือกประเภทพาเลท
                    const Text('ประเภทที่รับคืน:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<PalletType>(
                      value: _selectedType,
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      items: PalletType.values.map((type) {
                        return DropdownMenuItem(
                          value: type,
                          child: Text(type.label),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _selectedType = val;
                            _depositPerUnit = val.defaultDeposit;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 14),

                    // จำนวนที่รับคืน (Stepper)
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'จำนวนที่รับคืนรอบนี้: (ค้างอยู่ $_currentBalanceForSelectedType อัน)',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.remove_circle_outline),
                                    color: Colors.red.shade700,
                                    onPressed: _returnQty > 1 ? () => setState(() => _returnQty--) : null,
                                  ),
                                  Container(
                                    width: 70,
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      border: Border.all(color: Colors.grey.shade400),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '$_returnQty',
                                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.add_circle_outline),
                                    color: Colors.green.shade700,
                                    onPressed: () => setState(() => _returnQty++),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        // เงินมัดจำต่อชิ้น
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('มัดจำต่อชิ้น (฿):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              const SizedBox(height: 6),
                              TextFormField(
                                initialValue: _depositPerUnit.toStringAsFixed(0),
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  suffixText: '฿',
                                ),
                                onChanged: (val) {
                                  final num = double.tryParse(val) ?? 0.0;
                                  setState(() => _depositPerUnit = num);
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // ยอดเงินมัดจำรวม
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        border: Border.all(color: Colors.green.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('ยอดเงินมัดจำที่ต้องคืน:',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.green)),
                          Text(
                            '฿${NumberFormat('#,##0.00').format(_totalRefundAmount)}',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.green.shade800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // วิธีการคืนเงิน
                    const Text('วิธีการดำเนินการ:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    Row(
                      children: [
                        Expanded(
                          child: RadioListTile<String>(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('จ่ายเงินสดคืนทันที', style: TextStyle(fontSize: 13)),
                            value: 'CASH',
                            groupValue: _refundMethod,
                            onChanged: (v) => setState(() => _refundMethod = v ?? 'CASH'),
                          ),
                        ),
                        Expanded(
                          child: RadioListTile<String>(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('บันทึกยอดอย่างเดียว', style: TextStyle(fontSize: 13)),
                            value: 'NOTE_ONLY',
                            groupValue: _refundMethod,
                            onChanged: (v) => setState(() => _refundMethod = v ?? 'NOTE_ONLY'),
                          ),
                        ),
                      ],
                    ),

                    // หมายเหตุ
                    TextField(
                      controller: _noteCtrl,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: 'หมายเหตุเพิ่มเติม (ถ้ามี)',
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),

                    // ประวัติการคืนย้อนหลัง
                    if (_history.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text('ประวัติการเคลื่อนไหวล่าสุด (${_history.length} รายการ):',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey.shade700)),
                      const SizedBox(height: 6),
                      ..._history.map((h) {
                        final isOut = h.isOut;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2.0),
                          child: Row(
                            children: [
                              Icon(
                                isOut ? Icons.arrow_upward : Icons.arrow_downward,
                                size: 14,
                                color: isOut ? Colors.red : Colors.green,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '${DateFormat('dd/MM/yy HH:mm').format(h.createdAt)}: ${h.typeEnum.label} ${isOut ? "ส่งไป ${h.qtyOut}" : "คืนมา ${h.qtyIn}"} อัน',
                                style: const TextStyle(fontSize: 11),
                              ),
                              if (h.driverName != null)
                                Text(' (${h.driverName})', style: const TextStyle(fontSize: 11, color: Colors.blueGrey)),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          child: const Text('ยกเลิก'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: amberBrown,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          ),
          onPressed: _isSaving ? null : _submitReturn,
          icon: _isSaving
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.check_circle_outline, size: 18),
          label: Text(_isSaving ? 'กำลังบันทึก...' : 'ยืนยันรับคืนพาเลท'),
        ),
      ],
    );
  }
}
