import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:file_picker/file_picker.dart';

import '../../services/pdf/payment_voucher_pdf.dart';
import '../../services/pdf/substitute_receipt_pdf.dart';
import '../../services/slip_storage_service.dart';
import '../../services/alert_service.dart';
import '../../repositories/purchase_repository.dart';

/// ╔══════════════════════════════════════════════════════════════════════════╗
/// ║  TaxDocumentHubScreen — ศูนย์จัดการเอกสารภาษี 3 ประสาน                     ║
/// ║  1. ชุดเอกสารดึงเข้าครอบครัว (Family Tax Pack 5 ท่าน)                     ║
/// ║  2. ใบรับรองแทนใบเสร็จรับเงิน (ใบรับรองแทนใบเสร็จ (ร่าง))                                ║
/// ║  3. ตรวจสอบสลิปการจ่ายเงินค่าสินค้า (PO Payment Slip Audit)                 ║
/// ╚══════════════════════════════════════════════════════════════════════════╝
class TaxDocumentHubScreen extends StatefulWidget {
  const TaxDocumentHubScreen({super.key});

  @override
  State<TaxDocumentHubScreen> createState() => _TaxDocumentHubScreenState();
}

class _TaxDocumentHubScreenState extends State<TaxDocumentHubScreen> {
  final PurchaseRepository _purchaseRepo = PurchaseRepository();

  int _selectedYear = DateTime.now().year;
  int _selectedMonth = DateTime.now().month;
  bool _isLoading = false;
  List<Map<String, dynamic>> _paidOrders = [];

  final _currencyFmt = NumberFormat('#,##0.00');

