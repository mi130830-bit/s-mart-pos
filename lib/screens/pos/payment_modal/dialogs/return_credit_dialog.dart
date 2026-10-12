import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../services/mysql_service.dart';

class ReturnCreditDialog extends StatefulWidget {
  const ReturnCreditDialog(
      {super.key, required this.customerId, required this.refund, this.db});
  final int customerId;
  final double refund;
  final MySQLService? db;

  @override
  State<ReturnCreditDialog> createState() => _ReturnCreditDialogState();
}

class _ReturnCreditDialogState extends State<ReturnCreditDialog> {
  late final db = widget.db ?? MySQLService();
  final money = NumberFormat('#,##0.00');
  List<Map<String, dynamic>> bills = [];
  double debt = 0;
  int? selected;
  String search = '';
  String? error;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      if (!db.isConnected()) await db.connect();
      final customers = await db.query(
          'SELECT currentDebt FROM customer WHERE id = :id',
          {'id': widget.customerId});
      if (customers.isEmpty) throw StateError('ไม่พบลูกค้า');
      final rows = await db.query('''
        SELECT id, orderNumber, createdAt, grandTotal, received FROM `order`
        WHERE customerId = :cid AND status IN ('COMPLETED', 'UNPAID', 'PAID')
          AND grandTotal > 0 ORDER BY createdAt DESC
      ''', {'cid': widget.customerId});
      if (!mounted) return;
      setState(() {
        debt = double.tryParse('${customers.first['currentDebt']}') ?? 0;
        bills = rows;
        loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'โหลดบิลไม่สำเร็จ กรุณาลองใหม่';
        });
      }
    }
  }

  Future<void> showItems(int id) async {
    try {
      final items = await db.query(
          'SELECT productName, quantity, total FROM orderitem WHERE orderId = :id ORDER BY id',
          {'id': id});
      if (!mounted) return;
      await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
                title: Text('สินค้าในบิล #$id'),
                content: SizedBox(
                    width: 420,
                    child: SingleChildScrollView(
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: items
                                .map((r) => ListTile(
                                    title: Text('${r['productName']}'),
                                    subtitle: Text('จำนวน ${r['quantity']}'),
                                    trailing: Text('${r['total']} บาท')))
                                .toList()))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('ปิด'))
                ],
              ));
    } catch (_) {
      if (mounted) setState(() => error = 'โหลดรายการสินค้าไม่สำเร็จ');
    }
  }

  @override
  Widget build(BuildContext context) {
    final excess = widget.refund > debt + 0.001;
    final visible = bills
        .where((r) =>
            '${r['id']} ${r['orderNumber'] ?? ''}'.contains(search.trim()))
        .toList();
    return AlertDialog(
      title: const Text('ตรวจบิลก่อนลดหนี้'),
      content: SizedBox(
          width: 520,
          height: 420,
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('ยอดคืนสุทธิ ${money.format(widget.refund)} บาท'),
                  Text('หนี้คงเหลือ ${money.format(debt)} บาท'),
                  Text('หนี้หลังหัก ${money.format(debt - widget.refund)} บาท'),
                  if (excess)
                    const Text(
                        'ยอดคืนเกินหนี้คงเหลือ กรุณาตรวจบิลต้นทางและยอดที่เคยชำระ',
                        style: TextStyle(color: Colors.red)),
                  if (error != null)
                    Text(error!, style: const TextStyle(color: Colors.red)),
                  TextField(
                      decoration: const InputDecoration(
                          labelText: 'ค้นหาเลขบิลอ้างอิง',
                          prefixIcon: Icon(Icons.search)),
                      onChanged: (value) => setState(() => search = value)),
                  const SizedBox(height: 8),
                  Expanded(
                      child: visible.isEmpty
                          ? const Center(child: Text('ไม่พบบิล'))
                          : ListView.builder(
                              itemCount: visible.length,
                              itemBuilder: (context, index) {
                                final row = visible[index];
                                final id = int.parse('${row['id']}');
                                final total =
                                    double.tryParse('${row['grandTotal']}') ??
                                        0;
                                final received =
                                    double.tryParse('${row['received']}') ?? 0;
                                return ListTile(
                                    selected: selected == id,
                                    leading: Icon(selected == id
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_off),
                                    title:
                                        Text('บิล ${row['orderNumber'] ?? id}'),
                                    subtitle: Text(
                                        '${row['createdAt']}\nยอดซื้อ ${money.format(total)} / ค้าง ${money.format((total - received).clamp(0, double.infinity))} บาท'),
                                    onTap: () => setState(() => selected = id),
                                    trailing: IconButton(
                                        tooltip: 'ดูสินค้าในบิล',
                                        icon: const Icon(Icons.receipt_long),
                                        onPressed: () => showItems(id)));
                              })),
                ])),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('ยกเลิก')),
        FilledButton(
            onPressed: loading || error != null || excess || selected == null
                ? null
                : () => Navigator.pop(context, selected),
            child: const Text('ยืนยันลดหนี้')),
      ],
    );
  }
}
