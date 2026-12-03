import 'package:flutter/material.dart';
import '../../services/settings_service.dart';
import '../../services/local_settings_service.dart';
import '../../services/alert_service.dart';
import '../../services/payment_voice_service.dart';
import '../../widgets/common/custom_buttons.dart';
import '../../widgets/common/custom_text_field.dart';
import '../../widgets/common/settings_section_header.dart';
import '../../models/product.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../pos/pos_state_manager.dart';
import '../products/product_multi_selection_dialog.dart';

// ── Part files ────────────────────────────────────────────────────────────────
part 'general_settings/widgets/policy_settings_card.dart';
part 'general_settings/widgets/point_settings_card.dart';
part 'general_settings/widgets/security_settings_card.dart';

class GeneralSettingsScreen extends ConsumerStatefulWidget {
  const GeneralSettingsScreen({super.key});

  @override
  ConsumerState<GeneralSettingsScreen> createState() => _GeneralSettingsScreenState();
}

class _GeneralSettingsScreenState extends ConsumerState<GeneralSettingsScreen> {
  // ── Policy State ──────────────────────────────────────────────────────────
  double _vatRate = 7.0;
  double _memberDiscountRate = 0.0;
  bool _allowPosPriceEdit = false;
  bool _allowNegativeStock = true;
  bool _enableWarehouseAutoTag = true;
  String _roundingMode = 'none';
  String _itemDiscountMode = 'per_item';

  // ── Security State ────────────────────────────────────────────────────────
  String _adminPin = '1234';
  bool _requireAdminForVoid = false;
  bool _requireAdminForStockAdjust = false;

  // ── Point State ───────────────────────────────────────────────────────────
  bool _pointEnabled = false;
  String _pointCalcType = 'price';
  final TextEditingController _pointPriceRateCtrl =
      TextEditingController(text: '100');
  bool _pointAfterDiscount = false;
  final TextEditingController _pointRedemptionRateCtrl =
      TextEditingController(text: '10');

  // ── Tax Invoice Numbering State ───────────────────────────────────────────
  final TextEditingController _taxBookCtrl = TextEditingController(text: '5');
  final TextEditingController _taxSeqCtrl = TextEditingController(text: '3');
  final TextEditingController _taxMaxCtrl = TextEditingController(text: '100');

  // ── Voice Notification State (Local to this machine) ───────────────────────
  bool _paymentVoiceEnabled = false;
  bool _checkoutVoiceEnabled = true;

  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _pointPriceRateCtrl.dispose();
    _pointRedemptionRateCtrl.dispose();
    _taxBookCtrl.dispose();
    _taxSeqCtrl.dispose();
    _taxMaxCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final settings = SettingsService();

    // Voice Notification (Local to this machine)
    bool voiceEnabled = settings.paymentVoiceAlertEnabled;
    if (!voiceEnabled) {
      voiceEnabled = await LocalSettingsService().getPaymentVoiceAlertEnabled();
      if (voiceEnabled) {
        await settings.setPaymentVoiceAlertEnabled(true);
      }
    }
    final checkoutVoiceEnabled =
        await LocalSettingsService().getCheckoutVoiceEnabled();
    await settings.setCheckoutVoiceEnabled(checkoutVoiceEnabled);

