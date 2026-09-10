import 'package:flutter/material.dart';
import '../../services/settings_service.dart';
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
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final settings = SettingsService();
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
                Icon(Icons.volume_up, size: 28, color: Colors.purple),
                SizedBox(width: 10),
                Text('ทดสอบเสียงลำโพงเครื่อง (Voice Test)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ],
            ),
            const Divider(height: 20),
            const Text(
              'เมื่อลูกค้ายืนยันการโอนเงิน (ผ่านจอ ESP32) ระบบจะส่งเสียงภาษาไทยแจ้งเตือนออกลำโพงเครื่องแคชเชียร์ทันที',
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: CustomButton(
                onPressed: () {
                  PaymentVoiceService().speakPaymentReceived(150.0);
                  AlertService.show(
                    context: context,
                    message:
                        '🔊 กำลังส่งเสียงพูด: "ได้รับยอดเงิน 150 บาท แล้วค่ะ" ออกลำโพง...',
                    type: 'info',
                  );
                },
                icon: Icons.volume_up,
                label: '🔊 กดทดสอบเสียงพูดลำโพง (TTS 150 บาท)',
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
