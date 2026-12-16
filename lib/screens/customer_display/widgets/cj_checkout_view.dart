import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../customer_display_provider.dart';
import '../../../theme/app_theme.dart';

/// หน้าสรุปคิดเงินฝั่งลูกค้า (Customer Display) สไตล์ CJ รองรับสลับโทนสีตาม Theme Preset
/// แสดงทันทีเมื่อแคชเชียร์กดคิดเงิน (ไม่ว่าจะเลือกเงินสดหรือ QR) และตอนชำระเงินสำเร็จ
class CjCheckoutView extends StatelessWidget {
  final CustomerDisplayState state;
  final CustomerDisplayPalette palette;
  final String? shopName;
  final String? shopPhone;
  final String? staticQrBase64;
  final String? bankName;
  final String? bankAccount;
  final String? bankAccountName;
  final bool showLineOa;
  final String? lineOaQrBase64;
  final String? lineOaUrl;
  final String? lineOaId;

  const CjCheckoutView({
    super.key,
    required this.state,
    required this.palette,
    required this.shopName,
    required this.shopPhone,
    required this.staticQrBase64,
    required this.bankName,
    required this.bankAccount,
    required this.bankAccountName,
    this.showLineOa = true,
    this.lineOaQrBase64,
    this.lineOaUrl,
    this.lineOaId,
  });

