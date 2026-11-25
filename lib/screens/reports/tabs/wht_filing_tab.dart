import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../../../models/hr/employee_profile.dart';
import '../../../models/shop_info.dart';
import '../../../models/supplier.dart';
import '../../../models/wht_record.dart';
import '../../../repositories/hr/employee_repository.dart';
import '../../../repositories/supplier_repository.dart';
import '../../../repositories/wht_record_repository.dart';
import '../../../services/alert_service.dart';
import '../../../services/pdf/wht_certificate_pdf.dart';
import '../../../services/shop_info_service.dart';

/// Tab 3 in TaxDocumentHubScreen: WHT Register, 50 Tawi PDF, and e-Filing Quick Copy.
class WhtFilingTab extends StatefulWidget {
  final int initialYear;
  final int initialMonth;
  final List<Map<String, dynamic>> taxExpensePlan;

  const WhtFilingTab({
    super.key,
    required this.initialYear,
    required this.initialMonth,
    this.taxExpensePlan = const [],
  });

  @override
  State<WhtFilingTab> createState() => _WhtFilingTabState();
}

class _WhtFilingTabState extends State<WhtFilingTab> {
  final WhtRecordRepository _repo = WhtRecordRepository();
  final SupplierRepository _supplierRepo = SupplierRepository();
  final EmployeeRepository _employeeRepo = EmployeeRepository();
  final _nf = NumberFormat('#,##0.00');

  late int _year;
  late int _month;
  String _formFilter = 'ALL'; // ALL, PND1, PND3, PND53
  bool _loading = false;
  List<WhtRecord> _records = [];
  ShopInfo _shopInfo = ShopInfo.empty();

  @override
  void initState() {
    super.initState();
    _year = widget.initialYear;
    _month = widget.initialMonth;
    _loadData();
  }

