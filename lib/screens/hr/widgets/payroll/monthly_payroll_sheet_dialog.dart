import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../repositories/hr/monthly_payroll_sheet_repository.dart';
import '../../../../services/hr/hr_payroll_rules.dart';
import '../../../../services/pdf/monthly_payroll_sheet_pdf.dart';
import '../../../reports/dialogs/accounting_pack_preview.dart';

/// Dialog สำหรับสร้าง/ตรวจสอบสถานะ/ปรับแก้ยอดสรุปรายเดือน และพิมพ์ฟอร์มจ่ายค่าจ้าง
/// (ใบรายสัปดาห์เป็นฟอร์มเปล่า 1 คน/แผ่น ส่วนใบสรุปรายเดือนดึงยอดจาก POS อัตโนมัติและแก้ไขได้)
/// ซิงค์ฐานข้อมูลกลางตรงกัน 100% ระหว่าง Web และ POS Desktop
class MonthlyPayrollSheetDialog extends StatefulWidget {
  const MonthlyPayrollSheetDialog({super.key, this.initialMonth});

  final DateTime? initialMonth;

  @override
  State<MonthlyPayrollSheetDialog> createState() =>
      _MonthlyPayrollSheetDialogState();
}

class _MonthlyPayrollSheetDialogState extends State<MonthlyPayrollSheetDialog> {
  static const List<String> _thaiMonths = [
    'มกราคม',
    'กุมภาพันธ์',
    'มีนาคม',
    'เมษายน',
    'พฤษภาคม',
    'มิถุนายน',
    'กรกฎาคม',
    'สิงหาคม',
    'กันยายน',
    'ตุลาคม',
    'พฤศจิกายน',
    'ธันวาคม',
  ];

  final _repo = MonthlyPayrollSheetRepository();
  final _numFmt = NumberFormat('#,##0.00');
  final _dayFmt = NumberFormat('#,##0.##');

  late int _year;
  late int _month;
  late String _schema;
  bool _includeSummary = true;
  bool _loading = true;
  bool _busy = false;
  bool _hasUnsavedEdits = false;
  String? _error;
  String? _infoMsg;

  Map<String, MonthlyPayrollSheetHeader> _yearMap = {};
  MonthlyPayrollSheetState? _state;
  List<MonthlyPayrollSheetItem> _editableItems = [];

