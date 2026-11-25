part of 'purchase_order_history_tab.dart';

extension _PurchaseOrderHistorySummary on _PurchaseOrderHistoryTabState {
  Widget _buildSummaryStrip(PurchaseOrderHistoryState state) {
    final moneyFmt = NumberFormat('#,##0.00');
    final scopeParts = <String>[
      state.selectedDate == null
          ? 'ทุกเดือน'
          : 'เดือน ${DateFormat('MMMM yyyy', 'th').format(state.selectedDate!)}',
      if (state.selectedSupplierName != null) state.selectedSupplierName!,
      if (state.paymentFilter == 'UNPAID') 'ค้างจ่าย',
      if (state.paymentFilter == 'PAID') 'จ่ายแล้ว',
    ];

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.indigo.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.indigo.shade100),
      ),
      child: Row(
        children: [
          Icon(Icons.summarize_outlined, size: 20, color: Colors.indigo.shade700),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'สรุปตามตัวกรอง (${scopeParts.join(' • ')})',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: Colors.indigo.shade900,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          _buildSummaryChip(
            label: 'จำนวนบิล',
            value: '${NumberFormat('#,##0').format(state.summaryBillCount)} บิล',
            color: Colors.indigo.shade800,
          ),
          const SizedBox(width: 16),
          _buildSummaryChip(
            label: 'ยอดรับเข้ารวม',
            value: '฿${moneyFmt.format(state.summaryTotalAmount)}',
            color: Colors.blue.shade900,
          ),
          const SizedBox(width: 16),
          _buildSummaryChip(
            label: 'จ่ายแล้ว',
            value: '฿${moneyFmt.format(state.summaryPaidAmount)}',
            color: Colors.green.shade800,
          ),
          const SizedBox(width: 16),
          _buildSummaryChip(
            label: 'ค้างจ่าย',
            value: '฿${moneyFmt.format(state.summaryUnpaidAmount)}',
            color: Colors.red.shade700,
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryChip({
    required String label,
    required String value,
    required Color color,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label: ', style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  String _formatThaiMonthYear(String ym) {
    final parts = ym.split('-');
    if (parts.length != 2) return ym;
    final y = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    if (y == 0 || m < 1 || m > 12) return ym;
    final monthName = DateFormat('MMMM', 'th').format(DateTime(y, m));
    return '$monthName ${y + 543}';
  }

  Future<void> _showMonthlySummaryDialog(
    BuildContext context,
    PurchaseOrderHistoryState state,
    PurchaseOrderHistoryController controller,
  ) async {
    final moneyFmt = NumberFormat('#,##0.00');
    final intFmt = NumberFormat('#,##0');
    final future = controller.getMonthlySummary();

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: SizedBox(
            width: 820,
            height: 580,
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: future,
              builder: (context, snapshot) {
                final rows = snapshot.data ?? [];
                int totalBills = 0;
                double totalAmt = 0;
                double totalPaid = 0;
                double totalUnpaid = 0;
                for (final r in rows) {
                  totalBills += int.tryParse(r['billCount']?.toString() ?? '0') ?? 0;
                  totalAmt += double.tryParse(r['totalAmount']?.toString() ?? '0') ?? 0.0;
                  totalPaid += double.tryParse(r['paidAmount']?.toString() ?? '0') ?? 0.0;
                  totalUnpaid += double.tryParse(r['unpaidAmount']?.toString() ?? '0') ?? 0.0;
                }

                return Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                      decoration: const BoxDecoration(
                        color: Colors.indigo,
                        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.bar_chart, color: Colors.white),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'สรุปยอดรับเข้าเป็นรายเดือน (สถานะรับเข้าแล้ว)',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (state.selectedSupplierName != null ||
                                    state.paymentFilter != 'ALL')
                                  Text(
                                    [
                                      if (state.selectedSupplierName != null)
                                        'ผู้ขาย: ${state.selectedSupplierName}',
                                      if (state.paymentFilter == 'UNPAID') 'เฉพาะค้างจ่าย',
                                      if (state.paymentFilter == 'PAID') 'เฉพาะจ่ายแล้ว',
                                    ].join(' • '),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (rows.isNotEmpty)
                            ElevatedButton.icon(
                              onPressed: () =>
                                  _exportMonthlySummaryExcel(context, rows, state),
                              icon: const Icon(Icons.download, size: 18),
                              label: const Text('Export Excel'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green.shade600,
                                foregroundColor: Colors.white,
                              ),
                            ),
                          const SizedBox(width: 8),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: snapshot.connectionState == ConnectionState.waiting
                          ? const Center(child: CircularProgressIndicator())
                          : snapshot.hasError
                              ? Center(
                                  child: Text(
                                    'เกิดข้อผิดพลาด: ${snapshot.error}',
                                    style: const TextStyle(color: Colors.red),
                                  ),
                                )
                              : rows.isEmpty
                                  ? const Center(child: Text('ไม่พบข้อมูลรับเข้า'))
                                  : Column(
                                      children: [
                                        Container(
                                          color: Colors.grey.shade200,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 10),
                                          child: const Row(
                                            children: [
                                              Expanded(
                                                  flex: 3,
                                                  child: Text('เดือน/ปี',
                                                      style: TextStyle(
                                                          fontWeight: FontWeight.bold))),
                                              Expanded(
                                                  flex: 2,
                                                  child: Text('จำนวนบิล',
                                                      textAlign: TextAlign.right,
                                                      style: TextStyle(
                                                          fontWeight: FontWeight.bold))),
                                              Expanded(
                                                  flex: 3,
                                                  child: Text('ยอดรับเข้ารวม (฿)',
                                                      textAlign: TextAlign.right,
                                                      style: TextStyle(
                                                          fontWeight: FontWeight.bold))),
                                              Expanded(
                                                  flex: 3,
                                                  child: Text('จ่ายแล้ว (฿)',
                                                      textAlign: TextAlign.right,
                                                      style: TextStyle(
                                                          fontWeight: FontWeight.bold))),
                                              Expanded(
                                                  flex: 3,
                                                  child: Text('ค้างจ่าย (฿)',
                                                      textAlign: TextAlign.right,
                                                      style: TextStyle(
                                                          fontWeight: FontWeight.bold))),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          child: ListView.separated(
                                            itemCount: rows.length,
                                            separatorBuilder: (_, __) =>
                                                const Divider(height: 1),
                                            itemBuilder: (_, idx) {
                                              final r = rows[idx];
                                              final ym = r['ym']?.toString() ?? '';
                                              final bills = int.tryParse(
                                                      r['billCount']?.toString() ??
                                                          '0') ??
                                                  0;
                                              final amt = double.tryParse(
                                                      r['totalAmount']?.toString() ??
                                                          '0') ??
                                                  0.0;
                                              final paid = double.tryParse(
                                                      r['paidAmount']?.toString() ??
                                                          '0') ??
                                                  0.0;
                                              final unpaid = double.tryParse(
                                                      r['unpaidAmount']?.toString() ??
                                                          '0') ??
                                                  0.0;

                                              return InkWell(
                                                onTap: () {
                                                  final parts = ym.split('-');
                                                  if (parts.length == 2) {
                                                    final y = int.tryParse(parts[0]);
                                                    final m = int.tryParse(parts[1]);
                                                    if (y != null && m != null) {
                                                      controller
                                                          .setDate(DateTime(y, m, 1));
                                                      Navigator.pop(ctx);
                                                    }
                                                  }
                                                },
                                                child: Padding(
                                                  padding: const EdgeInsets.symmetric(
                                                      horizontal: 16, vertical: 10),
                                                  child: Row(
                                                    children: [
                                                      Expanded(
                                                        flex: 3,
                                                        child: Text(
                                                          '${_formatThaiMonthYear(ym)} ($ym)',
                                                          style: const TextStyle(
                                                              fontWeight:
                                                                  FontWeight.w600),
                                                        ),
                                                      ),
                                                      Expanded(
                                                        flex: 2,
                                                        child: Text(
                                                          intFmt.format(bills),
                                                          textAlign: TextAlign.right,
                                                        ),
                                                      ),
                                                      Expanded(
                                                        flex: 3,
                                                        child: Text(
                                                          moneyFmt.format(amt),
                                                          textAlign: TextAlign.right,
                                                          style: const TextStyle(
                                                              fontWeight:
                                                                  FontWeight.bold),
                                                        ),
                                                      ),
                                                      Expanded(
                                                        flex: 3,
                                                        child: Text(
                                                          moneyFmt.format(paid),
                                                          textAlign: TextAlign.right,
                                                          style: TextStyle(
                                                              color:
                                                                  Colors.green.shade700),
                                                        ),
                                                      ),
                                                      Expanded(
                                                        flex: 3,
                                                        child: Text(
                                                          moneyFmt.format(unpaid),
                                                          textAlign: TextAlign.right,
                                                          style: TextStyle(
                                                            color: unpaid > 0
                                                                ? Colors.red.shade700
                                                                : Colors.grey,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                        Container(
                                          color: Colors.indigo.shade50,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 12),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                flex: 3,
                                                child: Text(
                                                  'รวมทั้งหมด (${rows.length} เดือน)',
                                                  style: const TextStyle(
                                                      fontWeight: FontWeight.bold),
                                                ),
                                              ),
                                              Expanded(
                                                flex: 2,
                                                child: Text(
                                                  intFmt.format(totalBills),
                                                  textAlign: TextAlign.right,
                                                  style: const TextStyle(
                                                      fontWeight: FontWeight.bold),
                                                ),
                                              ),
                                              Expanded(
                                                flex: 3,
                                                child: Text(
                                                  moneyFmt.format(totalAmt),
                                                  textAlign: TextAlign.right,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.indigo.shade900,
                                                  ),
                                                ),
                                              ),
                                              Expanded(
                                                flex: 3,
                                                child: Text(
                                                  moneyFmt.format(totalPaid),
                                                  textAlign: TextAlign.right,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.green.shade800,
                                                  ),
                                                ),
                                              ),
                                              Expanded(
                                                flex: 3,
                                                child: Text(
                                                  moneyFmt.format(totalUnpaid),
                                                  textAlign: TextAlign.right,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.red.shade700,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  Future<void> _exportMonthlySummaryExcel(
    BuildContext context,
    List<Map<String, dynamic>> rows,
    PurchaseOrderHistoryState state,
  ) async {
    try {
      final savePath = await FilePicker.platform.saveFile(
        dialogTitle: 'บันทึกไฟล์สรุปยอดรับเข้าเป็นรายเดือน',
        fileName:
            'สรุปยอดรับเข้ารายเดือน_${DateFormat('yyyyMMdd').format(DateTime.now())}.xlsx',
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
      );
      if (savePath == null || savePath.isEmpty) return;

      final excel = xl.Excel.createExcel();
      final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
      const sheetName = 'สรุปรับเข้ารายเดือน';
      if (defaultSheet != sheetName) {
        excel.rename(defaultSheet, sheetName);
      }
      final sheet = excel[sheetName];

      final headers = [
        'เดือน (YYYY-MM)',
        'เดือน/ปี (พ.ศ.)',
        'จำนวนบิล',
        'ยอดรับเข้ารวม (บาท)',
        'จ่ายแล้ว (บาท)',
        'ค้างจ่าย (บาท)',
      ];
      for (int c = 0; c < headers.length; c++) {
        sheet
            .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
            .value = xl.TextCellValue(headers[c]);
      }

      int totalBills = 0;
      double totalAmt = 0;
      double totalPaid = 0;
      double totalUnpaid = 0;

      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final ym = r['ym']?.toString() ?? '';
        final bills = int.tryParse(r['billCount']?.toString() ?? '0') ?? 0;
        final amt = double.tryParse(r['totalAmount']?.toString() ?? '0') ?? 0.0;
        final paid = double.tryParse(r['paidAmount']?.toString() ?? '0') ?? 0.0;
        final unpaid = double.tryParse(r['unpaidAmount']?.toString() ?? '0') ?? 0.0;

        totalBills += bills;
        totalAmt += amt;
        totalPaid += paid;
        totalUnpaid += unpaid;

        final rowIdx = i + 1;
        sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIdx)).value =
            xl.TextCellValue(ym);
        sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: rowIdx)).value =
            xl.TextCellValue(_formatThaiMonthYear(ym));
        sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: rowIdx)).value =
            xl.IntCellValue(bills);
        sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: rowIdx)).value =
            xl.DoubleCellValue(amt);
        sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: rowIdx)).value =
            xl.DoubleCellValue(paid);
        sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: rowIdx)).value =
            xl.DoubleCellValue(unpaid);
      }

      final totRow = rows.length + 1;
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: totRow)).value =
          xl.TextCellValue('รวมทั้งหมด');
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: totRow)).value =
          xl.TextCellValue('${rows.length} เดือน');
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: totRow)).value =
          xl.IntCellValue(totalBills);
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: totRow)).value =
          xl.DoubleCellValue(totalAmt);
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: totRow)).value =
          xl.DoubleCellValue(totalPaid);
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: totRow)).value =
          xl.DoubleCellValue(totalUnpaid);

      final bytes = excel.save();
      if (bytes != null) {
        final finalPath = savePath.toLowerCase().endsWith('.xlsx')
            ? savePath
            : '$savePath.xlsx';
        await File(finalPath).writeAsBytes(bytes, flush: true);
        if (context.mounted) {
          AlertService.show(
            context: context,
            message: 'บันทึกไฟล์ Excel เรียบร้อยแล้ว',
            type: 'success',
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        AlertService.show(
          context: context,
          message: 'Export Excel ไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    }
  }
}