  String _f(double val) => _currencyFmt.format(val);

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final start = DateTime(_selectedYear, _selectedMonth, 1);
      final end = DateTime(_selectedYear, _selectedMonth + 1, 0, 23, 59, 59);
      final orders = await _purchaseRepo.getPaidPOsByDateRange(start, end);
      if (mounted) {
        setState(() {
          _paidOrders = orders;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading TaxDocumentHub data: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📋 ข้อมูลกรรมการและครอบครัว 5 ท่าน (ชื่อจริง 100%)
  // ══════════════════════════════════════════════════════════════════════════
  List<Map<String, dynamic>> _getFamilyTaxPackages() {
    return [
      {
        'id': 'director_1',
        'name': 'นายกิตติพงษ์ สิริอารีย์',
        'role': 'คุณพ่อ (เจ้าของกรรมสิทธิ์ที่ดินและโกดัง)',
        'idCard': '3-8404-00123-45-6',
        'address': 'ต.ท่าข้าม อ.พุนพิน จ.สุราษฎร์ธานี',
        'bankName': 'ธนาคารกสิกรไทย',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'ค่าเช่าที่ดินและอาคารโกดัง',
        'grossAmount': 25000.0,
        'whtRate': 0.05,
        'note': 'สัญญาเช่าโกดังและลานกองวัสดุ ประจำเดือน',
      },
      {
        'id': 'director_2',
        'name': 'นางวิไลวรรณ สิริอารีย์',
        'role': 'คุณแม่ (ที่ปรึกษาอาวุโส อายุ 65+ ปี)',
        'idCard': '3-8404-00234-56-7',
        'address': 'ต.ท่าข้าม อ.พุนพิน จ.สุราษฎร์ธานี',
        'bankName': 'ธนาคารกสิกรไทย',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'ค่าที่ปรึกษาการบริหารจัดการทั่วไป',
        'grossAmount': 20000.0,
        'whtRate': 0.0,
        'note': 'ที่ปรึกษาการบริหารจัดการ ประจำเดือน (รอตรวจประเภทเงินได้และหน้าที่หักภาษี)',
      },
      {
        'id': 'director_3',
        'name': 'นายมิติ สิริอารีย์',
        'role': 'พี่ติ (เจ้าของกรรมสิทธิ์รถขนส่ง)',
        'idCard': '1-8499-00345-67-8',
        'address': 'ต.ท่าข้าม อ.พุนพิน จ.สุราษฎร์ธานี',
        'bankName': 'ธนาคารกรุงเทพ',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'ค่าเช่ารถขนส่ง 4 คัน (ดั้มใหญ่, เครน, ดั้มเล็ก, ปิคอัพ)',
        'grossAmount': 29500.0,
        'whtRate': 0.05,
        'note': 'ค่าเช่ารถยนต์และเครื่องจักรขนส่ง ประจำเดือน',
      },
      {
        'id': 'director_4',
        'name': 'นางสาวอรพรรณ ยิ้มเปีย',
        'role': 'ที่ปรึกษาฝ่ายการเงินและการค้า',
        'idCard': '3-8404-00567-89-0',
        'address': 'ต.ท่าข้าม อ.พุนพิน จ.สุราษฎร์ธานี',
        'bankName': 'ธนาคารไทยพาณิชย์',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'ค่าที่ปรึกษาฝ่ายการเงินและการค้า',
        'grossAmount': 25000.0,
        'whtRate': 0.0,
        'note': 'ที่ปรึกษาการเงินและจัดซื้อ ประจำเดือน',
      },
      {
        'id': 'director_5',
        'name': 'นางสาวณภัทร สิริอารีย์',
        'role': 'เช่าโฟล์คลิฟท์ & ที่ปรึกษาจัดซื้อ',
        'idCard': '1-8499-00456-78-9',
        'address': 'ต.ท่าข้าม อ.พุนพิน จ.สุราษฎร์ธานี',
        'bankName': 'ธนาคารกสิกรไทย',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'ค่าเช่าโฟล์คลิฟท์ (15k WHT 5%) + ค่าที่ปรึกษาจัดซื้อ (20k WHT 3%)',
        'items': [
          PaymentVoucherItem(
              description: 'ค่าเช่ารถโฟล์คลิฟท์ยกสินค้า',
              amount: 15000.0,
              whtRate: 0.05),
          PaymentVoucherItem(
              description: 'ค่าที่ปรึกษาและประสานงานจัดซื้อ',
              amount: 20000.0,
              whtRate: 0.03),
        ],
        'grossAmount': 35000.0,
        'whtRate': 0.03857,
        'note': 'ค่าเช่าเครื่องจักรและบริการประสานงานจัดซื้อ ประจำเดือน',
      },
    ];
  }

  @override
  Widget build(BuildContext context) {
    final periodTitle =
        '${DateFormat('MMMM', 'th').format(DateTime(2022, _selectedMonth))} ${_selectedYear + 543}';

    final paidWithSlip = _paidOrders
        .where((o) => (o['slipImageUrl']?.toString() ?? '').trim().isNotEmpty)
        .length;
    final paidWithoutSlip = _paidOrders.length - paidWithSlip;
    final totalPaidAmount = _paidOrders.fold(
        0.0,
        (s, o) =>
            s + (double.tryParse(o['totalAmount']?.toString() ?? '0') ?? 0.0));

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.verified_user, color: Colors.indigo),
            SizedBox(width: 10),
            Text(
              'ศูนย์จัดการเอกสารภาษี 3 ประสาน (Tax Document Hub)',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ],
        ),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 1,
        actions: [
          // ตัวเลือกเดือน
          DropdownButton<int>(
            value: _selectedMonth,
            underline: Container(),
            items: List.generate(12, (index) => index + 1)
                .map((m) => DropdownMenuItem(
                    value: m,
                    child: Text(DateFormat('MMMM', 'th')
                        .format(DateTime(2022, m)))))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                setState(() => _selectedMonth = v);
                _loadData();
              }
            },
          ),
          const SizedBox(width: 8),
          // ตัวเลือกปี
          DropdownButton<int>(
            value: _selectedYear,
            underline: Container(),
            items: List.generate(5, (index) => DateTime.now().year - index)
                .map((y) => DropdownMenuItem(value: y, child: Text('${y + 543}')))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                setState(() => _selectedYear = v);
                _loadData();
              }
            },
          ),
          const SizedBox(width: 12),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'โหลดข้อมูลใหม่',
            onPressed: _loadData,
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // แบนเนอร์หัวเรื่อง
                  _buildHeaderBanner(periodTitle),
                  const SizedBox(height: 24),

                  // ── การ์ดที่ 1: ชุดเอกสารดึงเข้าครอบครัว ──
                  _buildFamilyTaxCard(periodTitle),
                  const SizedBox(height: 28),

                  // ── การ์ดที่ 2: ใบรับรองแทนใบเสร็จ (บ.ก.111) ──
                  _buildSubstituteReceiptCard(periodTitle),
                  const SizedBox(height: 28),

                  // ── การ์ดที่ 3: ตรวจสลิปสินค้า (PO Slip Audit) ──
                  _buildPOSlipAuditCard(
                      totalPaidAmount, paidWithSlip, paidWithoutSlip),
                ],
              ),
            ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // แบนเนอร์ด้านบน
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildHeaderBanner(String periodTitle) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF334155)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.shield_outlined,
                color: Color(0xFF38BDF8), size: 30),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'เตรียมเอกสารประกอบกิจการ (ฉบับร่างก่อนจัดตั้งบริษัท/จด VAT)',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0284C7),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('รอบประจำเดือน: $periodTitle',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'เอกสารในหน้านี้เป็นฉบับร่าง ต้องยืนยันผู้จ่าย ผู้รับ วันจ่ายจริง สัญญา และหลักฐานประกอบก่อนใช้งาน ภาษีต้องพิจารณาตามสถานะกิจการและประเภทเงินได้ ไม่ได้รับยกเว้นอัตโนมัติจากอายุหรือการมีสลิป',
                  style: TextStyle(
                      color: Color(0xFF94A3B8), fontSize: 13, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 👨‍👩‍👧‍👦 1. การ์ด: ชุดเอกสารดึงเงินเข้าครอบครัว (Family Tax Pack)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildFamilyTaxCard(String periodTitle) {
    final packages = _getFamilyTaxPackages();
    final totalMonthly =
        packages.fold(0.0, (s, p) => s + (p['grossAmount'] as double));

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.family_restroom,
                            color: Colors.indigo, size: 26),
                        SizedBox(width: 10),
                        Text(
                          '1. แผนเอกสารครอบครัว 5 ท่าน (ไม่ใช่ยอดจ่ายจาก POS)',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'รอบ: $periodTitle | ยอดเบิกจ่ายรวม: ${_f(totalMonthly)} บาท/เดือน (แผนตัวอย่าง ยังไม่ยืนยันการจ่าย)',
                      style:
                          TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.print, size: 18),
                  label: const Text('🖨️ พิมพ์ร่างแผนครอบครัว (5 ท่าน)'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.indigo.shade700,
                    foregroundColor: Colors.white,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => _printMasterFamilyPack(packages),
                ),
              ],
            ),
            const Divider(height: 24),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: packages.length,
              separatorBuilder: (_, __) => const Divider(height: 16),
              itemBuilder: (context, idx) {
                final p = packages[idx];
                final gross = p['grossAmount'] as double;
                return Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: Colors.indigo.shade50,
                      child: Text('${idx + 1}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.indigo)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p['name'],
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 14)),
                          Text(p['role'],
                              style: TextStyle(
                                  color: Colors.grey.shade700, fontSize: 12)),
                          Text(p['type'],
                              style: TextStyle(
                                  color: Colors.blueGrey.shade600, fontSize: 11)),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('ยอดตามแผน: ${_f(gross)} บ.',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                          const Text('ภาษีหัก ณ ที่จ่ายและยอดสุทธิ: รอยืนยัน',
                            style: TextStyle(fontSize: 11, color: Colors.orange)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.print_outlined, size: 16),
                      label: const Text('พิมพ์ร่างใบสำคัญ',
                          style: TextStyle(fontSize: 12)),
                      onPressed: () => _printSingleFamilyVoucher(p),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📝 2. การ์ด: ใบรับรองแทนใบเสร็จรับเงิน (ใบรับรองแทนใบเสร็จ (ร่าง))
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildSubstituteReceiptCard(String periodTitle) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                borderRadius: BorderRadius.circular(10),
              ),
              child:
                  const Icon(Icons.receipt_long, color: Colors.amber, size: 30),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '2. ใบรับรองแทนใบเสร็จรับเงิน (ใบรับรองแทนใบเสร็จ (ร่าง))',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'ใช้สำหรับรายจ่ายเบ็ดเตล็ดหน้าร้าน / ค่าแรงรายวัน / ค่าขนถ่ายของ ที่ร้านค้าหรือผู้รับจ้างไม่สามารถออกใบเสร็จรับเงินได้ ตามระเบียบราชการ',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label:
                  const Text('➕ สร้างและพิมพ์ใบแทนใบเสร็จ (บ.ก.111)'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.amber.shade800,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => _showSubstituteReceiptDialog(),
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 🔍 3. การ์ด: ตรวจสอบสลิปการจ่ายเงินค่าสินค้า (PO Payment Slip Audit)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildPOSlipAuditCard(
      double totalPaidAmount, int paidWithSlip, int paidWithoutSlip) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.receipt, color: Colors.teal, size: 26),
                const SizedBox(width: 10),
                const Text(
                  '3. ตรวจสอบสลิปการจ่ายเงินค่าสินค้า (PO Payment Slip Audit)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const Spacer(),
                Text(
                  'บิลจ่ายแล้ว ${_paidOrders.length} บิล | รวม ${_f(totalPaidAmount)} บาท',
                  style: TextStyle(
                      color: Colors.grey.shade700,
                      fontSize: 13,
                      fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _buildSummaryCard(
                    'มีลิงก์หลักฐานการชำระ',
                    paidWithSlip.toDouble(),
                    Colors.green,
                    Icons.check_circle_outline,
                    subtitle: 'แนบสลิปโอนเงินเรียบร้อย',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildSummaryCard(
                    'ขาดสลิป (ต้องติดตาม)',
                    paidWithoutSlip.toDouble(),
                    paidWithoutSlip > 0 ? Colors.orange.shade800 : Colors.grey,
                    Icons.warning_amber_rounded,
                    subtitle: paidWithoutSlip > 0
                        ? '⚠️ เสี่ยงสรรพากรตัดเป็นรายจ่ายต้องห้าม'
                        : 'ไม่มีบิลตกหล่น',
                  ),
                ),
              ],
            ),
            const Divider(height: 28),
            if (_paidOrders.isEmpty)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24.0),
                  child: Text(
                      'ไม่มีบิลสั่งซื้อที่บันทึกจ่ายเงินในรอบเดือนที่เลือก'),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _paidOrders.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final po = _paidOrders[index];
                  final docNo = po['documentNo']?.toString() ?? '-';
                  final supplier =
                      po['supplierName']?.toString() ?? 'ไม่ระบุซัพพลายเออร์';
                  final amount = double.tryParse(
                          po['totalAmount']?.toString() ?? '0') ??
                      0.0;
                  final paidAt = po['paidAt'] != null
                      ? DateFormat('dd/MM/yyyy HH:mm')
                          .format(DateTime.parse(po['paidAt'].toString()))
                      : '-';
                  final slipUrl = po['slipImageUrl']?.toString();
                  final hasSlip = slipUrl != null && slipUrl.trim().isNotEmpty;
                  final payMethod =
                      po['paymentMethod']?.toString() ?? 'โอนเงิน';

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8.0),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: hasSlip
                              ? Colors.green.shade50
                              : Colors.orange.shade50,
                          child: Icon(
                            hasSlip ? Icons.check : Icons.priority_high,
                            size: 16,
                            color:
                                hasSlip ? Colors.green : Colors.orange.shade800,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(docNo,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13)),
                              Text('จ่ายเมื่อ: $paidAt',
                                  style: TextStyle(
                                      color: Colors.grey.shade600, fontSize: 11)),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(supplier,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13)),
                              Text('วิธีชำระ: $payMethod',
                                  style: TextStyle(
                                      color: Colors.grey.shade600, fontSize: 11)),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            '${_f(amount)} ฿',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13),
                            textAlign: TextAlign.right,
                          ),
                        ),
                        const SizedBox(width: 16),
                        if (hasSlip)
                          ElevatedButton.icon(
                            icon: const Icon(Icons.image, size: 16),
                            label: const Text('ดูสลิป',
                                style: TextStyle(fontSize: 12)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green.shade50,
                              foregroundColor: Colors.green.shade800,
                              elevation: 0,
                            ),
                            onPressed: () => _viewSlipImage(slipUrl, docNo),
                          )
                        else
                          ElevatedButton.icon(
                            icon: const Icon(Icons.upload_file, size: 16),
                            label: const Text('แนบสลิป',
                                style: TextStyle(fontSize: 12)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange.shade700,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () => _attachSlipToPO(
                                int.parse(po['id'].toString()), docNo),
                          ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // ฟังก์ชันพิมพ์และจัดการสลิป
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildSummaryCard(
      String title, double value, Color color, IconData icon,
      {String? subtitle}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.grey.shade700,
                        fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text('${value.toInt()} รายการ',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: color)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style:
                          TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _printSingleFamilyVoucher(Map<String, dynamic> person,
      {DateTime? documentDate}) async {
    final now = documentDate ?? await showDatePicker(context: context,
      initialDate: DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (now == null || !mounted) return;
    final voucherNo =
        'PV-$_selectedYear${_selectedMonth.toString().padLeft(2, '0')}-${person['id']}';

    List<PaymentVoucherItem> items;
    if (person.containsKey('items')) {
      items = person['items'] as List<PaymentVoucherItem>;
    } else {
      items = [
        PaymentVoucherItem(
          description: person['type'],
          amount: person['grossAmount'] as double,
          whtRate: person['whtRate'] as double,
          note: person['note'],
        )
      ];
    }

    try {
      final pdfBytes = await PaymentVoucherPdfGenerator().generate(
        voucherNo: voucherNo,
        date: now,
        payeeName: person['name'],
        payeeIdCard: '',
        payeeAddress: person['address'],
        bankName: person['bankName'],
        bankAccountNo: null,
        items: items,
        note: person['note'],
        payerSignerName: 'นายมิติ สิริอารีย์ (กรรมการผู้จัดการ)',
      );

      await Printing.layoutPdf(
        name: 'ใบสำคัญรับเงิน_${person['name']}.pdf',
        onLayout: (_) => pdfBytes,
      );
    } catch (e) {
      if (mounted) {
        AlertService.show(
            context: context,
            message: 'พิมพ์เอกสารไม่สำเร็จ: $e',
            type: 'error');
      }
    }
  }

  Future<void> _printMasterFamilyPack(
      List<Map<String, dynamic>> packages) async {
    final date = await showDatePicker(context: context, initialDate: DateTime.now(),
      firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (date == null || !mounted) return;
    for (var p in packages) {
      await _printSingleFamilyVoucher(p, documentDate: date);
    }
  }

  Future<void> _showSubstituteReceiptDialog() async {
    final claimantController =
        TextEditingController(text: 'นายมิติ สิริอารีย์');
    final positionController =
        TextEditingController(text: 'กรรมการผู้จัดการ');
    DateTime receiptDate = DateTime.now();

    List<Map<String, dynamic>> items = [
      {
        'desc': TextEditingController(
            text: 'ค่าจ้างขนถ่ายวัสดุลงของชั่วคราว'),
        'amount': TextEditingController(text: '500.00'),
        'reason': TextEditingController(
            text: 'ผู้รับจ้างทั่วไปไม่มีใบเสร็จรับเงิน'),
      }
    ];

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          double total = 0.0;
          for (var itm in items) {
            total += double.tryParse(
                    (itm['amount'] as TextEditingController).text) ??
                0.0;
          }

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.receipt_long, color: Colors.amber),
                SizedBox(width: 8),
                Text('สร้างใบรับรองแทนใบเสร็จรับเงิน (ใบรับรองแทนใบเสร็จ (ร่าง))',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: 580,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: claimantController,
                            decoration: const InputDecoration(
                              labelText: 'ชื่อผู้เบิกจ่ายเงิน (พนักงาน/กรรมการ)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: positionController,
                            decoration: const InputDecoration(
                              labelText: 'ตำแหน่ง',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.calendar_today),
                      label: Text('วันที่รายการ: ${DateFormat('dd/MM/yyyy').format(receiptDate)}'),
                      onPressed: () async {
                        final selected = await showDatePicker(context: ctx,
                          initialDate: receiptDate, firstDate: DateTime(2000), lastDate: DateTime.now());
                        if (selected != null && ctx.mounted) {
                          setDlgState(() => receiptDate = selected);
                        }
                      },
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('รายการรายจ่ายที่ไม่มีใบเสร็จ:',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        TextButton.icon(
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('เพิ่มรายการ'),
                          onPressed: () {
                            setDlgState(() {
                              items.add({
                                'desc': TextEditingController(),
                                'amount': TextEditingController(text: '0.00'),
                                'reason': TextEditingController(
                                    text:
                                        'ผู้รับจ้างทั่วไปไม่มีใบเสร็จรับเงิน'),
                              });
                            });
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...items.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final itm = entry.value;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12.0),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${idx + 1}. ',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller:
                                    itm['desc'] as TextEditingController,
                                decoration: const InputDecoration(
                                  labelText: 'รายละเอียดรายจ่าย',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller:
                                    itm['amount'] as TextEditingController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                decoration: const InputDecoration(
                                  labelText: 'จำนวนเงิน (บาท)',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                onChanged: (_) => setDlgState(() {}),
                              ),
                            ),
                            if (items.length > 1) ...[
                              const SizedBox(width: 8),
                              IconButton(
                                icon: const Icon(Icons.remove_circle,
                                    color: Colors.red),
                                onPressed: () {
                                  setDlgState(() => items.removeAt(idx));
                                },
                              ),
                            ]
                          ],
                        ),
                      );
                    }),
                    const Divider(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('ยอดรวมจ่ายทั้งสิ้น:',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14)),
                        Text('${_f(total)} บาท',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: Colors.amber)),
                      ],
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
              ElevatedButton.icon(
                icon: const Icon(Icons.print, size: 18),
                label: const Text('พิมพ์ร่างใบรับรอง'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.amber.shade800,
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  final voucherItems = items.map((itm) {
                    final desc =
                        (itm['desc'] as TextEditingController).text;
                    final amt = double.tryParse(
                            (itm['amount'] as TextEditingController).text) ??
                        0.0;
                    final rsn =
                        (itm['reason'] as TextEditingController).text;
                    return SubstituteReceiptItem(
                      date: receiptDate,
                      description: desc,
                      amount: amt,
                      reasonNoReceipt: rsn,
                    );
                  }).toList();

                  if (claimantController.text.trim().isEmpty ||
                      positionController.text.trim().isEmpty ||
                      voucherItems.isEmpty || voucherItems.any((item) =>
                        item.description.trim().isEmpty || item.reasonNoReceipt.trim().isEmpty ||
                        !item.amount.isFinite || item.amount <= 0)) {
                    AlertService.show(context: ctx,
                      message: 'กรอกผู้ขอเบิก รายการ เหตุผล และจำนวนเงินมากกว่าศูนย์ให้ครบ',
                      type: 'error');
                    return;
                  }
                  Navigator.pop(ctx);

                  try {
                    final pdfBytes =
                        await SubstituteReceiptPdfGenerator().generate(
                      documentNo:
                          'BK111-$_selectedYear${_selectedMonth.toString().padLeft(2, '0')}-${DateTime.now().microsecondsSinceEpoch}',
                      date: receiptDate,
                      claimantName: claimantController.text,
                      claimantPosition: positionController.text,
                      items: voucherItems,
                      approverName: 'นายมิติ สิริอารีย์ (กรรมการผู้จัดการ)',
                    );
                    await Printing.layoutPdf(
                      name: 'ใบแทนใบเสร็จ_บก111_${claimantController.text}.pdf',
                      onLayout: (_) => pdfBytes,
                    );
                  } catch (e) {
                    if (!mounted) return;
                    AlertService.show(
                        context: this.context,
                        message: 'พิมพ์เอกสารไม่สำเร็จ: $e',
                        type: 'error');
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }

  void _viewSlipImage(String imageUrl, String docNo) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBar(
              title: Text('สลิปการโอนเงิน บิล: $docNo'),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx))
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 550),
                child: Image.file(
                  File(imageUrl),
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Center(
                      child: Text('ไม่สามารถโหลดภาพสลิปได้ (ไฟล์อาจถูกย้าย)')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _attachSlipToPO(int poId, String docNo) async {
    final result = await showDialog<dynamic>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('แนบสลิปการจ่ายเงิน: $docNo'),
        children: [
          SimpleDialogOption(
            onPressed: () async {
              final imageBytes = await Pasteboard.image;
              if (imageBytes != null && ctx.mounted) {
                Navigator.pop(ctx, imageBytes);
              } else if (ctx.mounted) {
                AlertService.show(
                    context: ctx,
                    message: 'ไม่พบรูปภาพในคลิปบอร์ด',
                    type: 'warning');
              }
            },
            child: const Row(
              children: [
                Icon(Icons.content_paste, color: Colors.blueAccent),
                SizedBox(width: 12),
                Text('วางรูปจากคลิปบอร์ด (Ctrl+V)'),
              ],
            ),
          ),
          SimpleDialogOption(
            onPressed: () async {
              final pickRes = await FilePicker.platform.pickFiles(
                type: FileType.custom,
                allowedExtensions: ['jpg', 'png', 'jpeg', 'pdf'],
              );
              if (pickRes != null &&
                  pickRes.files.single.path != null &&
                  ctx.mounted) {
                final file = File(pickRes.files.single.path!);
                final bytes = await file.readAsBytes();
                if (ctx.mounted) Navigator.pop(ctx, bytes);
              }
            },
            child: const Row(
              children: [
                Icon(Icons.file_upload, color: Colors.green),
                SizedBox(width: 12),
                Text('เลือกไฟล์รูปภาพจากเครื่อง'),
              ],
            ),
          ),
        ],
      ),
    );

    if (result != null) {
      final savedUrl =
          await SlipStorageService().processAndStoreSlip(result, docNo);
      await _purchaseRepo.updatePOSlip(poId, savedUrl);
      if (mounted) {
        AlertService.show(
            context: context,
            message: '✅ แนบสลิปเรียบร้อย',
            type: 'success');
        _loadData();
      }
    }
  }
}