  @override
  Widget build(BuildContext context) {
    final String displayShopName =
        (shopName != null && shopName!.trim().isNotEmpty)
            ? shopName!.trim()
            : 'ร้านส.บริการ ท่าข้าม';

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── แถบซ้าย (Left Banner Strip ~22% สไตล์ CJ โทนเขียว-เหลือง) ──
          Expanded(
            flex: 22,
            child: _buildLeftBanner(displayShopName),
          ),

          // ── พื้นที่หลักด้านขวา (~78% สรุปยอด + ตารางสมาชิก + THAI QR) ──
          Expanded(
            flex: 78,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeaderBar(),
                _buildSummaryInfoStrip(),
                Expanded(
                  child: state.mode == CustomerDisplayMode.success
                      ? _buildSuccessCenter(displayShopName)
                      : _buildPaymentQrCenter(displayShopName),
                ),
                _buildFooterBar(displayShopName),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // 1. แถบซ้าย: QR เพิ่มเพื่อน LINE สมาชิก + ป้ายร้านโทนเขียว-เหลือง
  // ═══════════════════════════════════════════════════════════════
  Widget _buildLeftBanner(String displayShopName) {
    final bool hasLineQr = showLineOa &&
        ((lineOaQrBase64 != null && lineOaQrBase64!.isNotEmpty) ||
            (lineOaUrl != null && lineOaUrl!.isNotEmpty));

    return Container(
      decoration: BoxDecoration(
        color: palette.cjSidebarBg,
        border: Border(
          right: BorderSide(color: palette.cjSidebarBorder, width: 1.5),
        ),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── บล็อกบน: การ์ด QR สมาชิก ("สมาชิก คุ้มกว่า สแกนเลย") ──
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF065F46), Color(0xFF047857)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF065F46).withValues(alpha: 0.18),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // กรอบขาวใส่ QR LINE OA
                Container(
                  width: 128,
                  height: 128,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: hasLineQr
                      ? (lineOaQrBase64 != null && lineOaQrBase64!.isNotEmpty
                          ? Image.memory(
                              base64Decode(lineOaQrBase64!),
                              fit: BoxFit.contain,
                            )
                          : QrImageView(
                              data: lineOaUrl!,
                              backgroundColor: Colors.white,
                              padding: EdgeInsets.zero,
                            ))
                      : const Center(
                          child: Icon(
                            Icons.qr_code_2,
                            size: 84,
                            color: Color(0xFF047857),
                          ),
                        ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'สมาชิก',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
                const Text(
                  'คุ้มกว่า',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFFFDE047),
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 2),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'สแกนเลย',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (lineOaId != null && lineOaId!.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'LINE: ${lineOaId!.trim()}',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFD1FAE5),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // ── บล็อกล่าง: แบนเนอร์ร้านตามโทนสีธีม ──
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: palette.cjStoreCardGradient,
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: palette.cjStoreCardBorder, width: 1.5),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(
                  width: 190,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          color: palette.cjStoreIconBg,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.storefront_rounded,
                          color: palette.cjStoreIconColor,
                          size: 34,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        displayShopName,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.cjStoreTitleColor,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'สะสมแต้มทุกยอดซื้อ\nรับส่วนลด & สิทธิพิเศษ',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFF374151),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: palette.cjNoticeBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: palette.cjNoticeBorder),
                        ),
                        child: Text(
                          'กรุณาตรวจสอบยอดชำระ\nและรับใบเสร็จทุกครั้ง',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.cjNoticeText,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // 2. แถบ Header ใหญ่ด้านบน: "ยอดที่ต้องชำระ" โทนเขียวเข้มมรกต + เหลืองทอง
  // ═══════════════════════════════════════════════════════════════
  Widget _buildHeaderBar() {
    final bool isSuccess = state.mode == CustomerDisplayMode.success;
    final double displayAmount =
        (!isSuccess && state.qrAmount > 0) ? state.qrAmount : state.total;
    final fmt = NumberFormat('#,##0.00');

    return Container(
      height: 96,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: palette.cjHeaderGradient,
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        border: Border(
          bottom: BorderSide(color: palette.cjHeaderBottomBorder, width: 4),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isSuccess) ...[
                Icon(
                  Icons.check_circle_rounded,
                  color: palette.cjHeaderAmountText,
                  size: 38,
                ),
                const SizedBox(width: 12),
              ],
              Text(
                isSuccess ? 'ชำระเงินเรียบร้อย' : 'ยอดที่ต้องชำระ',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
          const SizedBox(width: 20),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                fmt.format(displayAmount),
                style: TextStyle(
                  color: palette.cjHeaderAmountText,
                  fontSize: 54,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.5,
                  shadows: const [
                    Shadow(
                      color: Color(0x55000000),
                      offset: Offset(0, 2),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // 3. ตารางข้อมูลสรุป 2 คอลัมน์ใต้ Header (ยอดก่อนลด / ส่วนลด | สมาชิก / แต้ม)
  // ═══════════════════════════════════════════════════════════════
  Widget _buildSummaryInfoStrip() {
    final moneyFmt = NumberFormat('#,##0.00');
    final pointFmt = NumberFormat('#,##0');

    final double effectiveSubTotal =
        state.subTotal > 0 ? state.subTotal : (state.total + state.discount);
    final String displayMember =
        (state.customerName != null && state.customerName!.trim().isNotEmpty)
            ? state.customerName!.trim()
            : 'ลูกค้าทั่วไป';
    final String displayPoints = state.customerPoints != null
        ? pointFmt.format(state.customerPoints!)
        : '-';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: palette.cjInfoBorder, width: 1.5),
        ),
      ),
      child: Row(
        children: [
          // คอลัมน์ซ้าย: ยอดก่อนหักส่วนลด & ส่วนลด/โปรโมชั่น
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildInfoRow(
                  label: 'ยอดรวมก่อนหักส่วนลด',
                  value: moneyFmt.format(effectiveSubTotal),
                  valueColor: const Color(0xFF1E293B),
                ),
                const SizedBox(height: 8),
                _buildInfoRow(
                  label: 'ยอดรวมส่วนลด/โปรโมชั่น',
                  value: moneyFmt.format(state.discount),
                  valueColor: state.discount > 0
                      ? palette.cjDiscountHighlight
                      : const Color(0xFF475569),
                ),
              ],
            ),
          ),

          // เส้นคั่นแนวตั้งกลางตาราง
          Container(
            width: 1.5,
            height: 64,
            margin: const EdgeInsets.symmetric(horizontal: 28),
            color: palette.cjInfoBorder,
          ),

          // คอลัมน์ขวา: ชื่อสมาชิก & แต้มสะสมคงเหลือ
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildInfoRow(
                  label: 'ชื่อสมาชิก',
                  value: displayMember,
                  valueColor: const Color(0xFF1E293B),
                ),
                const SizedBox(height: 8),
                _buildInfoRow(
                  label: 'แต้มสะสมคงเหลือ',
                  value: displayPoints,
                  valueColor: state.customerPoints != null
                      ? palette.cjPointsHighlight
                      : const Color(0xFF64748B),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow({
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w500,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // 4. พื้นที่โล่งตรงกลาง (โหมดคิดเงิน): การ์ด THAI QR PAYMENT ใหญ่สะอาดตา
  // ═══════════════════════════════════════════════════════════════
  Widget _buildPaymentQrCenter(String displayShopName) {
    final moneyFmt = NumberFormat('#,##0.00');
    final bool hasDynamicQr =
        state.qrData != null && state.qrData!.trim().isNotEmpty;
    final bool hasStaticQr =
        staticQrBase64 != null && staticQrBase64!.trim().isNotEmpty;
    final bool hasBankInfo = (bankName != null && bankName!.trim().isNotEmpty) ||
        (bankAccount != null && bankAccount!.trim().isNotEmpty);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 420,
                  maxHeight: 450,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFFCBD5E1),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // แถบหัวการ์ด THAI QR PAYMENT มาตรฐาน
                      Container(
                        height: 46,
                        width: double.infinity,
                        color: const Color(0xFF1E3A5F),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: const Icon(
                                Icons.qr_code_2,
                                color: Color(0xFF1E3A5F),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Text(
                              'THAI QR PAYMENT',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.0,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // พื้นที่วาง QR Code
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(26, 20, 26, 12),
                          child: hasDynamicQr
                              ? AspectRatio(
                                  aspectRatio: 1,
                                  child: QrImageView(
                                    data: state.qrData!,
                                    backgroundColor: Colors.white,
                                    padding: EdgeInsets.zero,
                                  ),
                                )
                              : hasStaticQr
                                  ? AspectRatio(
                                      aspectRatio: 1,
                                      child: Image.memory(
                                        base64Decode(staticQrBase64!),
                                        fit: BoxFit.contain,
                                      ),
                                    )
                                  : _buildBankFallbackBox(),
                        ),
                      ),

                      // ชื่อร้าน + ชื่อบัญชี/เลขบัญชี ด้านล่าง QR
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              displayShopName,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: palette.cjShopNameColor,
                              ),
                            ),
                            if (bankAccountName != null &&
                                bankAccountName!.trim().isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                bankAccountName!.trim(),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF475569),
                                ),
                              ),
                            ],
                            if (hasBankInfo) ...[
                              const SizedBox(height: 2),
                              Text(
                                [
                                  if (bankName != null &&
                                      bankName!.trim().isNotEmpty)
                                    bankName!.trim(),
                                  if (bankAccount != null &&
                                      bankAccount!.trim().isNotEmpty)
                                    bankAccount!.trim(),
                                ].join(' • '),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF64748B),
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // แสดงแถบรับเงิน/เงินทอนแบบกะทัดรัด หากแคชเชียร์คีย์ยอดเงินสดแล้วมีเงินทอน
          if (state.change > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
              decoration: BoxDecoration(
                color: palette.cjChangePillBg,
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: palette.cjChangePillBorder, width: 1.5),
              ),
              child: Text(
                'รับเงิน ฿${moneyFmt.format(state.received)}  •  เงินทอน ฿${moneyFmt.format(state.change)}',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: palette.cjChangePillText,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBankFallbackBox() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: palette.cjBankFallbackBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.cjBankFallbackBorder),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.account_balance_rounded,
            size: 56,
            color: palette.cjBankFallbackIcon,
          ),
          const SizedBox(height: 10),
          Text(
            'ชำระเงินสด หรือโอนเข้าบัญชีร้าน',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: palette.cjShopNameColor,
            ),
          ),
          if (bankAccount != null && bankAccount!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              bankAccount!.trim(),
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1E293B),
                letterSpacing: 1.2,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // 5. พื้นที่โล่งตรงกลาง (โหมดชำระเงินสำเร็จ): การ์ดรับเงิน / เงินทอนชัดเจน
  // ═══════════════════════════════════════════════════════════════
  Widget _buildSuccessCenter(String displayShopName) {
    final moneyFmt = NumberFormat('#,##0.00');

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 32),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF34D399), width: 2),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF047857).withValues(alpha: 0.10),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 480,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: const BoxDecoration(
                        color: Color(0xFFECFDF5),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_circle_rounded,
                        color: Color(0xFF059669),
                        size: 56,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'ชำระเงินสำเร็จ ขอบคุณที่ใช้บริการ',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF065F46),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      displayShopName,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Divider(color: Color(0xFFD1FAE5), thickness: 1.5),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'รับเงิน',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF475569),
                          ),
                        ),
                        Text(
                          '฿${moneyFmt.format(state.received)}',
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF9C3),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFFBBF24),
                          width: 1.5,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'เงินทอน',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF92400E),
                            ),
                          ),
                          Text(
                            '฿${moneyFmt.format(state.change)}',
                            style: const TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF065F46),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // 6. แถบล่างสุด (Footer Bar)
  // ═══════════════════════════════════════════════════════════════
  Widget _buildFooterBar(String displayShopName) {
    final bool hasPhone = shopPhone != null && shopPhone!.trim().isNotEmpty;
    final String footerText = hasPhone
        ? 'ขอบคุณที่ใช้บริการ $displayShopName  •  ติดต่อสอบถาม / แนะนำบริการ โทร ${shopPhone!.trim()}'
        : 'ขอบคุณที่ใช้บริการ $displayShopName  •  สินค้าครบ ราคาคุ้มค่า บริการด้วยใจ';

    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(
        color: Color(0xFFF1F5F9),
        border: Border(
          top: BorderSide(color: Color(0xFFE2E8F0), width: 1),
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        footerText,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: Color(0xFF334155),
        ),
      ),
    );
  }
}
