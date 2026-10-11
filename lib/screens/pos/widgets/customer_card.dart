import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../models/customer.dart';
import '../../../repositories/debtor_repository.dart';
import '../../../repositories/pallet/pallet_repository.dart';
import '../dialogs/return_pallet_dialog.dart';

class CustomerCard extends StatelessWidget {
  final Customer? customer;
  final VoidCallback onClearCustomer;
  final VoidCallback onQuickAddPressed;
  final VoidCallback onSearchPressed;

  const CustomerCard({
    super.key,
    required this.customer,
    required this.onClearCustomer,
    required this.onQuickAddPressed,
    required this.onSearchPressed,
  });

  void _showPendingBillsDialog(BuildContext context, Customer cust) async {
    final debtorRepo = DebtorRepository();
    final pendingBills = await debtorRepo.getPendingBills(cust.id);

    if (!context.mounted) return;

    final now = DateTime.now();

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.receipt_long_rounded, color: Colors.deepOrange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'บิลค้างชำระ: ${cust.name}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: pendingBills.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24.0),
                    child: Center(
                      child: Text(
                        'ไม่มีบิลค้างชำระคงเหลือ 🎉',
                        style: TextStyle(color: Colors.green, fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'หนี้คงค้างรวม: ฿${NumberFormat('#,##0.00').format(cust.currentDebt)}',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.red),
                            ),
                            if (cust.creditLimit != null && cust.creditLimit! > 0)
                              Text(
                                'วงเงิน: ฿${NumberFormat('#,##0.00').format(cust.creditLimit!)}',
                                style: const TextStyle(fontSize: 13, color: Colors.blueGrey),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: pendingBills.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (context, idx) {
                            final bill = pendingBills[idx];
                            final createdAt = bill.createdAt;
                            final daysOverdue = now.difference(createdAt).inDays;
                            final isOverdue30 = daysOverdue >= 30;
                            final isOverdue60 = daysOverdue >= 60;

                            return ListTile(
                              dense: true,
                              title: Row(
                                children: [
                                  Text(
                                    'บิล #${bill.orderId}',
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(width: 8),
                                  if (isOverdue60)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.red.shade700,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        'ค้าง $daysOverdue วัน (เกิน 60 วัน)',
                                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                      ),
                                    )
                                  else if (isOverdue30)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.orange.shade800,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        'ค้าง $daysOverdue วัน',
                                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                ],
                              ),
                              subtitle: Text(
                                'วันที่: ${DateFormat('dd/MM/yyyy HH:mm').format(createdAt)}  •  ยอดบิล: ฿${NumberFormat('#,##0.00').format(bill.amount)}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: Text(
                                'ค้าง ฿${NumberFormat('#,##0.00').format(bill.remaining)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: isOverdue30 ? Colors.red.shade800 : Colors.deepOrange,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('ปิด'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cust = customer;
    final double limit = cust?.creditLimit ?? 0.0;
    final double debt = cust?.currentDebt ?? 0.0;
    final bool hasCreditInfo = cust != null && (limit > 0 || debt > 0);
    final bool isOverLimit = limit > 0 && debt > limit;
    final bool isNearLimit = limit > 0 && !isOverLimit && debt >= (limit * 0.8);

    return Card(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Icon(
              Icons.person,
              size: 36,
              color: isOverLimit ? Colors.red : (isNearLimit ? Colors.orange : null),
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    cust?.firstName ?? 'ลูกค้าทั่วไป',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (cust != null && cust.currentPoints > 0)
                  Container(
                    margin: const EdgeInsets.only(left: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade100,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '⭐ ${cust.currentPoints} แต้ม',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.amber.shade900,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                if (cust != null && cust.id > 0)
                  FutureBuilder<int>(
                    future: PalletRepository().getTotalPendingPallets(cust.id),
                    builder: (context, snapshot) {
                      final pendingPallets = snapshot.data ?? 0;
                      if (pendingPallets <= 0) return const SizedBox.shrink();
                      return InkWell(
                        onTap: () => ReturnPalletDialog.show(context, customer: cust),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          margin: const EdgeInsets.only(left: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            border: Border.all(color: const Color(0xFFD97706), width: 1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.layers_rounded, color: Color(0xFFD97706), size: 12),
                              const SizedBox(width: 4),
                              Text(
                                '🪵 ค้าง $pendingPallets อัน',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFFD97706),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            subtitle: Text(cust?.phone ?? 'แตะเพื่อค้นหาลูกค้า/สมาชิก'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (cust != null && cust.id > 0)
                  IconButton(
                    icon: const Icon(Icons.layers_rounded, color: Color(0xFFD97706)),
                    tooltip: 'รับคืนพาเลท/ถังมัดจำ',
                    onPressed: () => ReturnPalletDialog.show(context, customer: cust),
                  ),
                if (cust != null)
                  IconButton(
                    icon: const Icon(Icons.cancel, color: Colors.red),
                    tooltip: 'ยกเลิกเลือกเมมเบอร์',
                    onPressed: onClearCustomer,
                  ),
                IconButton(
                  icon: const Icon(Icons.person_add, color: Colors.green),
                  tooltip: 'สมัครสมาชิกด่วน',
                  onPressed: onQuickAddPressed,
                ),
              ],
            ),
            onTap: onSearchPressed,
          ),
          if (hasCreditInfo)
            Container(
              margin: const EdgeInsets.only(left: 12, right: 12, bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: isOverLimit
                    ? Colors.red.shade50
                    : (isNearLimit ? Colors.orange.shade50 : Colors.grey.shade50),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isOverLimit
                      ? Colors.red.shade300
                      : (isNearLimit ? Colors.orange.shade300 : Colors.grey.shade300),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isOverLimit
                        ? Icons.error_rounded
                        : (isNearLimit ? Icons.warning_amber_rounded : Icons.account_balance_wallet_outlined),
                    size: 18,
                    color: isOverLimit
                        ? Colors.red.shade700
                        : (isNearLimit ? Colors.orange.shade800 : Colors.blueGrey),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: const TextStyle(fontSize: 12, color: Colors.black87),
                        children: [
                          const TextSpan(text: 'หนี้: '),
                          TextSpan(
                            text: '฿${NumberFormat('#,##0.00').format(debt)} ',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: isOverLimit ? Colors.red.shade900 : Colors.black87,
                            ),
                          ),
                          if (limit > 0) ...[
                            const TextSpan(text: '/ วงเงิน: '),
                            TextSpan(
                              text: '฿${NumberFormat('#,##0.00').format(limit)}',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ],
                          if (isOverLimit)
                            TextSpan(
                              text: '  (🚨 เกินวงเงิน!)',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.red.shade700,
                              ),
                            )
                          else if (isNearLimit)
                            TextSpan(
                              text: '  (⚠️ ใกล้เต็มวงเงิน)',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.orange.shade800,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => _showPendingBillsDialog(context, cust),
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: isOverLimit ? Colors.red.shade700 : Colors.blueGrey.shade700,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'ดูบิลค้าง',
                        style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
