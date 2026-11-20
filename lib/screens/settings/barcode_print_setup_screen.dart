import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../widgets/common/custom_text_field.dart';
import '../../widgets/common/custom_buttons.dart';
import '../../models/barcode_template.dart';
import '../../services/printing/barcode_print_service.dart';
import 'barcode_designer_screen.dart';
import 'controllers/barcode_print_setup_controller.dart';

class BarcodePrintSetupScreen extends ConsumerStatefulWidget {
  final BarcodeTemplate? template;

  const BarcodePrintSetupScreen({super.key, this.template});

  @override
  ConsumerState<BarcodePrintSetupScreen> createState() => _BarcodePrintSetupScreenState();
}

class _BarcodePrintSetupScreenState extends ConsumerState<BarcodePrintSetupScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      final service = BarcodePrintService();
      ref.read(barcodePrintSetupProvider.notifier).init(widget.template, service);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(barcodePrintSetupProvider);
    final controller = ref.read(barcodePrintSetupProvider.notifier);

    // Initial state handling
    if (state.template == null) {
      return const Dialog(
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.all(40),
      child: Container(
        width: 1000,
        height: 800,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.grey[50],
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('สร้างบาร์โค้ดสินค้า',
                    style:
                        TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const Divider(),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Left Side: Settings
                  SizedBox(
                    width: 400,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildField(
                              controller, 'ชื่อแม่แบบ', controller.nameCtrl),
                          const SizedBox(height: 16),
                          const Text('ขนาดกระดาษ',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          Row(
                            children: [
                              _buildInlineField(controller, 'ความกว้าง',
                                  controller.paperWidthCtrl, 'มม'),
                              const SizedBox(width: 8),
                              _buildInlineField(controller, 'ความสูง',
                                  controller.paperHeightCtrl, 'มม'),
                            ],
                          ),
                          const SizedBox(height: 16),
                          const Text('เค้าโครง',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          Row(
                            children: [
                              _buildInlineField(
                                  controller, 'แถว', controller.rowsCtrl, '',
                                  isInteger: true),
                              const SizedBox(width: 8),
                              _buildInlineField(
                                  controller, 'คอลัมน์', controller.colsCtrl, '',
                                  isInteger: true),
                            ],
                          ),
                          const SizedBox(height: 16),
                          const Text('ขอบกระดาษ',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          Row(
                            children: [
                              _buildInlineField(controller, 'บน',
                                  controller.marginTopCtrl, 'มม'),
                              const SizedBox(width: 8),
                              _buildInlineField(controller, 'ซ้าย',
                                  controller.marginLeftCtrl, 'มม'),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              _buildInlineField(controller, 'ล่าง',
                                  controller.marginBottomCtrl, 'มม'),
                              const SizedBox(width: 8),
                              _buildInlineField(controller, 'ขวา',
                                  controller.marginRightCtrl, 'มม'),
                            ],
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                const Text('ขนาดแม่แบบ',
                                    style:
                                        TextStyle(fontWeight: FontWeight.bold)),
                                ElevatedButton(
                                  onPressed: () async {
                                    controller.updateTemplateFromUI();
                                    if (state.template == null) return;

                                    final result =
                                        await showDialog<BarcodeTemplate>(
                                      context: context,
                                      builder: (ctx) => BarcodeDesignerScreen(
                                        template: state.template!,
                                      ),
                                    );
                                    if (result != null) {
                                      controller.updateTemplate(result);
                                    }
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.blue,
                                    foregroundColor: Colors.white,
                                  ),
                                  child: const Text('ออกแบบบาร์โค้ดเอง'),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              _buildInlineField(controller, 'กว้าง',
                                  controller.labelWidthCtrl, 'มม'),
                              const SizedBox(width: 8),
                              _buildInlineField(controller, 'สูง',
                                  controller.labelHeightCtrl, 'มม'),
                            ],
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                const Text('ช่องว่าง',
                                    style:
                                        TextStyle(fontWeight: FontWeight.bold)),
                                InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () =>
                                      controller.setAutoGap(!state.autoGap),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 4, vertical: 2),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Checkbox(
                                          value: state.autoGap,
                                          onChanged: (v) {
                                            controller.setAutoGap(v ?? false);
                                          },
                                        ),
                                        const Text('อัตโนมัติ',
                                            style: TextStyle(fontSize: 12)),
                                      ],
                                    ),
                                  ),
                                ),
                                CustomButton(
                                  onPressed: () {
                                    controller.autoCalculateGaps();
                                  },
                                  icon: Icons.calculate,
                                  label: 'คำนวณ',
                                  type: ButtonType.secondary,
                                ),
                              ],
                            ),
                          ),
                          Row(
                            children: [
                              _buildInlineField(
                                  controller, 'แนวนอน', controller.hGapCtrl, 'มม',
                                  enabled: !state.autoGap),
                              const SizedBox(width: 8),
                              _buildInlineField(
                                  controller, 'แนวตั้ง', controller.vGapCtrl, 'มม',
                                  enabled: !state.autoGap),
                            ],
                          ),
                          const SizedBox(height: 16),
                          const Text('รูปทรง',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          RadioGroup<bool>(
                            groupValue: state.isRound,
                            onChanged: (v) =>
                                controller.setTemplateShape(v ?? true),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () =>
                                      controller.setTemplateShape(false),
                                  child: const Padding(
                                    padding: EdgeInsets.only(right: 8),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Radio<bool>(value: false),
                                        Text('สี่เหลี่ยมผืนผ้า'),
                                      ],
                                    ),
                                  ),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () =>
                                      controller.setTemplateShape(true),
                                  child: const Padding(
                                    padding: EdgeInsets.only(right: 8),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Radio<bool>(value: true),
                                        Text('สี่เหลี่ยมขอบมน'),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text('การวางแนว (Orientation)',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          RadioGroup<String>(
                            groupValue:
                                state.template?.orientation ?? 'landscape',
                            onChanged: (v) {
                              if (v != null) {
                                controller.setOrientation(v);
                              }
                            },
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () =>
                                      controller.setOrientation('landscape'),
                                  child: const Padding(
                                    padding: EdgeInsets.only(right: 8),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Radio<String>(value: 'landscape'),
                                        Text('แนวนอน (Landscape)'),
                                      ],
                                    ),
                                  ),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () =>
                                      controller.setOrientation('portrait'),
                                  child: const Padding(
                                    padding: EdgeInsets.only(right: 8),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Radio<String>(value: 'portrait'),
                                        Text('แนวตั้ง (Portrait)'),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text('พิมพ์เส้นขอบ',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          Row(
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => controller
                                    .setPrintBorder(!state.printBorder),
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Checkbox(
                                        value: state.printBorder,
                                        onChanged: (v) => controller
                                            .setPrintBorder(v ?? false),
                                      ),
                                      const Text('พิมพ์เส้นขอบ'),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _buildInlineField(controller, 'ขนาดเส้น',
                                  controller.borderWidthCtrl, 'มม',
                                  enabled: state.printBorder),
                            ],
                          ),
                          const SizedBox(height: 16),
                          const Text('โหมดทดสอบ (Debug)',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () =>
                                controller.setPrintDebug(!state.printDebug),
                            child: Row(
                              children: [
                                Checkbox(
                                  value: state.printDebug,
                                  onChanged: (v) =>
                                      controller.setPrintDebug(v ?? false),
                                ),
                                const Expanded(
                                  child: Text(
                                      'วาดเส้นขอบแดงรอบพื้นที่พิมพ์\n(ถ้าพิมพ์แล้วขาด แปลว่าพื้นที่นั้นพิมพ์ไม่ได้)',
                                      style: TextStyle(fontSize: 12)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 24),
                  // Right Side: Preview
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.blue[50],
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.blue[100]!),
                      ),
                      child: Center(
                        child: SingleChildScrollView(
                          child: _buildPreview(controller, state),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 150,
                  height: 45,
                  child: CustomButton(
                    onPressed: () async {
                      controller.updateTemplateFromUI();
                      if (state.template != null) {
                        final service = BarcodePrintService();
                        await service.saveTemplate(state.template!);
                        if (!context.mounted) return;
                        Navigator.pop(context, state.template);
                      }
                    },
                    icon: Icons.check,
                    label: 'บันทึก',
                    type: ButtonType.primary,
                    backgroundColor: Colors.blue,
                  ),
                ),
                const SizedBox(width: 16),
                SizedBox(
                  width: 150,
                  height: 45,
                  child: CustomButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icons.close,
                    label: 'ยกเลิก',
                    type: ButtonType.secondary,
                    backgroundColor: Colors.blueGrey,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildField(BarcodePrintSetupController controller, String label,
      TextEditingController ctrl) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        CustomTextField(
          controller: ctrl,
          hint: label,
          filled: true,
          fillColor: Colors.white,
          onChanged: (_) => controller.onFieldChanged(),
        ),
      ],
    );
  }

  Widget _buildInlineField(BarcodePrintSetupController controller, String label,
      TextEditingController ctrl, String suffix,
      {bool enabled = true, bool isInteger = false}) {
    return Expanded(
      child: Row(
        children: [
          SizedBox(
              width: 64,
              child: Text(label, style: const TextStyle(fontSize: 12))),
          const SizedBox(width: 4),
          Expanded(
            child: CustomTextField(
              controller: ctrl,
              textAlign: TextAlign.center,
              keyboardType: isInteger
                  ? TextInputType.number
                  : const TextInputType.numberWithOptions(decimal: true),
              readOnly: !enabled,
              enabled: enabled,
              hint: suffix.isNotEmpty ? suffix : null,
              filled: true,
              fillColor: enabled ? Colors.white : Colors.grey[200],
              onChanged: (_) => controller.onFieldChanged(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreview(
      BarcodePrintSetupController controller, BarcodePrintSetupState state) {
    final double lw =
        (double.tryParse(controller.labelWidthCtrl.text) ?? 32).clamp(1.0, 500.0);
    final double lh =
        (double.tryParse(controller.labelHeightCtrl.text) ?? 25).clamp(1.0, 500.0);
    final int cols =
        (int.tryParse(controller.colsCtrl.text) ?? 3).clamp(1, 50);
    final int rows =
        (int.tryParse(controller.rowsCtrl.text) ?? 1).clamp(1, 50);
    final double hGap =
        (double.tryParse(controller.hGapCtrl.text) ?? 2).clamp(0.0, 200.0);
    final double vGap =
        (double.tryParse(controller.vGapCtrl.text) ?? 0).clamp(0.0, 200.0);
    final double rawW =
        (double.tryParse(controller.paperWidthCtrl.text) ?? 100).clamp(1.0, 1000.0);
    final double rawH =
        (double.tryParse(controller.paperHeightCtrl.text) ?? 30).clamp(1.0, 1000.0);
    final double marginLeft =
        (double.tryParse(controller.marginLeftCtrl.text) ?? 0).clamp(0.0, 200.0);
    final double marginTop =
        (double.tryParse(controller.marginTopCtrl.text) ?? 0).clamp(0.0, 200.0);
    final double marginRight =
        (double.tryParse(controller.marginRightCtrl.text) ?? 0).clamp(0.0, 200.0);
    final double marginBottom =
        (double.tryParse(controller.marginBottomCtrl.text) ?? 0).clamp(0.0, 200.0);
    final double borderW =
        (double.tryParse(controller.borderWidthCtrl.text) ?? 1).clamp(0.1, 10.0);

    final String orientation = state.template?.orientation ?? 'landscape';
    final double paperWidthVal = orientation == 'landscape'
        ? (rawW >= rawH ? rawW : rawH)
        : (rawW <= rawH ? rawW : rawH);
    final double paperHeightVal = orientation == 'landscape'
        ? (rawW >= rawH ? rawH : rawW)
        : (rawW <= rawH ? rawH : rawW);

    // Scale for display (limited to fit within reasonable bounds)
    const double maxPreviewWidth = 450.0;
    const double maxPreviewHeight = 500.0;

    final double scaleX = maxPreviewWidth / paperWidthVal;
    final double scaleY = maxPreviewHeight / paperHeightVal;

    // Use the smaller scale to ensure it fits in both dimensions
    double scale = (scaleX < scaleY) ? scaleX : scaleY;

    // Keep scale reasonable
    if (scale > 10.0) scale = 10.0;

    final elements = state.template?.elements ?? const [];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: paperWidthVal * scale,
          height: paperHeightVal * scale,
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: Colors.blue.shade200, width: 2),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1), blurRadius: 10)
            ],
          ),
          child: Stack(
            children: [
              // Margins / Debug visualization
              Positioned(
                left: marginLeft * scale,
                top: marginTop * scale,
                right: marginRight * scale,
                bottom: marginBottom * scale,
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: state.printDebug
                          ? Colors.red
                          : Colors.blue.withValues(alpha: 0.15),
                      width: state.printDebug ? 1.5 : 1.0,
                    ),
                    color: state.printDebug
                        ? Colors.red.withValues(alpha: 0.04)
                        : Colors.blue.withValues(alpha: 0.02),
                  ),
                ),
              ),
              // Labels
              Positioned(
                left: marginLeft * scale,
                top: marginTop * scale,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: List.generate(rows, (rIndex) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: List.generate(cols, (cIndex) {
                            return Row(
                              children: [
                                ClipRRect(
                                  borderRadius: state.isRound
                                      ? BorderRadius.circular(
                                          (2.0 * scale).clamp(2.0, lw * scale * 0.2))
                                      : BorderRadius.zero,
                                  child: Container(
                                    width: lw * scale,
                                    height: lh * scale,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      border: Border.all(
                                        color: state.printBorder
                                            ? Colors.black
                                            : Colors.grey[400]!,
                                        width: state.printBorder
                                            ? (borderW * scale).clamp(1.0, 5.0)
                                            : 1.0,
                                      ),
                                      borderRadius: state.isRound
                                          ? BorderRadius.circular(
                                              (2.0 * scale).clamp(2.0, lw * scale * 0.2))
                                          : null,
                                    ),
                                    child: elements.isEmpty
                                        ? Center(
                                            child: Text(
                                              '${(rIndex * cols) + cIndex + 1}',
                                              style: TextStyle(
                                                  fontSize: 10,
                                                  color: Colors.grey[400]),
                                            ),
                                          )
                                        : Stack(
                                            children: [
                                              for (final el in elements)
                                                Positioned(
                                                  left: el.x * scale,
                                                  top: el.y * scale,
                                                  width: (el.width * scale)
                                                      .clamp(2.0, 1000.0),
                                                  height: (el.height * scale)
                                                      .clamp(2.0, 1000.0),
                                                  child: _buildPreviewElement(
                                                      el, scale),
                                                ),
                                              Positioned(
                                                right: 2,
                                                bottom: 1,
                                                child: Text(
                                                  '${(rIndex * cols) + cIndex + 1}',
                                                  style: TextStyle(
                                                      fontSize: 7,
                                                      color: Colors.grey[400]),
                                                ),
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                                if (cIndex < cols - 1)
                                  SizedBox(width: hGap * scale),
                              ],
                            );
                          }),
                        ),
                        if (rIndex < rows - 1) SizedBox(height: vGap * scale),
                      ],
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'ภาพตัวอย่าง (${paperWidthVal.toStringAsFixed(1)} x ${paperHeightVal.toStringAsFixed(1)} มม • ${orientation == 'landscape' ? 'แนวนอน' : 'แนวตั้ง'})',
          style: const TextStyle(fontSize: 12, color: Colors.blueGrey),
        ),
      ],
    );
  }

  Widget _buildPreviewElement(BarcodeElement el, double scale) {
    final Color color = el.color == 'blue'
        ? Colors.blue
        : (el.color == 'red' ? Colors.red : Colors.black);
    switch (el.type) {
      case BarcodeElementType.text:
        String label = el.content;
        if (el.dataSource == BarcodeDataSource.productName) {
          label = 'ชื่อสินค้า';
        } else if (el.dataSource == BarcodeDataSource.retailPrice) {
          label = '฿125.00';
        } else if (el.dataSource == BarcodeDataSource.wholesalePrice) {
          label = '฿100.00';
        } else if (el.dataSource == BarcodeDataSource.barcode) {
          label = '8850000111';
        }
        return Align(
          alignment: el.textAlign == 'left'
              ? Alignment.centerLeft
              : (el.textAlign == 'right'
                  ? Alignment.centerRight
                  : Alignment.center),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(
              fontSize: (el.fontSize * 0.3528 * scale).clamp(6.0, 36.0),
              fontWeight: FontWeight.bold,
              color: color,
              height: 1.0,
            ),
          ),
        );
      case BarcodeElementType.barcode:
        return Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.grey[100],
            border: Border.all(color: color.withValues(alpha: 0.2), width: 0.5),
          ),
          child: FittedBox(
            fit: BoxFit.contain,
            child: Icon(Icons.barcode_reader, color: color),
          ),
        );
      case BarcodeElementType.qrCode:
        return Center(
          child: FittedBox(
            fit: BoxFit.contain,
            child: Icon(Icons.qr_code, color: color),
          ),
        );
      case BarcodeElementType.rectangle:
        return Container(
          decoration: BoxDecoration(
            border: Border.all(color: color, width: 0.8),
          ),
        );
      case BarcodeElementType.logo:
        return Center(
          child: FittedBox(
            fit: BoxFit.contain,
            child: Icon(Icons.image, color: Colors.grey[500]),
          ),
        );
    }
  }
}
