import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import '../../models/returns_audit.dart';
import '../../repositories/returns_audit_repository.dart';
import '../../services/returns_audit_export.dart';
import '../../state/auth_provider.dart';

class ReturnsAuditScreen extends ConsumerStatefulWidget {
  const ReturnsAuditScreen({super.key, this.repository});
  final ReturnsAuditRepository? repository;
  @override
  ConsumerState<ReturnsAuditScreen> createState() => _ReturnsAuditScreenState();
}

class _ReturnsAuditScreenState extends ConsumerState<ReturnsAuditScreen> {
  late final _repo = widget.repository ?? ReturnsAuditRepository();
  final _search = TextEditingController();
  final _money = NumberFormat('#,##0.00');
  late DateTimeRange _range;
  List<ReturnAuditBill> _bills = [];
  bool _loading = false, _exporting = false, _reviewOnly = false;
  String? _error, _operator, _approver;
  String _link = 'all', _status = 'active';
  int _page = 0, _request = 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _range = DateTimeRange(
        start: DateTime(now.year, now.month),
        end: DateTime(now.year, now.month, now.day));
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<ReturnAuditBill> get _filtered => ReturnAuditFilter(
          search: _search.text,
          link: _link,
          status: _status,
          operatorId: _operator,
          approverId: _approver,
          reviewOnly: _reviewOnly)
      .apply(_bills);