  @override
  void didUpdateWidget(covariant WhtFilingTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialYear != oldWidget.initialYear ||
        widget.initialMonth != oldWidget.initialMonth) {
      _year = widget.initialYear;
      _month = widget.initialMonth;
      _loadData();
    }
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    try {
      final shop = await ShopInfoService().getShopInfo();
      final list = await _repo.getByMonth(_year, _month);
      if (!mounted) return;
      setState(() {
        _shopInfo = shop;
        _records = list;
      });
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'โหลดข้อมูลหัก ณ ที่จ่ายไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<WhtRecord> get _filteredRecords {
    if (_formFilter == 'ALL') return _records;
    return _records.where((r) => r.formType == _formFilter).toList();
  }

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    AlertService.show(
      context: context,
      message: 'คัดลอก $label แล้ว: $value',
      type: 'success',
    );
  }

  Future<void> _importFromTaxPlan() async {
    if (widget.taxExpensePlan.isEmpty) {
      AlertService.show(
        context: context,
        message: 'ยังไม่มีรายการในแผนภาษี 3 หมวด (แท็บ 1)',
        type: 'warning',
      );
      return;
    }

    int added = 0;
    final remainingExisting = List<WhtRecord>.from(_records);
    for (final item in widget.taxExpensePlan) {
      final name = (item['payeeName'] ?? '').toString().trim();
      final gross = (item['grossAmount'] as num?)?.toDouble() ?? 0.0;
      final rate = (item['whtRate'] as num?)?.toDouble() ?? 0.0;
      if (name.isEmpty || gross <= 0) continue;

      final desc = (item['description'] ?? '').toString().trim();
      final expectedDesc = desc.isNotEmpty ? desc : name;

      // Match one-to-one against existing records using payee + gross + description
      // so distinct items with identical payee & gross (e.g. multiple 5,000 THB cars)
      // are all imported rather than skipped after the first match.
      int matchIdx = remainingExisting.indexWhere((r) =>
          r.payeeName.trim() == name &&
          (r.grossAmount - gross).abs() < 0.01 &&
          r.incomeDescription.trim() == expectedDesc);
      if (matchIdx == -1 && desc.isEmpty) {
        matchIdx = remainingExisting.indexWhere((r) =>
            r.payeeName.trim() == name &&
            (r.grossAmount - gross).abs() < 0.01);
      }
      if (matchIdx != -1) {
        remainingExisting.removeAt(matchIdx);
        continue;
      }

      final cat = (item['category'] ?? 'RENT').toString();
      final formType = cat == 'SALARY' ? 'PND1' : 'PND3';
      final incomeCode = cat == 'SALARY'
          ? '40_1'
          : (cat == 'RENT' ? '40_5_RENT' : '40_2');
      final taxId = (item['payeeIdCard'] ?? '').toString();
      final address = (item['payeeAddress'] ?? '').toString();
      final fixedWht = (item['fixedWhtAmount'] as num?)?.toDouble();
      final wht = (rate <= 0 && fixedWht != null && fixedWht >= 0)
          ? fixedWht
          : WhtRecord.computeWhtAmount(
              grossAmount: gross,
              whtRate: rate,
              payerCondition: 'WITHHOLD',
            );

      final rec = WhtRecord(
        docNo: '',
        formType: formType,
        paymentDate: DateTime(_year, _month, 25),
        payeeName: name,
        payeeTaxId: taxId,
        payeeAddress: address,
        incomeTypeCode: incomeCode,
        incomeDescription: desc.isNotEmpty ? desc : name,
        grossAmount: gross,
        whtRate: rate,
        whtAmount: wht,
        payerCondition: 'WITHHOLD',
        note: (item['note'] ?? '').toString(),
        sourceType: 'TAX_PLAN',
      );
      await _repo.save(rec);
      added++;
    }

    await _loadData();
    if (!mounted) return;
    AlertService.show(
      context: context,
      message: added > 0
          ? 'นำเข้าจากแผนภาษี 3 หมวดเพิ่ม $added รายการแล้ว'
          : 'รายการในแผนภาษีถูกนำเข้าไว้ครบแล้ว',
      type: added > 0 ? 'success' : 'success',
    );
  }

  Future<void> _openRecordDialog([WhtRecord? existing]) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _WhtRecordFormDialog(
        repo: _repo,
        supplierRepo: _supplierRepo,
        employeeRepo: _employeeRepo,
        year: _year,
        month: _month,
        existing: existing,
      ),
    );
    if (result == true) {
      await _loadData();
    }
  }

  Future<void> _deleteRecord(WhtRecord rec) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันการลบรายการ'),
        content: Text(
            'ต้องการลบรายการหัก ณ ที่จ่าย "${rec.payeeName}" (${rec.docNo}) ใช่หรือไม่?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ลบรายการ'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await _repo.delete(rec.id);
    await _loadData();
  }

  Future<void> _generate50TawiPdf(WhtRecord rec) async {
    final freshShop = await ShopInfoService().getShopInfo();
    final missing = rec.validateForCertificate(freshShop);

    if (missing.isNotEmpty) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 28),
              SizedBox(width: 8),
              Text('ข้อมูลยังไม่ครบสำหรับออกใบ 50 ทวิ'),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'กรุณาเติมข้อมูลที่ขาดต่อไปนี้ให้ครบก่อนสร้างไฟล์ PDF มาตรฐานกรมสรรพากร:',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                ...missing.map((m) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('• ',
                              style: TextStyle(
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold)),
                          Expanded(child: Text(m)),
                        ],
                      ),
                    )),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ปิด'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _openRecordDialog(rec);
              },
              icon: const Icon(Icons.edit),
              label: const Text('แก้ไขข้อมูลรายการนี้'),
            ),
          ],
        ),
      );
      return;
    }

    try {
      final seq = _records
              .where((r) => r.formType == rec.formType)
              .toList()
              .indexWhere((r) => r.id == rec.id) +
          1;
      final bytes = await WhtCertificatePdfGenerator().generate(
        record: rec,
        shopInfoOverride: freshShop,
        seqInForm: seq > 0 ? seq : 1,
      );
      if (!mounted) return;
      await Printing.layoutPdf(
        name: '50Tawi_${rec.docNo}_${rec.payeeName}.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (e) {
      if (!mounted) return;
      AlertService.show(
        context: context,
        message: 'สร้างไฟล์ PDF ไม่สำเร็จ: $e',
        type: 'error',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTopToolbar(),
          const SizedBox(height: 12),
          _buildFormSummaryRow(),
          const SizedBox(height: 12),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _filteredRecords.isEmpty
                    ? _buildEmptyState()
                    : ListView.separated(
                        itemCount: _filteredRecords.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) =>
                            _buildRecordCard(_filteredRecords[i]),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopToolbar() {
    final months = List.generate(12, (i) => i + 1);
    final years = [
      DateTime.now().year - 1,
      DateTime.now().year,
      DateTime.now().year + 1,
    ];

    return Wrap(
      spacing: 12,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DropdownButton<int>(
          value: _month,
          items: months
              .map((m) => DropdownMenuItem(
                    value: m,
                    child: Text('เดือน ${m.toString().padLeft(2, '0')}'),
                  ))
              .toList(),
          onChanged: (v) {
            if (v != null) {
              _month = v;
              _loadData();
            }
          },
        ),
        DropdownButton<int>(
          value: _year,
          items: years
              .map((y) => DropdownMenuItem(
                    value: y,
                    child: Text('ปี ${y + 543} ($y)'),
                  ))
              .toList(),
          onChanged: (v) {
            if (v != null) {
              _year = v;
              _loadData();
            }
          },
        ),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'ALL', label: Text('ทั้งหมด')),
            ButtonSegment(value: 'PND1', label: Text('ภ.ง.ด.1')),
            ButtonSegment(value: 'PND3', label: Text('ภ.ง.ด.3')),
            ButtonSegment(value: 'PND53', label: Text('ภ.ง.ด.53')),
          ],
          selected: {_formFilter},
          onSelectionChanged: (s) => setState(() => _formFilter = s.first),
        ),
        ElevatedButton.icon(
          onPressed: () => _openRecordDialog(),
          icon: const Icon(Icons.add),
          label: const Text('เพิ่มรายการหัก ณ ที่จ่าย'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.indigo,
            foregroundColor: Colors.white,
          ),
        ),
        OutlinedButton.icon(
          onPressed: _importFromTaxPlan,
          icon: const Icon(Icons.download_for_offline_outlined),
          label: const Text('ดึงจากแผนภาษี 3 หมวด'),
        ),
      ],
    );
  }

  Widget _buildFormSummaryRow() {
    return Row(
      children: [
        Expanded(
            child: _buildFormSummaryCard(
                'PND1', 'ภ.ง.ด.1 (เงินเดือน)', Colors.teal)),
        const SizedBox(width: 10),
        Expanded(
            child: _buildFormSummaryCard(
                'PND3', 'ภ.ง.ด.3 (บุคคลธรรมดา)', Colors.blue)),
        const SizedBox(width: 10),
        Expanded(
            child: _buildFormSummaryCard(
                'PND53', 'ภ.ง.ด.53 (นิติบุคคล)', Colors.deepPurple)),
      ],
    );
  }

  Widget _buildFormSummaryCard(String formType, String title, Color color) {
    final items = _records.where((r) => r.formType == formType).toList();
    final sumGross = items.fold<double>(0, (s, r) => s + r.grossAmount);
    final sumWht = items.fold<double>(0, (s, r) => s + r.whtAmount);

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: color.withValues(alpha: 0.3)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(title,
                    style: TextStyle(
                        fontWeight: FontWeight.bold, color: color)),
                Chip(
                  label: Text('${items.length} ราย'),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('เงินได้รวม: ฿${_nf.format(sumGross)}',
                    style: const TextStyle(fontSize: 13)),
                IconButton(
                  tooltip: 'คัดลอกยอดเงินได้รวม',
                  icon: const Icon(Icons.copy, size: 16),
                  onPressed: () =>
                      _copy('เงินได้รวม $title', sumGross.toStringAsFixed(2)),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('ภาษีนำส่ง: ฿${_nf.format(sumWht)}',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: color)),
                IconButton(
                  tooltip: 'คัดลอกยอดภาษีนำส่ง',
                  icon: const Icon(Icons.copy, size: 16),
                  onPressed: () =>
                      _copy('ภาษีนำส่ง $title', sumWht.toStringAsFixed(2)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecordCard(WhtRecord rec) {
    final missing = rec.validateForCertificate(_shopInfo);
    final payDateStr = DateFormat('dd/MM/yyyy').format(rec.paymentDate);

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: missing.isNotEmpty
              ? Colors.orange.shade300
              : Colors.grey.shade300,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${rec.formLabel} | ${rec.docNo}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.indigo.shade800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    rec.payeeName,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                Text('วันที่จ่าย: $payDateStr',
                    style: TextStyle(color: Colors.grey.shade700)),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: () => _generate50TawiPdf(rec),
                  icon: const Icon(Icons.picture_as_pdf, size: 18),
                  label: const Text('พิมพ์ 50 ทวิ'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor:
                        missing.isNotEmpty ? Colors.orange : Colors.green,
                    foregroundColor: Colors.white,
                  ),
                ),
                IconButton(
                  tooltip: 'แก้ไข',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _openRecordDialog(rec),
                ),
                IconButton(
                  tooltip: 'ลบ',
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                  onPressed: () => _deleteRecord(rec),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'เลขผู้เสียภาษี: ${rec.payeeTaxId.isEmpty ? "ยังไม่ระบุ" : rec.payeeTaxId}   |   '
              'รายการ: ${rec.incomeDescription}   |   '
              'ยอดจ่าย: ฿${_nf.format(rec.grossAmount)}   |   '
              'อัตรา ${(rec.whtRate * 100).toStringAsFixed(rec.whtRate * 100 % 1 == 0 ? 0 : 2)}%   |   '
              'ภาษีที่หัก: ฿${_nf.format(rec.whtAmount)} (${rec.conditionLabel})',
              style: const TextStyle(fontSize: 13.5),
            ),
            if (missing.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '⚠️ ข้อมูลขาดก่อนออก 50 ทวิ: ${missing.join(' / ')}',
                  style: TextStyle(
                      fontSize: 12.5,
                      color: Colors.orange.shade900,
                      fontWeight: FontWeight.w500),
                ),
              ),
            ],
            const SizedBox(height: 8),
            // e-Filing Quick Copy Chips
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _copyChip('Copy เลข 13 หลัก', rec.cleanPayeeTaxId),
                _copyChip('Copy ชื่อผู้รับ', rec.payeeName),
                _copyChip('Copy ที่อยู่', rec.payeeAddress),
                _copyChip('Copy ยอดเงินได้', rec.grossAmount.toStringAsFixed(2)),
                _copyChip('Copy ภาษีที่หัก', rec.whtAmount.toStringAsFixed(2)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _copyChip(String label, String value) {
    return ActionChip(
      avatar: const Icon(Icons.copy, size: 15),
      label: Text(label, style: const TextStyle(fontSize: 12)),
      onPressed: () {
        if (value.trim().isEmpty) {
          AlertService.show(
            context: context,
            message: 'ช่องนี้ยังไม่มีข้อมูลให้คัดลอก',
            type: 'warning',
          );
          return;
        }
        _copy(label, value.trim());
      },
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.receipt_long_outlined,
              size: 64, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          const Text(
            'ยังไม่มีรายการหัก ณ ที่จ่ายในเดือนนี้',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          const Text(
            'กด "+ เพิ่มรายการหัก ณ ที่จ่าย" หรือ "ดึงจากแผนภาษี 3 หมวด" เพื่อเริ่มต้น',
            style: TextStyle(color: Colors.grey),
          ),
        ],
      ),
    );
  }
}

class _WhtRecordFormDialog extends StatefulWidget {
  final WhtRecordRepository repo;
  final SupplierRepository supplierRepo;
  final EmployeeRepository employeeRepo;
  final int year;
  final int month;
  final WhtRecord? existing;

  const _WhtRecordFormDialog({
    required this.repo,
    required this.supplierRepo,
    required this.employeeRepo,
    required this.year,
    required this.month,
    this.existing,
  });

  @override
  State<_WhtRecordFormDialog> createState() => _WhtRecordFormDialogState();
}

class _WhtRecordFormDialogState extends State<_WhtRecordFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late String _formType;
  late String _incomeCode;
  late String _condition;
  late DateTime _paymentDate;

  late TextEditingController _nameCtrl;
  late TextEditingController _taxIdCtrl;
  late TextEditingController _addressCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _grossCtrl;
  late TextEditingController _ratePctCtrl;
  late TextEditingController _whtCtrl;
  late TextEditingController _noteCtrl;

  String _sourceType = 'MANUAL';
  int? _sourceId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _formType = e?.formType ?? 'PND53';
    _incomeCode = e?.incomeTypeCode ?? 'SERVICE_3';
    _condition = e?.payerCondition ?? 'WITHHOLD';
    _paymentDate = e?.paymentDate ?? DateTime(widget.year, widget.month, 25);
    _sourceType = e?.sourceType ?? 'MANUAL';
    _sourceId = e?.sourceId;

    _nameCtrl = TextEditingController(text: e?.payeeName ?? '');
    _taxIdCtrl = TextEditingController(text: e?.payeeTaxId ?? '');
    _addressCtrl = TextEditingController(text: e?.payeeAddress ?? '');
    _descCtrl = TextEditingController(
      text: e?.incomeDescription ??
          WhtIncomeOption.byCode(_incomeCode).label,
    );
    _grossCtrl = TextEditingController(
      text: e != null ? e.grossAmount.toStringAsFixed(2) : '',
    );
    _ratePctCtrl = TextEditingController(
      text: e != null
          ? (e.whtRate * 100).toStringAsFixed(2)
          : (WhtIncomeOption.byCode(_incomeCode).defaultRate * 100)
              .toStringAsFixed(2),
    );
    _whtCtrl = TextEditingController(
      text: e != null ? e.whtAmount.toStringAsFixed(2) : '0.00',
    );
    _noteCtrl = TextEditingController(text: e?.note ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _taxIdCtrl.dispose();
    _addressCtrl.dispose();
    _descCtrl.dispose();
    _grossCtrl.dispose();
    _ratePctCtrl.dispose();
    _whtCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _recalcWht() {
    final gross = double.tryParse(_grossCtrl.text.trim()) ?? 0.0;
    final rate = (double.tryParse(_ratePctCtrl.text.trim()) ?? 0.0) / 100.0;
    final wht = WhtRecord.computeWhtAmount(
      grossAmount: gross,
      whtRate: rate,
      payerCondition: _condition,
    );
    _whtCtrl.text = wht.toStringAsFixed(2);
  }

  Future<void> _pickSupplier() async {
    final list = await widget.supplierRepo.getAllSuppliers();
    if (!mounted) return;
    final selected = await showDialog<Supplier>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('เลือกผู้ขาย (Supplier)'),
        content: SizedBox(
          width: 480,
          height: 360,
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (_, i) {
              final s = list[i];
              return ListTile(
                title: Text(s.name),
                subtitle: Text('Tax ID: ${s.taxId ?? "-"} | ${s.address ?? "-"}'),
                onTap: () => Navigator.pop(ctx, s),
              );
            },
          ),
        ),
      ),
    );
    if (selected != null) {
      setState(() {
        _nameCtrl.text = selected.name;
        _taxIdCtrl.text = selected.taxId ?? '';
        _addressCtrl.text = selected.address ?? '';
        _sourceType = 'SUPPLIER';
        _sourceId = selected.id;
      });
    }
  }

  Future<void> _pickEmployee() async {
    final list = await widget.employeeRepo.getAll();
    if (!mounted) return;
    final selected = await showDialog<EmployeeProfile>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('เลือกพนักงาน'),
        content: SizedBox(
          width: 480,
          height: 360,
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (_, i) {
              final emp = list[i];
              return ListTile(
                title: Text(emp.displayName ?? emp.employeeCode ?? '-'),
                subtitle: Text('เลขบัตร: ${emp.idCard ?? "-"}'),
                onTap: () => Navigator.pop(ctx, emp),
              );
            },
          ),
        ),
      ),
    );
    if (selected != null) {
      setState(() {
        _formType = 'PND1';
        _incomeCode = '40_1';
        _nameCtrl.text = selected.displayName ?? '';
        _taxIdCtrl.text = selected.idCard ?? '';
        _descCtrl.text = 'เงินเดือน / ค่าจ้าง';
        _sourceType = 'EMPLOYEE';
        _sourceId = selected.id;
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final gross = double.tryParse(_grossCtrl.text.trim()) ?? 0.0;
      final rate = (double.tryParse(_ratePctCtrl.text.trim()) ?? 0.0) / 100.0;
      final wht = double.tryParse(_whtCtrl.text.trim()) ?? 0.0;

      final rec = WhtRecord(
        id: widget.existing?.id ?? 0,
        docNo: widget.existing?.docNo ?? '',
        formType: _formType,
        paymentDate: _paymentDate,
        payeeName: _nameCtrl.text.trim(),
        payeeTaxId: _taxIdCtrl.text.trim(),
        payeeAddress: _addressCtrl.text.trim(),
        incomeTypeCode: _incomeCode,
        incomeDescription: _descCtrl.text.trim(),
        grossAmount: gross,
        whtRate: rate,
        whtAmount: wht,
        payerCondition: _condition,
        note: _noteCtrl.text.trim(),
        sourceType: _sourceType,
        sourceId: _sourceId,
      );
      await widget.repo.save(rec);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'บันทึกไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null
          ? 'เพิ่มรายการหัก ณ ที่จ่าย'
          : 'แก้ไขรายการหัก ณ ที่จ่าย (${widget.existing!.docNo})'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pickSupplier,
                      icon: const Icon(Icons.storefront, size: 18),
                      label: const Text('ดึงจากผู้ขาย (Supplier)'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _pickEmployee,
                      icon: const Icon(Icons.badge_outlined, size: 18),
                      label: const Text('ดึงจากพนักงาน'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _formType,
                        decoration: const InputDecoration(
                          labelText: 'แบบที่ยื่น',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                              value: 'PND1', child: Text('ภ.ง.ด.1 (เงินเดือน)')),
                          DropdownMenuItem(
                              value: 'PND3', child: Text('ภ.ง.ด.3 (บุคคลธรรมดา)')),
                          DropdownMenuItem(
                              value: 'PND53', child: Text('ภ.ง.ด.53 (นิติบุคคล)')),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _formType = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: InkWell(
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _paymentDate,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2035),
                          );
                          if (picked != null) {
                            setState(() => _paymentDate = picked);
                          }
                        },
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'วันที่จ่ายเงิน',
                            border: OutlineInputBorder(),
                            suffixIcon: Icon(Icons.calendar_today),
                          ),
                          child: Text(
                              DateFormat('dd/MM/yyyy').format(_paymentDate)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ชื่อผู้ถูกหักภาษี ณ ที่จ่าย *',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'กรุณากรอกชื่อ' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _taxIdCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'เลขประจำตัวผู้เสียภาษี / บัตรประชาชน 13 หลัก',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _addressCtrl,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'ที่อยู่ผู้ถูกหักภาษี ณ ที่จ่าย',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _incomeCode,
                  decoration: const InputDecoration(
                    labelText: 'ประเภทเงินได้',
                    border: OutlineInputBorder(),
                  ),
                  items: WhtIncomeOption.options
                      .map((o) => DropdownMenuItem(
                            value: o.code,
                            child: Text(o.label),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      final opt = WhtIncomeOption.byCode(v);
                      setState(() {
                        _incomeCode = v;
                        _descCtrl.text = opt.label;
                        _ratePctCtrl.text =
                            (opt.defaultRate * 100).toStringAsFixed(2);
                        _recalcWht();
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'รายละเอียดเงินได้ (แสดงในใบ 50 ทวิ) *',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'กรุณากรอกรายละเอียดเงินได้'
                      : null,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _grossCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'จำนวนเงินที่จ่าย (บาท) *',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => _recalcWht(),
                        validator: (v) {
                          final n = double.tryParse(v ?? '') ?? 0;
                          return n <= 0 ? 'ระบุยอดเงิน > 0' : null;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _ratePctCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'อัตราภาษี (%)',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => _recalcWht(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _whtCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'ภาษีที่หัก (บาท)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _condition,
                  decoration: const InputDecoration(
                    labelText: 'เงื่อนไขการจ่ายเงิน',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'WITHHOLD', child: Text('(1) หัก ณ ที่จ่าย')),
                    DropdownMenuItem(
                        value: 'PAY_ALWAYS', child: Text('(2) ออกให้ตลอดไป')),
                    DropdownMenuItem(
                        value: 'PAY_ONCE', child: Text('(3) ออกให้ครั้งเดียว')),
                    DropdownMenuItem(value: 'OTHER', child: Text('(4) อื่นๆ')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(() {
                        _condition = v;
                        _recalcWht();
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'หมายเหตุ',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('ยกเลิก'),
        ),
        ElevatedButton.icon(
          onPressed: _saving ? null : _save,
          icon: const Icon(Icons.save),
          label: const Text('บันทึก'),
        ),
      ],
    );
  }
}