  @override
  void initState() {
    super.initState();
    final init = widget.initialMonth ?? DateTime(2027, 1, 1);
    _year = init.year < 2026 ? 2027 : init.year;
    _month = init.month;
    _schema = MonthlyPayrollSheetRepository.defaultSchemaForYear(_year);
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
      _infoMsg = null;
      _hasUnsavedEdits = false;
    });
    try {
      final ymMap = await _repo.listYearStatuses(_year, schema: _schema);
      final st = await _repo.getMonthStatus(_year, _month, schema: _schema);
      if (!mounted) return;
      setState(() {
        _yearMap = ymMap;
        _state = st;
        _editableItems = List<MonthlyPayrollSheetItem>.from(st.items);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'โหลดสถานะไม่สำเร็จ: $e';
        _loading = false;
      });
    }
  }

  Future<void> _loadMonthOnly() async {
    setState(() {
      _loading = true;
      _error = null;
      _infoMsg = null;
      _hasUnsavedEdits = false;
    });
    try {
      final st = await _repo.getMonthStatus(_year, _month, schema: _schema);
      if (!mounted) return;
      setState(() {
        _state = st;
        _editableItems = List<MonthlyPayrollSheetItem>.from(st.items);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'โหลดสถานะเดือนนี้ไม่สำเร็จ: $e';
        _loading = false;
      });
    }
  }

  Future<void> _generateOrSync({bool forceSync = false}) async {
    if (forceSync) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('ซิงค์รายชื่อพนักงานล่าสุด'),
          content: const Text(
            'ต้องการดึงรายชื่อพนักงานและอัตราค่าจ้างล่าสุดจากฐานข้อมูลมาอัปเดตลงในฟอร์มเดือนนี้หรือไม่?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('ยืนยันซิงค์'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _infoMsg = null;
    });
    try {
      final st = await _repo.generateOrSyncMonth(
        _year,
        _month,
        schema: _schema,
        forceSync: forceSync,
      );
      final ymMap = await _repo.listYearStatuses(_year, schema: _schema);
      if (!mounted) return;
      setState(() {
        _state = st;
        _editableItems = List<MonthlyPayrollSheetItem>.from(st.items);
        _yearMap = ymMap;
        _hasUnsavedEdits = false;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'สร้างฟอร์มไม่สำเร็จ: $e';
        _busy = false;
      });
    }
  }

  Future<void> _editItemDialog(int index) async {
    final emp = _editableItems[index];
    final daysCtrl = TextEditingController(text: _dayFmt.format(emp.workDays));
    final regCtrl =
        TextEditingController(text: emp.regularPay.toStringAsFixed(2));
    final otCtrl =
        TextEditingController(text: emp.otOrExtra.toStringAsFixed(2));
    final ssoEmpCtrl =
        TextEditingController(text: emp.ssoEmployee.toStringAsFixed(2));
    final ssoEmprCtrl =
        TextEditingController(text: emp.ssoEmployer.toStringAsFixed(2));
    final whtCtrl =
        TextEditingController(text: emp.whtPnd1.toStringAsFixed(2));

    void recalcSso() {
      final reg = double.tryParse(regCtrl.text.trim()) ?? 0.0;
      final ot = double.tryParse(otCtrl.text.trim()) ?? 0.0;
      final sso = HrPayrollRules.computeSocialSecurityContribution(
        reg + ot,
        isSocialSecurity: emp.isSocialSecurity,
      );
      ssoEmpCtrl.text = sso.toStringAsFixed(2);
      ssoEmprCtrl.text = sso.toStringAsFixed(2);
    }

    final updated = await showDialog<MonthlyPayrollSheetItem>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('แก้ไขยอดสรุปรายเดือน — ${emp.employeeName}'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${emp.isMonthly ? "รายเดือน" : "รายสัปดาห์ (${_numFmt.format(emp.rateAmount)} บ./วัน)"} | POS ดึงได้: ${_dayFmt.format(emp.autoWorkDays)} วัน',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: daysCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'จำนวนวันทำงานจริงทั้งเดือน (วัน)',
                    helperText: emp.isMonthly
                        ? 'พนักงานรายเดือน'
                        : 'แก้จำนวนวันจะคำนวณค่าจ้าง × ${_numFmt.format(emp.rateAmount)} และ สปส. 5% (สูงสุด 875) อัตโนมัติ',
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    if (!emp.isMonthly) {
                      final d = double.tryParse(v.trim()) ?? 0.0;
                      regCtrl.text = (d * emp.rateAmount).toStringAsFixed(2);
                      recalcSso();
                    }
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: regCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'ค่าจ้าง / เงินเดือนปกติทั้งเดือน (บาท)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => recalcSso(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: otCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'OT / ค่าเที่ยว / เงินเพิ่มทั้งเดือน (บาท)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => recalcSso(),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: ssoEmpCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'สปส. ลูกจ้าง (5%)',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) {
                          ssoEmprCtrl.text = v;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: ssoEmprCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'สปส. นายจ้าง (5%)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: whtCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'ภาษีหัก ณ ที่จ่าย ภ.ง.ด.1 (บาท)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () {
              final wd = double.tryParse(daysCtrl.text.trim()) ?? emp.workDays;
              final rp =
                  double.tryParse(regCtrl.text.trim()) ?? emp.regularPay;
              final ot = double.tryParse(otCtrl.text.trim()) ?? emp.otOrExtra;
              final se =
                  double.tryParse(ssoEmpCtrl.text.trim()) ?? emp.ssoEmployee;
              final sr =
                  double.tryParse(ssoEmprCtrl.text.trim()) ?? se;
              final wht = double.tryParse(whtCtrl.text.trim()) ?? emp.whtPnd1;
              Navigator.pop(
                ctx,
                emp.copyWith(
                  workDays: wd,
                  regularPay: rp,
                  otOrExtra: ot,
                  ssoEmployee: se,
                  ssoEmployer: sr,
                  whtPnd1: wht,
                  isOverridden: true,
                ),
              );
            },
            child: const Text('ตกลงปรับยอด'),
          ),
        ],
      ),
    );
    daysCtrl.dispose();
    regCtrl.dispose();
    otCtrl.dispose();
    ssoEmpCtrl.dispose();
    ssoEmprCtrl.dispose();
    whtCtrl.dispose();

    if (updated != null && mounted) {
      setState(() {
        _editableItems[index] = updated;
        _hasUnsavedEdits = true;
        _infoMsg =
            'มีการปรับแก้ตัวเลขแล้ว — กด "บันทึกยอดที่แก้ไข" เพื่อซิงค์ลงฐานข้อมูลและหน้าเว็บ';
      });
    }
  }

  Future<void> _saveSummaryOverrides() async {
    if (_editableItems.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _infoMsg = null;
    });
    try {
      final st = await _repo.saveSummaryOverrides(
        _year,
        _month,
        schema: _schema,
        items: _editableItems,
      );
      if (!mounted) return;
      setState(() {
        _state = st;
        _editableItems = List<MonthlyPayrollSheetItem>.from(st.items);
        _hasUnsavedEdits = false;
        _busy = false;
        _infoMsg = 'บันทึกยอดสรุปรายเดือนเรียบร้อยแล้ว (ซิงค์กับหน้าเว็บแล้ว)';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'บันทึกไม่สำเร็จ: $e';
        _busy = false;
      });
    }
  }

  Future<void> _resetFromPos() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ดึงยอดอัตโนมัติจาก POS ใหม่'),
        content: const Text(
          'ต้องการล้างค่าที่แก้ไขมือในเดือนนี้ แล้วดึงวันทำงานและยอดค่าจ้างใหม่จากฐานข้อมูล POS หรือไม่?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ยืนยันดึงใหม่'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() {
      _busy = true;
      _error = null;
      _infoMsg = null;
    });
    try {
      final st = await _repo.resetSummaryFromPos(
        _year,
        _month,
        schema: _schema,
      );
      if (!mounted) return;
      setState(() {
        _state = st;
        _editableItems = List<MonthlyPayrollSheetItem>.from(st.items);
        _hasUnsavedEdits = false;
        _busy = false;
        _infoMsg = 'ดึงยอดอัตโนมัติจาก POS ใหม่เรียบร้อยแล้ว';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'ดึงยอดใหม่ไม่สำเร็จ: $e';
        _busy = false;
      });
    }
  }

  Future<void> _previewPdf() async {
    final st = _state;
    if (st == null || !st.exists || _editableItems.isEmpty) return;
    setState(() => _busy = true);
    try {
      final effectiveState = MonthlyPayrollSheetState(
        exists: st.exists,
        schemaName: st.schemaName,
        yearMonth: st.yearMonth,
        weeks: st.weeks,
        activeEmployeeCount: st.activeEmployeeCount,
        header: st.header,
        items: _editableItems,
      );
      final bytes = await MonthlyPayrollSheetPdfGenerator().generate(
        state: effectiveState,
        includeAccountingSummary: _includeSummary,
      );
      if (!mounted) return;
      final label = '${_thaiMonths[_month - 1]} ${_year + 543}';
      await showAccountingPackPreview(
        context,
        bytes: bytes,
        title: 'ฟอร์มจ่ายค่าจ้าง/เงินเดือนรายบุคคล + สรุป สปส. ประจำเดือน $label',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'สร้างไฟล์ PDF ไม่สำเร็จ: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _shortThai(String iso) {
    if (iso.length < 10) return iso;
    final p = iso.substring(0, 10).split('-');
    final be = (int.parse(p[0]) + 543).toString();
    return '${p[2]}/${p[1]}/${be.substring(be.length - 2)}';
  }

  @override
  Widget build(BuildContext context) {
    final monthLabel = '${_thaiMonths[_month - 1]} ${_year + 543}';
    final st = _state;

    final tReg = _editableItems.fold<double>(0.0, (s, e) => s + e.regularPay);
    final tOt = _editableItems.fold<double>(0.0, (s, e) => s + e.otOrExtra);
    final tGross = _editableItems.fold<double>(0.0, (s, e) => s + e.grossPay);
    final tSsoE = _editableItems.fold<double>(0.0, (s, e) => s + e.ssoEmployee);
    final tWht = _editableItems.fold<double>(0.0, (s, e) => s + e.whtPnd1);
    final tNet = _editableItems.fold<double>(0.0, (s, e) => s + e.netPay);

    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: SizedBox(
        width: 1080,
        height: 700,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.description_outlined, size: 26),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'ฟอร์มจ่ายค่าจ้างรายบุคคล (1 คน/แผ่น) & สรุปรายเดือนอัตโนมัติ (ซิงค์ Web ↔ POS)',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const Divider(),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownButton<String>(
                    value: _schema,
                    items: const [
                      DropdownMenuItem(
                        value: 'sorborikan_company',
                        child: Text('บริษัท ส.บริการ ท่าข้าม จำกัด (ฐานบริษัท)'),
                      ),
                      DropdownMenuItem(
                        value: 'sorborikan',
                        child: Text('ร้าน ส.บริการ ท่าข้าม (ฐานร้านเดิม)'),
                      ),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) {
                            if (v == null) return;
                            setState(() => _schema = v);
                            _loadAll();
                          },
                  ),
                  DropdownButton<int>(
                    value: _year,
                    items: const [
                      DropdownMenuItem(
                          value: 2026, child: Text('ปี 2569 (2026)')),
                      DropdownMenuItem(
                          value: 2027, child: Text('ปี 2570 (2027)')),
                      DropdownMenuItem(
                          value: 2028, child: Text('ปี 2571 (2028)')),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) {
                            if (v == null) return;
                            setState(() {
                              _year = v;
                              _schema = MonthlyPayrollSheetRepository
                                  .defaultSchemaForYear(v);
                            });
                            _loadAll();
                          },
                  ),
                  OutlinedButton.icon(
                    onPressed: _loading || _busy ? null : _loadAll,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('รีเฟรชสถานะ'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: List.generate(12, (idx) {
                  final m = idx + 1;
                  final ym = '$_year-${m.toString().padLeft(2, '0')}';
                  final created = _yearMap.containsKey(ym);
                  final selected = _month == m;
                  return ChoiceChip(
                    label: Text(
                      '${_thaiMonths[idx]}${created ? " ✓" : ""}',
                      style: TextStyle(
                        fontWeight:
                            selected ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                    selected: selected,
                    onSelected: _busy
                        ? null
                        : (_) {
                            setState(() => _month = m);
                            _loadMonthOnly();
                          },
                  );
                }),
              ),
              const SizedBox(height: 10),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              if (_infoMsg != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    _infoMsg!,
                    style: TextStyle(
                      color: Colors.indigo.shade800,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              Expanded(
                child: _loading || st == null
                    ? const Center(child: CircularProgressIndicator())
                    : SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: st.exists
                                      ? Colors.green.shade700
                                      : Colors.grey.shade500,
                                ),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    st.exists
                                        ? 'สถานะเดือน $monthLabel: สร้างฟอร์มแล้ว — แตะปุ่มแก้ไขเพื่อปรับยอดสรุปรายเดือน (เพดาน สปส. 17,500 บ. สูงสุด 875 บ.)'
                                        : 'สถานะเดือน $monthLabel: ยังไม่ได้สร้างฟอร์ม (พบพนักงานเปิดใช้งาน ${st.activeEmployeeCount} คน)',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  if (st.exists && st.header != null) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      'สร้างผ่าน: ${st.header!.createdSource == "POS_DESKTOP" ? "POS Desktop" : "หน้าเว็บ (Web)"}  |  ผู้สร้าง: ${st.header!.createdBy}  |  เวลา: ${st.header!.createdAt}  |  พนักงาน: ${st.header!.employeeCount} คน',
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                  ],
                                  const SizedBox(height: 4),
                                  Text(
                                    'งวดรายสัปดาห์ จ–ส (${st.weeks.length} เสาร์): '
                                    '${st.weeks.map((w) => "งวด ${w.weekNo}: ${_shortThai(w.startDate)}–${_shortThai(w.endDate)}").join(" | ")}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            if (st.exists && _editableItems.isNotEmpty)
                              Table(
                                border: TableBorder.all(
                                  color: Colors.grey.shade400,
                                ),
                                columnWidths: const {
                                  0: FlexColumnWidth(2.1),
                                  1: FixedColumnWidth(88),
                                  2: FixedColumnWidth(62),
                                  3: FixedColumnWidth(88),
                                  4: FixedColumnWidth(76),
                                  5: FixedColumnWidth(88),
                                  6: FixedColumnWidth(78),
                                  7: FixedColumnWidth(70),
                                  8: FixedColumnWidth(88),
                                  9: FixedColumnWidth(46),
                                },
                                children: [
                                  const TableRow(
                                    decoration:
                                        BoxDecoration(color: Color(0xFFF2F2F2)),
                                    children: [
                                      Padding(
                                        padding: EdgeInsets.all(6),
                                        child: Text('ชื่อ - นามสกุล / สถานะ',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12.5)),
                                      ),
                                      Padding(
                                        padding: EdgeInsets.all(6),
                                        child: Text('รอบจ่าย',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12.5)),
                                      ),
                                      Padding(
                                        padding: EdgeInsets.all(6),
                                        child: Text('วันทำ',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12.5)),
                                      ),
                                      Padding(
                                        padding: EdgeInsets.all(6),
                                        child: Text('ค่าจ้างปกติ',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12.5)),
                                      ),
                                      Padding(
                                        padding: EdgeInsets.all(6),
                                        child: Text('OT/เพิ่ม',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12.5)),
                                      ),
                                      Padding(
                                        padding: EdgeInsets.all(6),
                                        child: Text('รวม Gross',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12.5)),
                                      ),
                                      Padding(
                                        padding: EdgeInsets.all(6),
                                        child: Text('สปส. 5%',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12.5)),
                                      ),
                                      Padding(
                                        padding: EdgeInsets.all(6),
                                        child: Text('ภ.ง.ด.1',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12.5)),
                                      ),
                                      Padding(
                                        padding: EdgeInsets.all(6),
                                        child: Text('รับสุทธิ',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12.5)),
                                      ),
                                      Padding(
                                        padding: EdgeInsets.all(6),
                                        child: Text('แก้',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12.5)),
                                      ),
                                    ],
                                  ),
                                  for (int i = 0; i < _editableItems.length; i++)
                                    TableRow(
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Text(
                                            '${_editableItems[i].employeeName}${_editableItems[i].isOverridden ? " [แก้ไขมือ]" : " [POS]"}',
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Text(
                                            _editableItems[i].isMonthly
                                                ? 'รายเดือน'
                                                : 'รายสัปดาห์',
                                            textAlign: TextAlign.center,
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Text(
                                            _dayFmt.format(
                                                _editableItems[i].workDays),
                                            textAlign: TextAlign.center,
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Text(
                                            _numFmt.format(
                                                _editableItems[i].regularPay),
                                            textAlign: TextAlign.right,
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Text(
                                            _numFmt.format(
                                                _editableItems[i].otOrExtra),
                                            textAlign: TextAlign.right,
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Text(
                                            _numFmt.format(
                                                _editableItems[i].grossPay),
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Text(
                                            _numFmt.format(
                                                _editableItems[i].ssoEmployee),
                                            textAlign: TextAlign.right,
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Text(
                                            _numFmt.format(
                                                _editableItems[i].whtPnd1),
                                            textAlign: TextAlign.right,
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Text(
                                            _numFmt.format(
                                                _editableItems[i].netPay),
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                        Center(
                                          child: IconButton(
                                            icon: const Icon(Icons.edit,
                                                size: 16),
                                            tooltip: 'แก้ไขยอดพนักงานคนนี้',
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                                minWidth: 32, minHeight: 32),
                                            onPressed: _busy
                                                ? null
                                                : () => _editItemDialog(i),
                                          ),
                                        ),
                                      ],
                                    ),
                                  TableRow(
                                    decoration: const BoxDecoration(
                                        color: Color(0xFFF8F8F8)),
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Text(
                                          'รวมทั้งสิ้น (${_editableItems.length} ราย | นำส่ง สปส.2ฝ่าย ${_numFmt.format(tSsoE * 2)})',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12),
                                        ),
                                      ),
                                      const SizedBox.shrink(),
                                      const SizedBox.shrink(),
                                      Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Text(_numFmt.format(tReg),
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12)),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Text(_numFmt.format(tOt),
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12)),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Text(_numFmt.format(tGross),
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12)),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Text(_numFmt.format(tSsoE),
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12)),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Text(_numFmt.format(tWht),
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12)),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Text(_numFmt.format(tNet),
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12)),
                                      ),
                                      const SizedBox.shrink(),
                                    ],
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
              ),
              const Divider(),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Checkbox(
                        value: _includeSummary,
                        onChanged: (v) =>
                            setState(() => _includeSummary = v ?? true),
                      ),
                      const Text(
                        'พิมพ์ทะเบียนสรุปประจำเดือน (1–31) ต่อท้ายชุด',
                        style: TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (st != null && !st.exists)
                        FilledButton.icon(
                          onPressed: _busy ? null : () => _generateOrSync(),
                          icon: const Icon(Icons.add_box_outlined),
                          label: const Text('สร้างฟอร์มประจำเดือนนี้'),
                        ),
                      if (st != null && st.exists) ...[
                        OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _generateOrSync(forceSync: true),
                          icon: const Icon(Icons.sync, size: 18),
                          label: const Text('ซิงค์รายชื่อ'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _resetFromPos,
                          icon: const Icon(Icons.restore, size: 18),
                          label: const Text('ดึงยอดจาก POS ใหม่'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _busy ? null : _saveSummaryOverrides,
                          icon: const Icon(Icons.save_outlined, size: 18),
                          label: Text(_hasUnsavedEdits
                              ? 'บันทึกยอดที่แก้ไข*'
                              : 'บันทึกยอดที่แก้ไข'),
                        ),
                        FilledButton.icon(
                          onPressed: _busy ? null : _previewPdf,
                          icon: const Icon(Icons.print_outlined, size: 18),
                          label: const Text('เปิดตัวอย่าง / พิมพ์ PDF'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