  Future<void> _load() async {
    if (!mounted || !ref.read(authProvider).isAdmin) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      _bills = [];
      _page = 0;
    });
    try {
      final bills = await _repo.load(_range.start,
          DateTime(_range.end.year, _range.end.month, _range.end.day + 1));
      if (!mounted || request != _request || !ref.read(authProvider).isAdmin) {
        return;
      }
      setState(() {
        _bills = bills;
        _operator = null;
        _approver = null;
      });
    } catch (e) {
      if (mounted && request == _request) {
        setState(() => _error = 'โหลดรายงานไม่สำเร็จ: $e');
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _dates() async {
    final range = await showDateRangePicker(
        context: context,
        initialDateRange: _range,
        firstDate: DateTime(2000),
        lastDate: DateTime.now());
    if (range == null || !mounted) return;
    setState(() => _range = range);
    await _load();
  }

  Future<void> _export() async {
    if (_exporting || !ref.read(authProvider).isAdmin) return;
    final bills = _filtered;
    final range = _range;
    final filters =
        'สถานะ: ${_statusLabel(_status)}, อ้างอิง: ${_linkLabel(_link)}, '
        'ค้นหา: ${_search.text}, ผู้ทำ: ${_operator ?? 'ทั้งหมด'}, '
        'ผู้อนุมัติ: ${_approver ?? 'ทั้งหมด'}, ต้องตรวจสอบ: $_reviewOnly';
    setState(() => _exporting = true);
    try {
      final path = await FilePicker.platform.saveFile(
          dialogTitle: 'ส่งออกรายงานคืนสินค้า',
          fileName:
              'Returns_${DateFormat('yyyyMMdd').format(range.start)}_${DateFormat('yyyyMMdd').format(range.end)}.xlsx',
          type: FileType.custom,
          allowedExtensions: ['xlsx']);
      if (path == null || !mounted || !ref.read(authProvider).isAdmin) return;
      final bytes = ReturnsAuditExport.workbook(
              bills, range.start, range.end, DateTime.now(), filters)
          .encode();
      if (bytes == null) throw StateError('สร้างไฟล์ไม่สำเร็จ');
      await File(path.toLowerCase().endsWith('.xlsx') ? path : '$path.xlsx')
          .writeAsBytes(bytes, flush: true);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('ส่งออกเรียบร้อย')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('ส่งออกไม่สำเร็จ: $e')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _statusLabel(String s) =>
      {'active': 'ใช้งาน', 'void': 'ยกเลิก', 'all': 'ทั้งหมด'}[s]!;
  String _linkLabel(String s) => {
        'linked': 'มีบิลครบ',
        'unlinked': 'มีรายการไม่มีบิล',
        'all': 'ทั้งหมด'
      }[s]!;
  Widget _select(String label, String value, Map<String, String> options,
          void Function(String) change) =>
      SizedBox(
          width: 190,
          child: DropdownButtonFormField<String>(
            initialValue: value,
            isExpanded: true,
            decoration: InputDecoration(
                labelText: label,
                border: const OutlineInputBorder(),
                isDense: true),
            items: options.entries
                .map((e) => DropdownMenuItem(
                    value: e.key,
                    child: Text(e.value, overflow: TextOverflow.ellipsis)))
                .toList(),
            onChanged: _loading
                ? null
                : (v) {
                    if (v != null) {
                      setState(() {
                        change(v);
                        _page = 0;
                      });
                    }
                  },
          ));

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(authProvider).isAdmin) {
      return const Center(child: Text('เฉพาะบัญชี Admin'));
    }
    final bills = _filtered;
    final summary = ReturnsAuditExport.summary(bills);
    final operators = <String, String>{'all': 'ทั้งหมด'};
    final approvers = <String, String>{'all': 'ทั้งหมด'};
    for (final b in _bills) {
      if (b.header['userId'] != null) {
        operators['${b.header['userId']}'] =
            '${b.header['operatorName'] ?? '#${b.header['userId']}'}';
      }
      for (final i in b.returns) {
        if (i['approvedBy'] != null) {
          approvers['${i['approvedBy']}'] =
              '${i['approverName'] ?? '#${i['approvedBy']}'}';
        }
      }
    }
    final pageCount = (bills.length / 20).ceil().clamp(1, 100000);
    final page = _page.clamp(0, pageCount - 1);
    return LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  Padding(
                      padding: const EdgeInsets.all(12),
                      child: Wrap(
                          spacing: 8,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            OutlinedButton.icon(
                                onPressed: _loading ? null : _dates,
                                icon: const Icon(Icons.date_range),
                                label: Text(
                                    '${DateFormat('dd/MM/yyyy').format(_range.start)} - ${DateFormat('dd/MM/yyyy').format(_range.end)}')),
                            SizedBox(
                                width: 260,
                                child: TextField(
                                    controller: _search,
                                    decoration: const InputDecoration(
                                        labelText: 'เลขบิล / ลูกค้า',
                                        prefixIcon: Icon(Icons.search),
                                        border: OutlineInputBorder(),
                                        isDense: true),
                                    onChanged: (_) =>
                                        setState(() => _page = 0))),
                            _select(
                                'สถานะ',
                                _status,
                                {
                                  for (final s in ['active', 'void', 'all'])
                                    s: _statusLabel(s)
                                },
                                (v) => _status = v),
                            _select(
                                'บิลอ้างอิง',
                                _link,
                                {
                                  for (final s in ['all', 'linked', 'unlinked'])
                                    s: _linkLabel(s)
                                },
                                (v) => _link = v),
                            _select(
                                'ผู้ทำรายการ',
                                _operator ?? 'all',
                                operators,
                                (v) => _operator = v == 'all' ? null : v),
                            _select(
                                'ผู้อนุมัติ (ตามที่บันทึก)',
                                _approver ?? 'all',
                                approvers,
                                (v) => _approver = v == 'all' ? null : v),
                            SizedBox(
                                width: 200,
                                child: CheckboxListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text('ต้องตรวจสอบ'),
                                    value: _reviewOnly,
                                    onChanged: (v) => setState(() {
                                          _reviewOnly = v ?? false;
                                          _page = 0;
                                        }))),
                            IconButton(
                                tooltip: 'โหลดใหม่',
                                onPressed: _loading ? null : _load,
                                icon: const Icon(Icons.refresh)),
                            IconButton(
                                tooltip: 'ส่งออก Excel',
                                onPressed:
                                    _loading || _exporting || bills.isEmpty
                                        ? null
                                        : _export,
                                icon: _exporting
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2))
                                    : const Icon(Icons.download)),
                          ])),
                  if (!_loading && _error == null)
                    Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        child: Wrap(spacing: 24, runSpacing: 8, children: [
                          for (final key in [
                            'บิลที่มีการคืน',
                            'มูลค่าสินค้าคืนตามรายการ',
                            'คืนเงินสด',
                            'คืนผ่านธนาคาร/บัตร',
                            'เครดิตลดหนี้',
                            'เงินรับเพิ่มสุทธิ',
                            'บิลข้อมูล GP ไม่ครบ',
                            'บิลช่องทางชำระไม่ครบ'
                          ])
                            Text(
                                '$key: ${key.startsWith('บิล') ? summary[key]!.toInt() : _money.format(summary[key])}'),
                          if (summary.containsKey('ผลกระทบ GP สุทธิ'))
                            Text(
                                'ผลกระทบ GP สุทธิ: ${_money.format(summary['ผลกระทบ GP สุทธิ'])}'),
                        ])),
                  const Divider(height: 1),
                  SizedBox(
                      height: (constraints.maxHeight * 0.6).clamp(300.0, 800.0),
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : _error != null
                              ? Center(
                                  child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                      Text(_error!,
                                          textAlign: TextAlign.center),
                                      TextButton(
                                          onPressed: _load,
                                          child: const Text('ลองใหม่'))
                                    ]))
                              : bills.isEmpty
                                  ? const Center(
                                      child: Text(
                                          'ไม่พบรายการคืนในช่วงและตัวกรองนี้'))
                                  : SingleChildScrollView(
                                      child: SingleChildScrollView(
                                          scrollDirection: Axis.horizontal,
                                          child: DataTable(
                                              showCheckboxColumn: false,
                                              columns: [
                                                for (final t in [
                                                  'วันที่',
                                                  'บิล',
                                                  'ลูกค้า',
                                                  'บิลต้นทาง',
                                                  'มูลค่าคืน',
                                                  'จ่ายคืนจริง',
                                                  'ลดหนี้',
                                                  'ผู้ทำรายการ',
                                                  'ผู้อนุมัติ (ตามที่บันทึก)',
                                                  'สถานะ',
                                                  'ตรวจสอบ'
                                                ])
                                                  DataColumn(label: Text(t)),
                                              ],
                                              rows: bills
                                                  .skip(page * 20)
                                                  .take(20)
                                                  .map((b) => DataRow(
                                                          onSelectChanged:
                                                              (_) =>
                                                                  _details(b),
                                                          cells: [
                                                            DataCell(Text(
                                                                auditText(b
                                                                        .header[
                                                                    'createdAt']))),
                                                            DataCell(
                                                                Text(b.number)),
                                                            DataCell(_cell(auditText(
                                                                        b.header[
                                                                            'customerName'])
                                                                    .isEmpty
                                                                ? 'ลูกค้าทั่วไป'
                                                                : '${b.header['customerName']}')),
                                                            DataCell(_cell(
                                                                b.references)),
                                                            DataCell(Text(
                                                                _money.format(b
                                                                    .returnValue))),
                                                            DataCell(Text(b
                                                                    .payments
                                                                    .isEmpty
                                                                ? 'ไม่ระบุ'
                                                                : _money.format(
                                                                    b.refund))),
                                                            DataCell(Text(b
                                                                    .payments
                                                                    .isEmpty
                                                                ? 'ไม่ระบุ'
                                                                : _money.format(
                                                                    b.credit))),
                                                            DataCell(_cell(
                                                                '${b.header['operatorName'] ?? 'ไม่ระบุ'}')),
                                                            DataCell(_cell(b.returns.map((i) =>
                                                                i['approvedBy'] == null ? 'ไม่ระบุ' :
                                                                '${i['approverName'] ?? '#${i['approvedBy']}'}').toSet().join(', '))),
                                                            DataCell(
                                                                Text(b.status)),
                                                            DataCell(b
                                                                    .issues.isEmpty
                                                                ? const Icon(
                                                                    Icons
                                                                        .check_circle_outline,
                                                                    color: Colors
                                                                        .green)
                                                                : Tooltip(
                                                                    message: b
                                                                        .issues
                                                                        .join(
                                                                            '\n'),
                                                                    child: const Icon(
                                                                        Icons
                                                                            .warning_amber,
                                                                        color: Colors
                                                                            .deepOrange))),
                                                          ]))
                                                  .toList())))),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Text('${bills.length} บิล | หน้า ${page + 1}/$pageCount'),
                    IconButton(
                        tooltip: 'หน้าก่อน',
                        onPressed: page == 0
                            ? null
                            : () => setState(() => _page = page - 1),
                        icon: const Icon(Icons.chevron_left)),
                    IconButton(
                        tooltip: 'หน้าถัดไป',
                        onPressed: page + 1 >= pageCount
                            ? null
                            : () => setState(() => _page = page + 1),
                        icon: const Icon(Icons.chevron_right)),
                  ]),
                ])));
  }

  Widget _cell(String text) => SizedBox(
      width: 160,
      child: Tooltip(
          message: text,
          child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis)));

  void _details(ReturnAuditBill b) {
    showDialog<void>(
        context: context,
        builder: (context) => Consumer(builder: (context, ref, _) {
              if (!ref.watch(authProvider).isAdmin) {
                return const AlertDialog(content: Text('เฉพาะบัญชี Admin'));
              }
              String gp(double? amount) =>
                  amount == null ? 'ข้อมูล GP ไม่ครบ' : _money.format(amount);
              return Dialog(
                  alignment: Alignment.centerRight,
                  insetPadding: const EdgeInsets.all(12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                  child: SizedBox(
                      width: 640,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        ListTile(
                            title: Text('บิล ${b.number}'),
                            subtitle:
                                Text('${b.status} | ${b.header['createdAt']}'),
                            trailing: IconButton(
                                tooltip: 'ปิด',
                                onPressed: () => Navigator.pop(context),
                                icon: const Icon(Icons.close))),
                        const Divider(height: 1),
                        Flexible(
                            child: SingleChildScrollView(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                          'ผู้ทำรายการ: ${b.header['operatorName'] ?? 'ไม่ระบุ'}'),
                                      Text(
                                          'ลูกค้า: ${b.header['customerName'] ?? 'ลูกค้าทั่วไป'}'),
                                      if (b.issues.isNotEmpty)
                                        Padding(
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 12),
                                            child: Text(b.issues.join('\n'),
                                                style: const TextStyle(
                                                    color: Colors.deepOrange))),
                                      for (final i in b.items) ...[
                                        const Divider(),
                                        Text(
                                            '${auditNumber(i['quantity']) < 0 ? 'คืน' : 'ซื้อ'}: ${i['productName']}',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold)),
                                        Text(
                                            'จำนวน ${auditNumber(i['quantity']).abs()} | ยอดตามรายการ ${_money.format(auditNumber(i['total']))} บาท'),
                                        if (auditNumber(i['quantity']) < 0) ...[
                                          Text(
                                              'บิลต้นทาง: ${i['original_order_number'] ?? i['original_order_id'] ?? 'ไม่มีบิลอ้างอิง'}'),
                                          Text(
                                              'เหตุผล: ${i['return_reason'] ?? 'ไม่ระบุ'}'),
                                          Text(
                                              'ผู้อนุมัติ (ตามที่บันทึก): ${i['approvedBy'] == null ? 'ไม่ระบุ' : i['approverName'] ?? '#${i['approvedBy']}'}'),
                                        ],
                                      ],
                                      const Divider(),
                                      Text(
                                          'เงินสดจ่ายคืน: ${_money.format(b.out('CASH'))}'),
                                      Text(
                                          'ธนาคาร/บัตรจ่ายคืน: ${_money.format(b.out('TRANSFER'))}'),
                                      Text(
                                          'รับเพิ่มสุทธิ: ${_money.format(b.collected)} | เครดิตลดหนี้: ${_money.format(b.credit)}'),
                                      Text(
                                          'GP จากคืน: ${gp(b.gp(true))} | GP ซื้อใหม่: ${gp(b.gp(false))}'),
                                      Text('ผลกระทบ GP สุทธิ: ${gp(b.netGp)}'),
                                      if (b.snapshotValid)
                                        Text(
                                            'VAT ${b.header['auditVatMode']} ${b.header['auditVatRate']}%: ${_money.format(auditNumber(b.header['auditVat']))} | ก่อน VAT: ${_money.format(auditNumber(b.header['auditNet']))}'),
                                      if (auditText(b.header['voidReason'])
                                          .isNotEmpty)
                                        Text(
                                            'เหตุผลยกเลิก: ${b.header['voidReason']}'),
                                      if (auditText(b.header['note'])
                                          .isNotEmpty)
                                        Text('หมายเหตุ: ${b.header['note']}'),
                                    ]))),
                      ])));
            }));
  }
}
