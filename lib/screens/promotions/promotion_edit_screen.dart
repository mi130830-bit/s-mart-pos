import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/promotion.dart';
import '../products/product_multi_selection_dialog.dart';
import 'controllers/promotion_edit_controller.dart';

class PromotionEditScreen extends ConsumerStatefulWidget {
  final Promotion? promotion;
  const PromotionEditScreen({super.key, this.promotion});

  @override
  ConsumerState<PromotionEditScreen> createState() =>
      _PromotionEditScreenState();
}

class _PromotionEditScreenState extends ConsumerState<PromotionEditScreen> {
  @override
  void initState() {
    super.initState();
    ref.read(promotionEditProvider.notifier).initialize(widget.promotion);
  }

  Future<void> _selectProducts(bool isCondition) async {
    final state = ref.read(promotionEditProvider);
    final controller = ref.read(promotionEditProvider.notifier);

    final initialIds =
        isCondition ? state.conditionProductIds : state.rewardProductIds;
    final result = await showDialog<List<int>>(
      context: context,
      builder: (ctx) =>
          ProductMultiSelectionDialog(initialSelectedIds: initialIds),
    );

    if (result != null) {
      if (isCondition) {
        await controller.setConditionProductIds(result);
      } else {
        await controller.setRewardProductIds(result);
      }
    }
  }