    if (!mounted) return;
    setState(() {
      // Policy
      _vatRate = settings.vatRate;
      _memberDiscountRate = settings.memberDiscountRate;
      _allowPosPriceEdit = settings.getBool('allow_pos_price_edit', defaultValue: false);
      _allowNegativeStock = settings.allowNegativeStock;
      _enableWarehouseAutoTag = settings.enableWarehouseAutoTag;
      _roundingMode = settings.roundingMode;
      _itemDiscountMode = settings.itemDiscountMode;
      // Security
      _adminPin = settings.adminPin;
      _requireAdminForVoid = settings.requireAdminForVoid;
      _requireAdminForStockAdjust = settings.requireAdminForStockAdjust;
      // Points
      _pointEnabled = settings.pointEnabled;
      _pointCalcType = settings.pointCalcType;
      _pointPriceRateCtrl.text = settings.pointPriceRate.toStringAsFixed(0);
      _pointAfterDiscount = settings.pointAfterDiscount;
      _pointRedemptionRateCtrl.text = settings.pointRedemptionRate.toStringAsFixed(0);
      // Tax Invoice Numbering
      _taxBookCtrl.text = settings.getInt('tax_invoice_book_number', defaultValue: 5).toString();
      _taxSeqCtrl.text = settings.getInt('tax_invoice_seq_number', defaultValue: 3).toString();
      _taxMaxCtrl.text = settings.getInt('tax_invoice_max_per_book', defaultValue: 100).toString();
      _paymentVoiceEnabled = voiceEnabled;
      _checkoutVoiceEnabled = checkoutVoiceEnabled;
      _isLoading = false;
    });
  }

  Future<void> _saveSettings() async {
    final settings = SettingsService();
    // Policy
    await settings.set('vat_rate', _vatRate);
    await settings.set('member_discount_rate', _memberDiscountRate);
    await settings.set('allow_pos_price_edit', _allowPosPriceEdit);
    await settings.set('allow_negative_stock', _allowNegativeStock);
    await settings.set('enable_warehouse_auto_tag', _enableWarehouseAutoTag);
    await settings.set('rounding_mode', _roundingMode);
    await settings.set('item_discount_mode', _itemDiscountMode);
    // Security
    await settings.set('admin_pin', _adminPin);
    await settings.set('require_admin_for_void', _requireAdminForVoid);
    await settings.set('require_admin_for_stock_adjust', _requireAdminForStockAdjust);
    // Points
    await settings.set('point_enabled', _pointEnabled);
    await settings.set('point_calc_type', _pointCalcType);
    await settings.set('point_price_rate', double.tryParse(_pointPriceRateCtrl.text) ?? 100);
    await settings.set('point_after_discount', _pointAfterDiscount);
    await settings.set('point_redemption_rate', double.tryParse(_pointRedemptionRateCtrl.text) ?? 10);
    // Tax Invoice Numbering
    await settings.set('tax_invoice_book_number', int.tryParse(_taxBookCtrl.text) ?? 5);
    await settings.set('tax_invoice_seq_number', int.tryParse(_taxSeqCtrl.text) ?? 3);
    await settings.set('tax_invoice_max_per_book', int.tryParse(_taxMaxCtrl.text) ?? 100);
    // Voice Notification (Local to this machine)
    await settings.setPaymentVoiceAlertEnabled(_paymentVoiceEnabled);
    await settings.setCheckoutVoiceEnabled(_checkoutVoiceEnabled);

    if (mounted) {
      try {
        ref.read(posProvider.notifier).refreshGeneralSettings();
      } catch (_) {
        // Ignored if Provider is not found (e.g. testing)
      }
      AlertService.show(
        context: context,
        message: 'บันทึกการตั้งค่าแล้ว (Saved Globally)',
        type: 'success',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ตั้งค่าทั่วไป (General Policy)')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                // ── Policy & Rounding ─────────────────────────────────────
                _buildPolicyCard(),
                const SizedBox(height: 10),
                _buildRoundingCard(),

                // ── Tax Invoice Numbering ─────────────────────────────────
                const SizedBox(height: 20),
                const SettingsSectionHeader(
                  title: 'การรันเลขที่ใบกำกับภาษีเต็มรูป (Full Tax Invoice)',
                  icon: Icons.receipt_long,
                  color: Colors.indigo,
                ),
                _buildTaxInvoiceCard(),

                // ── Point System ──────────────────────────────────────────
                const SizedBox(height: 20),
                const SettingsSectionHeader(
                  title: 'ระบบแต้มสะสม (Point System)',
                  icon: Icons.stars,
                  color: Colors.amber,
                ),
                _buildPointRedemptionCard(),
                const SizedBox(height: 10),
                _buildPointAccumulationCard(),

                // ── Voice Notification Test ──────────────────────────────────
                const SizedBox(height: 20),
                const SettingsSectionHeader(
                  title: 'ระบบเสียงแจ้งเตือนเงินโอน (Voice Notification)',
                  icon: Icons.record_voice_over,
                  color: Colors.purple,
                ),
                _buildVoiceTestCard(),

                // ── Security ──────────────────────────────────────────────
                const SizedBox(height: 20),
                const SettingsSectionHeader(
                  title: 'ความปลอดภัย (Security Settings)',
                  icon: Icons.security,
                  color: Colors.red,
                ),
                _buildSecurityCard(),

                const SizedBox(height: 30),
              ],
            ),
    );
  }

  Widget _buildTaxInvoiceCard() {
    final int book = int.tryParse(_taxBookCtrl.text) ?? 5;
    final int seq = int.tryParse(_taxSeqCtrl.text) ?? 3;
    final int max = int.tryParse(_taxMaxCtrl.text) ?? 100;
    int nextBook = book;
    int nextSeq = seq + 1;
    if (nextSeq > max) {
      nextBook = book + 1;
      nextSeq = 1;
    }
    final nextNumberStr = '${nextBook.toString().padLeft(2, '0')}-${nextSeq.toString().padLeft(3, '0')}';

    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'กำหนดลำดับเลขที่เอกสาร',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.indigo.shade200),
                  ),
                  child: Text(
                    'ใบถัดไปที่จะออก: $nextNumberStr (เล่มที่ ${nextBook.toString().padLeft(2, '0')} เลขที่ ${nextSeq.toString().padLeft(3, '0')})',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.indigo.shade900,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: CustomTextField(
                    controller: _taxBookCtrl,
                    label: 'เล่มที่ (Book Number)',
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: CustomTextField(
                    controller: _taxSeqCtrl,
                    label: 'ลำดับล่าสุดที่ใช้แล้ว (Last Sequence Used)',
                    hint: 'เช่น ใส่ 3 เพื่อให้ออกใบถัดไปเป็น 004',
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: CustomTextField(
                    controller: _taxMaxCtrl,
                    label: 'จำนวนแผ่นสูงสุดต่อเล่ม (Max/Book)',
                    hint: 'ค่ามาตรฐาน: 100 แผ่น/เล่ม',
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: CustomButton(
                label: 'บันทึกเลขที่ใบกำกับภาษี',
                icon: Icons.save,
                onPressed: _saveSettings,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVoiceTestCard() {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.record_voice_over, size: 28, color: Colors.purple),
                SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'เสียงขานยอดและแจ้งเตือนเงินเข้า (Voice Assistant)',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'ตั้งค่าเฉพาะเครื่องนี้ (Local Setting) แต่ละเครื่องแคชเชียร์เปิดหรือปิดแยกกันได้',
                        style: TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'เปิดเสียงขานยอดเมื่อกดคิดเงิน (Checkout & Discount Voice)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              subtitle: Text(
                _checkoutVoiceEnabled
                    ? 'เปิดใช้งาน (Default): ขาน "ยอดชำระ [ยอดเงิน] ค่ะ" และเมื่อใช้แต้ม/คูปองจะขาน "มีส่วนลด [ส่วนลด] ยอดชำระที่เหลือ [คงเหลือ] ค่ะ"'
                    : 'ปิดเสียงขานยอดเมื่อเปิดหน้าชำระเงินสำหรับเครื่องนี้',
                style: TextStyle(
                  color: _checkoutVoiceEnabled ? Colors.teal.shade700 : Colors.grey.shade600,
                  fontSize: 13,
                ),
              ),
              value: _checkoutVoiceEnabled,
              activeTrackColor: Colors.teal.shade300,
              onChanged: (val) async {
                setState(() {
                  _checkoutVoiceEnabled = val;
                });
                await SettingsService().setCheckoutVoiceEnabled(val);
                if (mounted) {
                  AlertService.show(
                    context: context,
                    message: val
                        ? '🔊 เปิดใช้งานเสียงขานยอดเมื่อกดคิดเงินสำหรับเครื่องนี้แล้ว'
                        : '🔇 ปิดเสียงขานยอดเมื่อกดคิดเงินสำหรับเครื่องนี้แล้ว',
                    type: val ? 'success' : 'info',
                  );
                }
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: CustomButton(
                      onPressed: () {
                        PaymentVoiceService().speakCheckoutTotal(1200.0, force: true);
                        AlertService.show(
                          context: context,
                          message: '🔊 ทดสอบเสียงขานยอด: "ยอดชำระ หนึ่งพันสองร้อยบาท ค่ะ"',
                          type: 'info',
                        );
                      },
                      icon: Icons.campaign,
                      label: 'ทดสอบขานยอด (1,200)',
                      type: ButtonType.primary,
                      backgroundColor: Colors.teal.shade600,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: CustomButton(
                      onPressed: () {
                        PaymentVoiceService().speakDiscountAndRemaining(100.0, 1100.0, force: true);
                        AlertService.show(
                          context: context,
                          message:
                              '🔊 ทดสอบเสียงส่วนลด: "มีส่วนลด หนึ่งร้อยบาท ยอดชำระที่เหลือ หนึ่งพันหนึ่งร้อยบาท ค่ะ"',
                          type: 'info',
                        );
                      },
                      icon: Icons.discount,
                      label: 'ทดสอบส่วนลด (ลด 100 เหลือ 1,100)',
                      type: ButtonType.primary,
                      backgroundColor: Colors.indigo.shade600,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 28),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'เปิดเสียงพูดภาษาไทยเมื่อเงินเข้า (Payment Voice Alert)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              subtitle: Text(
                _paymentVoiceEnabled
                    ? 'เมื่อมีเงินเข้า ระบบจะสังเคราะห์เสียง "ได้รับเงิน [ยอดเงิน] เรียบร้อยแล้วค่ะ" ออกลำโพงเครื่องนี้'
                    : 'ปิดเสียงพูด (Default: แสดงเฉพาะป้ายแจ้งเตือนสีเขียวบนหน้าจอแคชเชียร์ ไม่ส่งเสียงรบกวน)',
                style: TextStyle(
                  color: _paymentVoiceEnabled ? Colors.green.shade700 : Colors.grey.shade600,
                  fontSize: 13,
                ),
              ),
              value: _paymentVoiceEnabled,
              activeTrackColor: Colors.purple.shade300,
              onChanged: (val) async {
                setState(() {
                  _paymentVoiceEnabled = val;
                });
                await SettingsService().setPaymentVoiceAlertEnabled(val);
                if (mounted) {
                  AlertService.show(
                    context: context,
                    message: val
                        ? '🔊 เปิดใช้งานเสียงพูดเตือนเงินเข้าสำหรับเครื่องนี้แล้ว'
                        : '🔇 ปิดเสียงพูดเตือนเงินเข้าสำหรับเครื่องนี้แล้ว (แสดงเฉพาะป้ายเตือนบนจอ)',
                    type: val ? 'success' : 'info',
                  );
                }
              },
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: CustomButton(
                onPressed: () {
                  PaymentVoiceService().speakPaymentReceived(1200.0, force: true);
                  AlertService.show(
                    context: context,
                    message:
                        '🔊 กำลังทดสอบเสียงพูด: "ได้รับเงิน หนึ่งพันสองร้อยบาท เรียบร้อยแล้วค่ะ" ออกลำโพง...',
                    type: 'info',
                  );
                },
                icon: Icons.volume_up,
                label: '🔊 กดทดสอบเสียงพูดลำโพง (TTS เงินเข้า 1,200 บาท)',
                type: ButtonType.primary,
                backgroundColor: Colors.purple.shade600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
