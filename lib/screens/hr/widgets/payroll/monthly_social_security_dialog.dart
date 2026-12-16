import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../../../models/hr/monthly_social_security_record.dart';
import '../../../../services/hr/hr_payroll_rules.dart';
import '../../../../services/hr/monthly_payroll_summary_service.dart';
import '../../../../utils/snackbar_utils.dart';

class MonthlySocialSecurityDialog extends StatefulWidget {
  final DateTime initialMonth;

  const MonthlySocialSecurityDialog({
    super.key,
    required this.initialMonth,
  });

  @override
  State<MonthlySocialSecurityDialog> createState() =>
      _MonthlySocialSecurityDialogState();
}

class _MonthlySocialSecurityDialogState
    extends State<MonthlySocialSecurityDialog> {
  final MonthlyPayrollSummaryService _service = MonthlyPayrollSummaryService();
  late DateTime _selectedMonth;
  bool _isLoading = false;
  bool _isExporting = false;
  List<MonthlySocialSecurityRecord> _records = [];

  final NumberFormat _currencyFormat = NumberFormat('#,##0.00');

  @override
  void initState() {
    super.initState();
    _selectedMonth =
        DateTime(widget.initialMonth.year, widget.initialMonth.month, 1);
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final results = await _service.calculateMonthlySocialSecurity(_selectedMonth);
      if (mounted) {
        setState(() {
          _records = results;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        SnackbarUtils.showLeft(context, 'เกิดข้อผิดพลาดในการโหลดข้อมูล: $e',
            isError: true);
      }
    }
  }

  void _previousMonth() {
    setState(() {
      _selectedMonth =
          DateTime(_selectedMonth.year, _selectedMonth.month - 1, 1);
    });
    _loadData();
  }

  void _nextMonth() {
    setState(() {
      _selectedMonth =
          DateTime(_selectedMonth.year, _selectedMonth.month + 1, 1);
    });
    _loadData();
  }

  Future<void> _pickMonth() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedMonth,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 2, 12, 31),
      helpText: 'เลือกเดือนที่ต้องการดูรายงาน',
    );
    if (picked != null) {
      setState(() {
        _selectedMonth = DateTime(picked.year, picked.month, 1);
      });
      _loadData();
    }
  }

  Future<void> _exportExcel() async {
    if (_records.isEmpty) {
      SnackbarUtils.showLeft(context, 'ไม่มีข้อมูลสำหรับส่งออก', isError: true);
      return;
    }

    setState(() => _isExporting = true);
    try {
      final path = await _service.exportToExcel(_selectedMonth, _records);
      if (mounted) {
        if (path != null) {
          SnackbarUtils.showLeft(context, 'ส่งออก Excel สำเร็จ และเปิดไฟล์แล้ว');
        } else {
          SnackbarUtils.showLeft(context, 'ไม่สามารถส่งออกไฟล์ได้', isError: true);
        }
      }
    } catch (e) {
      if (mounted) {
        SnackbarUtils.showLeft(context, 'เกิดข้อผิดพลาดในการส่งออก Excel: $e',
            isError: true);
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _copyToClipboard(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    SnackbarUtils.showLeft(context, 'คัดลอก $label เรียบร้อยแล้ว');
  }

  Future<void> _editRecord(int index) async {
    final r = _records[index];
    final daysCtrl = TextEditingController(
      text: r.workDays.toStringAsFixed(r.workDays % 1 == 0 ? 0 : 2),
    );
    final grossCtrl = TextEditingController(
      text: r.grossWage.toStringAsFixed(2),
    );
    final ssoCtrl = TextEditingController(
      text: r.employeeSocialSecurity.toStringAsFixed(2),
    );
    bool isSS = r.isSocialSecurity;

    final updated = await showDialog<MonthlySocialSecurityRecord>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          void recalcSsoFromGross() {
            final g = double.tryParse(grossCtrl.text.trim()) ?? 0.0;
            final sso = HrPayrollRules.computeSocialSecurityContribution(
              g,
              isSocialSecurity: isSS,
            );
            ssoCtrl.text = sso.toStringAsFixed(2);
          }

          return AlertDialog(
            title: Text('ปรับแก้ยอดประจำเดือน — ${r.displayName}'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: daysCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'จำนวนวันทำงานจริงทั้งเดือน (วัน)',
                      helperText: r.wageType == 'DAILY'
                          ? 'แก้จำนวนวันจะคูณอัตรา ฿${r.dailyWage.toStringAsFixed(0)}/วัน ให้อัตโนมัติ'
                          : 'พนักงานรายเดือน',
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (v) {
                      if (r.wageType == 'DAILY') {
                        final d = double.tryParse(v.trim()) ?? 0.0;
                        final g = d * r.dailyWage;
                        grossCtrl.text = g.toStringAsFixed(2);
                        recalcSsoFromGross();
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: grossCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'ค่าจ้างรวมทั้งเดือน (Gross — บาท)',
                      helperText: 'แก้ไขยอดรวมตรงๆ ได้หากมี OT/ค่าเที่ยว หรือยอดจริงต่างจาก POS',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => recalcSsoFromGross(),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isSS,
                    title: const Text('ขึ้นทะเบียนประกันสังคม ม.33 (5% เพดาน 17,500 = สูงสุด 875 บ.)'),
                    onChanged: (v) {
                      setDialogState(() {
                        isSS = v ?? true;
                        recalcSsoFromGross();
                      });
                    },
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: ssoCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'เงินสมทบ สปส. ส่วนลูกจ้าง (บาท)',
                      helperText: 'ส่วนนายจ้างจะคำนวณเท่ากันโดยอัตโนมัติ',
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
              FilledButton(
                onPressed: () {
                  final newDays =
                      double.tryParse(daysCtrl.text.trim()) ?? r.workDays;
                  final newGross =
                      double.tryParse(grossCtrl.text.trim()) ?? r.grossWage;
                  final newEmpSso = isSS
                      ? (double.tryParse(ssoCtrl.text.trim()) ??
                          HrPayrollRules.computeSocialSecurityContribution(
                            newGross,
                            isSocialSecurity: true,
                          ))
                      : 0.0;
                  Navigator.pop(
                    ctx,
                    r.copyWith(
                      workDays: newDays,
                      grossWage: newGross,
                      isSocialSecurity: isSS,
                      employeeSocialSecurity: newEmpSso,
                      employerSocialSecurity: newEmpSso,
                      totalSocialSecurity: newEmpSso * 2,
                    ),
                  );
                },
                child: const Text('ตกลงปรับยอด'),
              ),
            ],
          );
        },
      ),
    );
    daysCtrl.dispose();
    grossCtrl.dispose();
    ssoCtrl.dispose();

    if (updated != null && mounted) {
      setState(() => _records[index] = updated);
    }
  }

  String _getThaiMonthYear(DateTime dt) {
    const thaiMonths = [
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
      'ธันวาคม'
    ];
    final monthName = thaiMonths[dt.month - 1];
    final yearThai = dt.year + 543;
    return '$monthName $yearThai';
  }

  @override
  Widget build(BuildContext context) {
    final lastDayOfMonth =
        DateTime(_selectedMonth.year, _selectedMonth.month + 1, 0).day;
    final ssEmployeeCount =
        _records.where((r) => r.isSocialSecurity).length;
    final totalGross = _records.fold(0.0, (sum, r) => sum + r.grossWage);
    final totalEmpSS =
        _records.fold(0.0, (sum, r) => sum + r.employeeSocialSecurity);
    final totalEmployerSS =
        _records.fold(0.0, (sum, r) => sum + r.employerSocialSecurity);
    final totalAllSS =
        _records.fold(0.0, (sum, r) => sum + r.totalSocialSecurity);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        width: 1200,
        height: 750,
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Header ──────────────────────────────────────
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.indigo.shade50,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.shield,
                          color: Colors.indigo, size: 28),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'สรุปเงินเดือน & รายงานนำส่งประกันสังคม (สปส. 1-10)',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E3A5F),
                          ),
                        ),
                        Text(
                          'คำนวณจากยอดวันทำงานจริงทั้งเดือน วันที่ 1 - $lastDayOfMonth ${_getThaiMonthYear(_selectedMonth)}',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: 'ปิดหน้าต่าง',
                ),
              ],
            ),
            const Divider(height: 24),

            // ── Controls Bar ──────────────────────────────────────
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Month selector
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left, size: 20),
                        onPressed: _previousMonth,
                        tooltip: 'เดือนก่อนหน้า',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                            minWidth: 32, minHeight: 32),
                      ),
                      InkWell(
                        onTap: _pickMonth,
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          child: Row(
                            children: [
                              const Icon(Icons.calendar_month,
                                  size: 18, color: Colors.indigo),
                              const SizedBox(width: 8),
                              Text(
                                _getThaiMonthYear(_selectedMonth),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF1E3A5F),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right, size: 20),
                        onPressed: _nextMonth,
                        tooltip: 'เดือนถัดไป',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                            minWidth: 32, minHeight: 32),
                      ),
                    ],
                  ),
                ),

                // Action buttons
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isLoading ? null : _loadData,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('คำนวณใหม่'),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      onPressed: (_isLoading || _isExporting) ? null : _exportExcel,
                      icon: _isExporting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.table_view, size: 18),
                      label: const Text('ส่งออก Excel (.xlsx)'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green.shade700,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),

            // ── Stat Summary Cards ──────────────────────────────────────
            Row(
              children: [
                _buildStatCard(
                  title: 'ผู้ประกันตน ม.33',
                  value: '$ssEmployeeCount คน',
                  subtitle: 'จากลูกจ้างทั้งหมด ${_records.length} คน',
                  icon: Icons.people_alt,
                  color: Colors.blue,
                ),
                const SizedBox(width: 12),
                _buildStatCard(
                  title: 'ยอดค่าจ้างรวมทั้งเดือน',
                  value: '฿${_currencyFormat.format(totalGross)}',
                  subtitle: 'วันที่ 1 - $lastDayOfMonth',
                  icon: Icons.monetization_on,
                  color: Colors.indigo,
                ),
                const SizedBox(width: 12),
                _buildStatCard(
                  title: 'สปส. ลูกจ้าง (5%)',
                  value: '฿${_currencyFormat.format(totalEmpSS)}',
                  subtitle: 'หักจากค่าจ้าง',
                  icon: Icons.person_remove,
                  color: Colors.orange.shade800,
                ),
                const SizedBox(width: 12),
                _buildStatCard(
                  title: 'สปส. นายจ้าง (5%)',
                  value: '฿${_currencyFormat.format(totalEmployerSS)}',
                  subtitle: 'ร้านสมทบเท่ากัน',
                  icon: Icons.business,
                  color: Colors.purple,
                ),
                const SizedBox(width: 12),
                _buildStatCard(
                  title: 'ยอดนำส่ง สปส. สุทธิรวม',
                  value: '฿${_currencyFormat.format(totalAllSS)}',
                  subtitle: 'ลูกจ้าง + นายจ้าง',
                  icon: Icons.account_balance,
                  color: Colors.green.shade700,
                  isHighlight: true,
                ),
              ],
            ),
            const SizedBox(height: 16),

            // ── Data Table ──────────────────────────────────────
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _records.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.inbox,
                                  size: 64, color: Colors.grey.shade400),
                              const SizedBox(height: 12),
                              Text(
                                'ไม่พบข้อมูลพนักงานในเดือน ${_getThaiMonthYear(_selectedMonth)}',
                                style: TextStyle(
                                    color: Colors.grey.shade600, fontSize: 16),
                              ),
                            ],
                          ),
                        )
                      : Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade300),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.vertical,
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: DataTable(
                                  headingRowColor: WidgetStateProperty.all(
                                      const Color(0xFFF1F5F9)),
                                  headingTextStyle: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF1E3A5F),
                                    fontSize: 13,
                                  ),
                                  dataRowMinHeight: 48,
                                  dataRowMaxHeight: 52,
                                  horizontalMargin: 16,
                                  columnSpacing: 20,
                                  columns: const [
                                    DataColumn(label: Text('ลำดับ')),
                                    DataColumn(label: Text('ชื่อ - นามสกุล')),
                                    DataColumn(
                                        label: Text('เลขบัตร ปชช. (13 หลัก)')),
                                    DataColumn(label: Text('ประเภท')),
                                    DataColumn(label: Text('อัตรา')),
                                    DataColumn(label: Text('วันทำงาน')),
                                    DataColumn(label: Text('วันลา')),
                                    DataColumn(
                                        label: Text('ค่าจ้างรวมทั้งเดือน (฿)')),
                                    DataColumn(
                                        label: Text('สปส. ลูกจ้าง 5% (฿)')),
                                    DataColumn(
                                        label: Text('สปส. นายจ้าง 5% (฿)')),
                                    DataColumn(
                                        label: Text('รวมนำส่ง สปส. (฿)')),
                                  ],
                                  rows: [
                                    ..._records.asMap().entries.map((entry) {
                                      final i = entry.key;
                                      final r = entry.value;
                                      return DataRow(
                                        color: WidgetStateProperty.resolveWith(
                                          (states) => i % 2 == 1
                                              ? Colors.grey.shade50
                                              : Colors.white,
                                        ),
                                        cells: [
                                          DataCell(Text('${i + 1}')),
                                          DataCell(
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  r.displayName,
                                                  style: const TextStyle(
                                                      fontWeight: FontWeight.w600),
                                                ),
                                                if (!r.isSocialSecurity) ...[
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(
                                                        horizontal: 6, vertical: 1),
                                                    decoration: BoxDecoration(
                                                      color: Colors.grey.shade200,
                                                      borderRadius:
                                                          BorderRadius.circular(8),
                                                    ),
                                                    child: Text(
                                                      'ไม่ส่ง สปส.',
                                                      style: TextStyle(
                                                          fontSize: 10,
                                                          color: Colors.grey.shade700),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          DataCell(
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  r.formattedIdCard,
                                                  style: const TextStyle(
                                                      fontFamily: 'monospace',
                                                      fontSize: 13),
                                                ),
                                                if (r.idCard != null &&
                                                    r.idCard!.isNotEmpty)
                                                  IconButton(
                                                    icon: const Icon(Icons.copy,
                                                        size: 15,
                                                        color: Colors.grey),
                                                    padding: EdgeInsets.zero,
                                                    constraints:
                                                        const BoxConstraints(),
                                                    tooltip:
                                                        'คัดลอกเลขบัตร ปชช.',
                                                    onPressed: () =>
                                                        _copyToClipboard(
                                                      r.idCard!,
                                                      'เลขบัตร ปชช.',
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          DataCell(
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 8, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: r.wageType == 'DAILY'
                                                    ? Colors.blue.shade50
                                                    : Colors.green.shade50,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                                border: Border.all(
                                                  color: r.wageType == 'DAILY'
                                                      ? Colors.blue.shade200
                                                      : Colors.green.shade200,
                                                ),
                                              ),
                                              child: Text(
                                                r.wageType == 'DAILY'
                                                    ? 'รายวัน'
                                                    : 'รายเดือน',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: r.wageType == 'DAILY'
                                                      ? Colors.blue.shade800
                                                      : Colors.green.shade800,
                                                ),
                                              ),
                                            ),
                                          ),
                                          DataCell(Text(r.wageRateText)),
                                          DataCell(
                                            InkWell(
                                              onTap: () => _editRecord(i),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    '${r.workDays.toStringAsFixed(r.workDays % 1 == 0 ? 0 : 2)} วัน',
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Icon(Icons.edit,
                                                      size: 14,
                                                      color: Colors.indigo.shade400),
                                                ],
                                              ),
                                            ),
                                          ),
                                          DataCell(
                                            Text(
                                              r.leaveDays > 0
                                                  ? '${r.leaveDays.toStringAsFixed(1)} วัน'
                                                  : '-',
                                              style: TextStyle(
                                                color: r.leaveDays > 0
                                                    ? Colors.orange.shade800
                                                    : Colors.black54,
                                              ),
                                            ),
                                          ),
                                          DataCell(
                                            InkWell(
                                              onTap: () => _editRecord(i),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    '฿${_currencyFormat.format(r.grossWage)}',
                                                    style: const TextStyle(
                                                        fontWeight: FontWeight.w600),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Icon(Icons.edit,
                                                      size: 14,
                                                      color: Colors.indigo.shade400),
                                                ],
                                              ),
                                            ),
                                          ),
                                          DataCell(
                                            Text(
                                              r.isSocialSecurity
                                                  ? '฿${_currencyFormat.format(r.employeeSocialSecurity)}'
                                                  : '-',
                                              style: TextStyle(
                                                  color: r.isSocialSecurity
                                                      ? Colors.orange.shade900
                                                      : Colors.grey),
                                            ),
                                          ),
                                          DataCell(
                                            Text(
                                              r.isSocialSecurity
                                                  ? '฿${_currencyFormat.format(r.employerSocialSecurity)}'
                                                  : '-',
                                              style: TextStyle(
                                                  color: r.isSocialSecurity
                                                      ? Colors.purple.shade700
                                                      : Colors.grey),
                                            ),
                                          ),
                                          DataCell(
                                            Text(
                                              r.isSocialSecurity
                                                  ? '฿${_currencyFormat.format(r.totalSocialSecurity)}'
                                                  : '-',
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: r.isSocialSecurity
                                                    ? Colors.green.shade800
                                                    : Colors.grey,
                                              ),
                                            ),
                                          ),
                                        ],
                                      );
                                    }),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
            ),
            const SizedBox(height: 12),

            // ── Footer / Legal Note ──────────────────────────────────────
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.amber.shade300),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline,
                      color: Colors.amber.shade800, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '💡 หมายเหตุเกณฑ์ประกันสังคม (ม.33): คำนวณเงินสมทบ 5% จากฐานค่าจ้างขั้นต่ำ 1,650 บาท และเพดานสูงสุดไม่เกิน 17,500 บาท (สมทบสูงสุด 875 บาท/คน/เดือน ตามกฎกระทรวงปี 2569–2571) — คลิกที่วันทำงานหรือค่าจ้างเพื่อปรับแก้ตัวเลขก่อนส่งออก Excel ได้',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.amber.shade900,
                      ),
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

  Widget _buildStatCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    bool isHighlight = false,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isHighlight ? color.withValues(alpha: 0.08) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isHighlight ? color : Colors.grey.shade200,
            width: isHighlight ? 1.5 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: color.withValues(alpha: 0.12),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey.shade700,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: isHighlight ? color : const Color(0xFF1E3A5F),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.grey.shade500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