  Future<void> _save() async {
    final controller = ref.read(promotionEditProvider.notifier);
    final success = await controller.save();
    if (success && mounted) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(promotionEditProvider);
    final controller = ref.read(promotionEditProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.promotion == null
            ? 'สร้างโปรโมชันใหม่ (เลือกสูตรง่ายๆ)'
            : 'แก้ไขโปรโมชัน: ${widget.promotion!.name}'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: ElevatedButton.icon(
              onPressed: state.isSaving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green.shade700,
                foregroundColor: Colors.white,
              ),
              icon: state.isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.save, size: 18),
              label: const Text('บันทึกโปรโมชัน',
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          )
        ],
      ),
      body: Form(
        key: controller.formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (state.errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.red.shade300),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: Colors.red.shade700),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        state.errorMessage!,
                        style: TextStyle(
                            color: Colors.red.shade800,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // ── 1. เลือกสูตรโปรโมชัน (4 การ์ดใหญ่ กดง่าย) ───────────────────────
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('1. เลือกรูปแบบโปรโมชัน',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth >= 900 ? 4 : 2;
                        final spacing = 10.0;
                        final cardWidth =
                            (constraints.maxWidth - spacing * (cols - 1)) /
                                cols;
                        return Wrap(
                          spacing: spacing,
                          runSpacing: spacing,
                          children: PromoPreset.values.map((preset) {
                            final selected = state.preset == preset;
                            return SizedBox(
                              width: cardWidth,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => controller.setPreset(preset),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? Colors.pink.shade50
                                        : Colors.grey.shade50,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: selected
                                          ? Colors.pink.shade600
                                          : Colors.grey.shade300,
                                      width: selected ? 2 : 1,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            _presetIcon(preset),
                                            size: 20,
                                            color: selected
                                                ? Colors.pink.shade700
                                                : Colors.grey.shade700,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              preset.title,
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14,
                                                color: selected
                                                    ? Colors.pink.shade900
                                                    : Colors.black87,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        preset.subtitle,
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            color: Colors.grey.shade700),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: controller.nameCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'ชื่อโปรโมชัน (แสดงในใบเสร็จและหน้าขาย)',
                        hintText: _nameHint(state.preset),
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.campaign_outlined),
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty)
                              ? 'กรุณากรอกชื่อโปรโมชัน'
                              : null,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // ── 2. ตั้งค่าเงื่อนไข & ส่วนลด/ของแถม ──────────────────────────────
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('2. กำหนดสินค้าและเงื่อนไขโปรโมชัน',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    _buildRuleSection(state, controller),
                    const SizedBox(height: 14),
                    // Live plain-Thai preview box
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.blue.shade200),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.visibility,
                              size: 18, color: Colors.blue.shade800),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'สรุปเงื่อนไข: ${controller.buildLiveSummaryPreview()}',
                              style: TextStyle(
                                color: Colors.blue.shade900,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // ── 3. การใช้ร่วมกับโปรโมชันอื่น (Stacking Rules) ─────────────────────
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('3. การใช้ร่วมกับโปรโมชันอื่นในบิลเดียวกัน',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(
                      'หมายเหตุ: ระบบจะหักส่วนลด/ของแถมระดับสินค้าออกก่อน แล้วค่อยนำยอดสุทธิที่เหลือไปเช็คเกณฑ์ "ซื้อครบ X บาท"',
                      style:
                          TextStyle(fontSize: 12, color: Colors.grey.shade700),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('ห้ามร่วมกับโปรอื่น (ใช้โปรเดียว)'),
                          selected: state.stackMode == 'exclusive',
                          onSelected: (_) =>
                              controller.setStackMode('exclusive'),
                        ),
                        ChoiceChip(
                          label: const Text('ใช้ร่วมกับโปรอื่นได้ทั้งหมด'),
                          selected: state.stackMode == 'stack_all',
                          onSelected: (_) =>
                              controller.setStackMode('stack_all'),
                        ),
                        ChoiceChip(
                          label: const Text('เลือกร่วมเฉพาะโปรที่ระบุ'),
                          selected: state.stackMode == 'stack_selected',
                          onSelected: (_) =>
                              controller.setStackMode('stack_selected'),
                        ),
                      ],
                    ),
                    if (state.stackMode == 'stack_selected') ...[
                      const SizedBox(height: 12),
                      if (state.otherPromotions.isEmpty)
                        Text('ยังไม่มีโปรโมชันอื่นในระบบให้เลือก',
                            style: TextStyle(color: Colors.grey.shade600))
                      else
                        Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade300),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            children: state.otherPromotions.map((other) {
                              final checked =
                                  state.stackWithIds.contains(other.id);
                              final otherIsExclusive =
                                  other.stackMode == 'exclusive';
                              return CheckboxListTile(
                                dense: true,
                                value: checked,
                                onChanged: (val) => controller.toggleStackWithId(
                                    other.id, val ?? false),
                                title: Text(other.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                subtitle: Text(
                                  otherIsExclusive
                                      ? '⚠️ โปรนี้ตั้งไว้ว่า "ห้ามร่วมกับโปรอื่น" อยู่ (ต้องไปเปิดให้ร่วมได้ด้วยถึงจะซ้อนกัน)'
                                      : (other.stackMode == 'stack_all'
                                          ? '✅ เปิดให้ร่วมกับโปรอื่นได้'
                                          : '🔗 ร่วมเฉพาะโปรที่ระบุ'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: otherIsExclusive
                                        ? Colors.orange.shade800
                                        : Colors.green.shade700,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // ── 4. ตั้งค่าเพิ่มเติม (พับไว้เป็นค่าเริ่มต้น ไม่เกะกะ) ──────────────────
            Card(
              child: ExpansionTile(
                title: const Text(
                  '4. ตั้งค่าเพิ่มเติม (วันที่, เวลา, เฉพาะสมาชิก, ลำดับความสำคัญ)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  'ไม่ระบุ = ใช้ได้ทุกวัน ตลอดเวลา สำหรับลูกค้าทุกคน',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: controller.priorityCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Priority (เลขมากคำนวณก่อน)',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: CheckboxListTile(
                          title: const Text('เฉพาะสมาชิก (Member Only)'),
                          value: state.memberOnly,
                          onChanged: (v) =>
                              controller.setMemberOnly(v ?? false),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ListTile(
                          title: const Text('เริ่มวันที่'),
                          subtitle: Text(state.startDate != null
                              ? DateFormat('dd/MM/yyyy')
                                  .format(state.startDate!)
                              : 'ไม่ระบุ (เริ่มทันที)'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (state.startDate != null)
                                IconButton(
                                  icon: const Icon(Icons.clear, size: 18),
                                  onPressed: () =>
                                      controller.setStartDate(null),
                                ),
                              const Icon(Icons.calendar_today),
                            ],
                          ),
                          onTap: () async {
                            final d = await showDatePicker(
                              context: context,
                              initialDate: state.startDate ?? DateTime.now(),
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                            );
                            if (d != null) controller.setStartDate(d);
                          },
                        ),
                      ),
                      Expanded(
                        child: ListTile(
                          title: const Text('ถึงวันที่'),
                          subtitle: Text(state.endDate != null
                              ? DateFormat('dd/MM/yyyy').format(state.endDate!)
                              : 'ไม่ระบุ (ตลอดไป)'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (state.endDate != null)
                                IconButton(
                                  icon: const Icon(Icons.clear, size: 18),
                                  onPressed: () => controller.setEndDate(null),
                                ),
                              const Icon(Icons.calendar_today),
                            ],
                          ),
                          onTap: () async {
                            final d = await showDatePicker(
                              context: context,
                              initialDate: state.endDate ?? DateTime.now(),
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                            );
                            if (d != null) controller.setEndDate(d);
                          },
                        ),
                      ),
                    ],
                  ),
                  const Divider(),
                  Row(
                    children: [
                      Expanded(
                        child: ListTile(
                          title: const Text('เวลาเริ่ม'),
                          subtitle: Text(
                              state.startTime?.format(context) ?? 'ไม่ระบุ'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (state.startTime != null)
                                IconButton(
                                  icon: const Icon(Icons.clear, size: 18),
                                  onPressed: () =>
                                      controller.setStartTime(null),
                                ),
                              const Icon(Icons.access_time),
                            ],
                          ),
                          onTap: () async {
                            final t = await showTimePicker(
                              context: context,
                              initialTime: state.startTime ?? TimeOfDay.now(),
                            );
                            if (t != null) controller.setStartTime(t);
                          },
                        ),
                      ),
                      Expanded(
                        child: ListTile(
                          title: const Text('เวลาสิ้นสุด'),
                          subtitle:
                              Text(state.endTime?.format(context) ?? 'ไม่ระบุ'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (state.endTime != null)
                                IconButton(
                                  icon: const Icon(Icons.clear, size: 18),
                                  onPressed: () => controller.setEndTime(null),
                                ),
                              const Icon(Icons.access_time),
                            ],
                          ),
                          onTap: () async {
                            final t = await showTimePicker(
                              context: context,
                              initialTime: state.endTime ?? TimeOfDay.now(),
                            );
                            if (t != null) controller.setEndTime(t);
                          },
                        ),
                      ),
                    ],
                  ),
                  const Divider(),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text('วันในสัปดาห์ (ไม่เลือก = ใช้ได้ทุกวัน)'),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    children: List.generate(7, (index) {
                      final dayVal = index + 1;
                      final dayName =
                          ['จ', 'อ', 'พ', 'พฤ', 'ศ', 'ส', 'อา'][index];
                      final isSelected = state.daysOfWeek.contains(dayVal);
                      return FilterChip(
                        label: Text(dayName),
                        selected: isSelected,
                        onSelected: (val) =>
                            controller.toggleDayOfWeek(dayVal, val),
                      );
                    }),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 36),
          ],
        ),
      ),
    );
  }

  IconData _presetIcon(PromoPreset preset) {
    switch (preset) {
      case PromoPreset.buyXGetY:
        return Icons.card_giftcard;
      case PromoPreset.nthItem:
        return Icons.filter_2;
      case PromoPreset.minSpend:
        return Icons.receipt_long;
      case PromoPreset.targetProducts:
        return Icons.local_offer;
    }
  }

  String _nameHint(PromoPreset preset) {
    switch (preset) {
      case PromoPreset.buyXGetY:
        return 'เช่น โปร 1 แถม 1 กาวซีเมนต์';
      case PromoPreset.nthItem:
        return 'เช่น ซื้อ 2 ชิ้น ชิ้นที่ 2 ลด 50%';
      case PromoPreset.minSpend:
        return 'เช่น ซื้อครบ 1,000 บาท ลด 100 บาท';
      case PromoPreset.targetProducts:
        return 'เช่น ลดพิเศษสินค้ากลุ่มสี 10%';
    }
  }

  Widget _buildProductPickerChips({
    required String buttonLabel,
    required IconData icon,
    required List<int> productIds,
    required Map<int, String> names,
    required VoidCallback onPick,
    required ValueChanged<int> onRemove,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: onPick,
          icon: Icon(icon),
          label: Text('$buttonLabel (${productIds.length} รายการ)'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
        ),
        if (productIds.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: productIds.map((id) {
              return Chip(
                label: Text(names[id] ?? 'สินค้ารหัส #$id',
                    style: const TextStyle(fontSize: 12.5)),
                deleteIcon: const Icon(Icons.close, size: 16),
                onDeleted: () => onRemove(id),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }

  Widget _buildRuleSection(
      PromotionEditState state, PromotionEditController controller) {
    switch (state.preset) {
      case PromoPreset.buyXGetY:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildProductPickerChips(
              buttonLabel: 'เลือกสินค้าฝั่งที่ต้องซื้อ',
              icon: Icons.shopping_basket_outlined,
              productIds: state.conditionProductIds,
              names: state.productNames,
              onPick: () => _selectProducts(true),
              onRemove: controller.removeConditionProduct,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: controller.buyQtyCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'ซื้อครบจำนวน (ชิ้น)',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: controller.rewardValCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'จำนวนที่ได้แถม (ชิ้น)',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'แถมสินค้าตัวเดียวกัน (เช่น โปร 1 แถม 1)',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                  'ปิดสวิตช์นี้หากต้องการเลือกสินค้าของแถมเป็นคนละตัว (เช่น ซื้อสี แถมแปรง)'),
              value: state.sameItemAsCondition,
              onChanged: controller.setSameItemAsCondition,
            ),
            if (!state.sameItemAsCondition) ...[
              const SizedBox(height: 8),
              _buildProductPickerChips(
                buttonLabel: 'เลือกสินค้าของแถม (เลือกได้หลายตัวให้แคชเชียร์หยิบ)',
                icon: Icons.card_giftcard,
                productIds: state.rewardProductIds,
                names: state.productNames,
                onPick: () => _selectProducts(false),
                onRemove: controller.removeRewardProduct,
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('แถมซ้ำอัตโนมัติตามจำนวนชุด (เช่น ซื้อ 2 แถม 2)'),
              value: state.repeatable,
              onChanged: controller.setRepeatable,
            ),
          ],
        );

      case PromoPreset.nthItem:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildProductPickerChips(
              buttonLabel: 'เลือกสินค้าที่ร่วมรายการ',
              icon: Icons.filter_2,
              productIds: state.conditionProductIds,
              names: state.productNames,
              onPick: () => _selectProducts(true),
              onRemove: controller.removeConditionProduct,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: controller.buyQtyCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'ชิ้นที่เท่าไหร่ลด (เช่น 2 = ชิ้นที่ 2)',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.number,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: controller.rewardValCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: state.discountMode == 'discount_percent'
                          ? 'ลดกี่ %'
                          : (state.discountMode == 'special_price'
                              ? 'ราคาพิเศษชิ้นนั้น (บาท)'
                              : 'ลดกี่บาท'),
                      border: const OutlineInputBorder(),
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              children: [
                ChoiceChip(
                  label: const Text('ลดเป็น %'),
                  selected: state.discountMode == 'discount_percent',
                  onSelected: (_) =>
                      controller.setDiscountMode('discount_percent'),
                ),
                ChoiceChip(
                  label: const Text('ลดเป็นบาท'),
                  selected: state.discountMode == 'discount_amount',
                  onSelected: (_) =>
                      controller.setDiscountMode('discount_amount'),
                ),
                ChoiceChip(
                  label: const Text('ขายราคาพิเศษ (บาท)'),
                  selected: state.discountMode == 'special_price',
                  onSelected: (_) =>
                      controller.setDiscountMode('special_price'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('ทบชุดได้ (เช่น ซื้อ 4 ชิ้น ลดทั้งชิ้นที่ 2 และ 4)'),
              value: state.repeatable,
              onChanged: controller.setRepeatable,
            ),
          ],
        );

      case PromoPreset.minSpend:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: controller.minSpendCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'ยอดซื้อสุทธิขั้นต่ำ (บาท)',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: controller.rewardValCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: state.discountMode == 'discount_percent'
                          ? 'ส่วนลดทั้งบิล (%)'
                          : 'ส่วนลดทั้งบิล (บาท)',
                      border: const OutlineInputBorder(),
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              children: [
                ChoiceChip(
                  label: const Text('ลดเป็นบาท (฿)'),
                  selected: state.discountMode == 'discount_amount',
                  onSelected: (_) =>
                      controller.setDiscountMode('discount_amount'),
                ),
                ChoiceChip(
                  label: const Text('ลดเป็น %'),
                  selected: state.discountMode == 'discount_percent',
                  onSelected: (_) =>
                      controller.setDiscountMode('discount_percent'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('ทบส่วนลดทุกๆ ยอดขั้นต่ำ (เช่น ทุก 1,000 ลด 100)'),
              subtitle:
                  const Text('ปิดไว้หากต้องการลดครั้งเดียวต่อบิล'),
              value: state.stepRepeat,
              onChanged: controller.setStepRepeat,
            ),
          ],
        );

      case PromoPreset.targetProducts:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildProductPickerChips(
              buttonLabel: 'เลือกสินค้าที่ต้องการลดราคา',
              icon: Icons.local_offer_outlined,
              productIds: state.conditionProductIds,
              names: state.productNames,
              onPick: () => _selectProducts(true),
              onRemove: controller.removeConditionProduct,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: controller.buyQtyCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'จำนวนขั้นต่ำรวม (ชิ้น, 0=ไม่กำหนด)',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: controller.minSpendCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'ยอดขั้นต่ำกลุ่มนี้ (บาท, 0=ไม่กำหนด)',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: controller.rewardValCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: state.discountMode == 'discount_percent'
                          ? 'ส่วนลด (%)'
                          : 'ส่วนลด (บาท)',
                      border: const OutlineInputBorder(),
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              children: [
                ChoiceChip(
                  label: const Text('ลดเป็นบาท (฿)'),
                  selected: state.discountMode == 'discount_amount',
                  onSelected: (_) =>
                      controller.setDiscountMode('discount_amount'),
                ),
                ChoiceChip(
                  label: const Text('ลดเป็น %'),
                  selected: state.discountMode == 'discount_percent',
                  onSelected: (_) =>
                      controller.setDiscountMode('discount_percent'),
                ),
              ],
            ),
            if (state.discountMode == 'discount_amount')
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('ลดบาทต่อชิ้น (ถ้าปิดจะลดเป็นยอดรวมชุด)'),
                value: state.discountPerUnit,
                onChanged: controller.setDiscountPerUnit,
              ),
          ],
        );
    }
  }
}
