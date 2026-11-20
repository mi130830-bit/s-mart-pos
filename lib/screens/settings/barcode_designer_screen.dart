import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/barcode_template.dart';
import '../../widgets/common/custom_text_field.dart';
import '../../widgets/common/custom_buttons.dart';
import 'controllers/barcode_designer_controller.dart';

class BarcodeDesignerScreen extends ConsumerStatefulWidget {
  final BarcodeTemplate template;

  const BarcodeDesignerScreen({super.key, required this.template});

  @override
  ConsumerState<BarcodeDesignerScreen> createState() => _BarcodeDesignerScreenState();
}

class _BarcodeDesignerScreenState extends ConsumerState<BarcodeDesignerScreen> {
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(barcodeDesignerProvider.notifier).init(widget.template);
    });
    _focusNode.requestFocus();
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return;

    final controller = ref.read(barcodeDesignerProvider.notifier);
    final state = ref.read(barcodeDesignerProvider);
    if (state.selectedElement == null) return;

    // Don't move if we are typing in a text field
    final primaryFocus = FocusManager.instance.primaryFocus;
    if (primaryFocus != _focusNode) return;

    final double step = HardwareKeyboard.instance.isShiftPressed ? 1.0 : 0.1;

    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      controller.moveSelectedElement(Direction.left, step);
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      controller.moveSelectedElement(Direction.right, step);
    } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      controller.moveSelectedElement(Direction.up, step);
    } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      controller.moveSelectedElement(Direction.down, step);
    } else if (event.logicalKey == LogicalKeyboardKey.delete ||
        event.logicalKey == LogicalKeyboardKey.backspace) {
      controller.removeSelectedElement();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(barcodeDesignerProvider);
    final controller = ref.read(barcodeDesignerProvider.notifier);

    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: KeyboardListener(
        focusNode: _focusNode,
        onKeyEvent: _handleKeyEvent,
        child: Container(
          width: 1200,
          height: 800,
          decoration: BoxDecoration(
            color: Colors.grey[100],
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Padding(
                    padding: EdgeInsets.all(16.0),
                    child: Text('การออกแบบบาร์โค้ด',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  )
                ],
              ),
              const Divider(height: 1),
              Expanded(
                child: Row(
                  children: [
                    // Toolbar (Left)
                    _buildToolbar(controller),
                    // Canvas (Center)
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          // Allow clicking background to deselect and focus
                          controller.selectElement(null);
                          _focusNode.requestFocus();
                        },
                        child: Center(
                          child: state.template == null 
                            ? const CircularProgressIndicator()
                            : _buildCanvas(controller, state),
                        ),
                      ),
                    ),
                    // Properties (Right)
                    _buildPropertiesPanel(controller, state),
                  ],
                ),
              ),
              const Divider(height: 1),
              // Footer
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    CustomButton(
                      onPressed: () => Navigator.pop(context, state.template),
                      icon: Icons.save,
                      label: 'บันทึกแบบ',
                      type: ButtonType.primary,
                      backgroundColor: Colors.blue,
                    ),
                    const SizedBox(width: 8),
                    CustomButton(
                      onPressed: () => Navigator.pop(context),
                      label: 'ยกเลิก',
                      type: ButtonType.secondary,
                    ),
                  ],
                ),
              )
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToolbar(BarcodeDesignerController controller) {
    return Container(
      width: 100,
      color: Colors.white,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8.0),
            child: Text('เครื่องมือ',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          ),
          _toolbarItem(Icons.text_fields, 'ข้อความ',
              () => controller.addElement(BarcodeElementType.text)),
          _toolbarItem(Icons.crop_square, 'สี่เหลี่ยม',
              () => controller.addElement(BarcodeElementType.rectangle)),
          _toolbarItem(Icons.barcode_reader, 'บาร์โค้ด',
              () => controller.addElement(BarcodeElementType.barcode)),
          _toolbarItem(Icons.qr_code, 'QR Code',
              () => controller.addElement(BarcodeElementType.qrCode)),
          _toolbarItem(
              Icons.image, 'โลโก้', () => controller.addElement(BarcodeElementType.logo)),
        ],
      ),
    );
  }

  Widget _toolbarItem(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        width: double.infinity,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: Colors.grey[200]!)),
        ),
        child: Column(
          children: [
            Icon(icon, size: 28),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(fontSize: 10)),
          ],
        ),
      ),
    );
  }

  Widget _buildCanvas(BarcodeDesignerController controller, BarcodeDesignerState state) {
    final template = state.template!;
    const double scale = 12.0; // Scale mm to pixels
    const double handleSize = 12.0;
    const double handlePad = handleSize / 2;
    final double w = template.labelWidth * scale;
    final double h = template.labelHeight * scale;

    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black, width: 0.5),
        borderRadius:
            template.shape == 'rounded' ? BorderRadius.circular(16) : null,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 20,
            spreadRadius: 5,
          )
        ],
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: template.elements.map((e) {
          final bool isSelected = state.selectedElement?.id == e.id;
          final double elW = (e.width > 0 ? e.width : 1) * scale;
          final double elH = (e.height > 0 ? e.height : 1) * scale;
          return Positioned(
            left: e.x * scale - handlePad,
            top: e.y * scale - handlePad,
            width: elW + handleSize,
            height: elH + handleSize,
            child: Stack(
              children: [
                // Actual Content & Move Handle
                Positioned(
                  left: handlePad,
                  top: handlePad,
                  width: elW,
                  height: elH,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.move,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        controller.selectElement(e);
                        _focusNode.requestFocus();
                      },
                      onPanStart: (_) {
                        controller.selectElement(e);
                        _focusNode.requestFocus();
                      },
                      onPanUpdate: (details) {
                        controller.updateElementPosition(
                          e,
                          details.delta.dx / scale,
                          details.delta.dy / scale,
                        );
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          border: isSelected
                              ? Border.all(color: Colors.blue, width: 1.5)
                              : Border.all(color: Colors.transparent),
                        ),
                        child: _buildElementContent(e),
                      ),
                    ),
                  ),
                ),
                // Resize Handles (all inside wrapper bounds for reliable hit-testing)
                if (isSelected) ...[
                  _buildResizeHandle(controller, e, Alignment.topLeft, scale, elW, elH, handleSize),
                  _buildResizeHandle(controller, e, Alignment.topCenter, scale, elW, elH, handleSize),
                  _buildResizeHandle(controller, e, Alignment.topRight, scale, elW, elH, handleSize),
                  _buildResizeHandle(controller, e, Alignment.centerLeft, scale, elW, elH, handleSize),
                  _buildResizeHandle(controller, e, Alignment.centerRight, scale, elW, elH, handleSize),
                  _buildResizeHandle(controller, e, Alignment.bottomLeft, scale, elW, elH, handleSize),
                  _buildResizeHandle(controller, e, Alignment.bottomCenter, scale, elW, elH, handleSize),
                  _buildResizeHandle(controller, e, Alignment.bottomRight, scale, elW, elH, handleSize),
                ],
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildResizeHandle(
    BarcodeDesignerController controller,
    BarcodeElement e,
    Alignment alignment,
    double scale,
    double elW,
    double elH,
    double handleSize,
  ) {
    final double? left = (alignment == Alignment.topLeft ||
            alignment == Alignment.centerLeft ||
            alignment == Alignment.bottomLeft)
        ? 0.0
        : (alignment == Alignment.topCenter || alignment == Alignment.bottomCenter)
            ? elW / 2
            : null;
    final double? right = (alignment == Alignment.topRight ||
            alignment == Alignment.centerRight ||
            alignment == Alignment.bottomRight)
        ? 0.0
        : null;
    final double? top = (alignment == Alignment.topLeft ||
            alignment == Alignment.topCenter ||
            alignment == Alignment.topRight)
        ? 0.0
        : (alignment == Alignment.centerLeft || alignment == Alignment.centerRight)
            ? elH / 2
            : null;
    final double? bottom = (alignment == Alignment.bottomLeft ||
            alignment == Alignment.bottomCenter ||
            alignment == Alignment.bottomRight)
        ? 0.0
        : null;

    return Positioned(
      left: left,
      right: right,
      top: top,
      bottom: bottom,
      child: MouseRegion(
        cursor: _getCursorForAlignment(alignment),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (details) {
            final double dx = details.delta.dx / scale;
            final double dy = details.delta.dy / scale;

            controller.updateElementSizeVertical(e, dy, alignment);
            controller.updateElementSizeHorizontal(e, dx, alignment);
          },
          child: Container(
            width: handleSize,
            height: handleSize,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: Colors.blue, width: 2),
              shape: BoxShape.rectangle,
              boxShadow: const [
                BoxShadow(
                    color: Colors.black26, blurRadius: 2, offset: Offset(0, 1))
              ],
            ),
          ),
        ),
      ),
    );
  }

  MouseCursor _getCursorForAlignment(Alignment alignment) {
    if (alignment == Alignment.topLeft || alignment == Alignment.bottomRight) {
      return SystemMouseCursors.resizeUpLeftDownRight;
    }
    if (alignment == Alignment.topRight || alignment == Alignment.bottomLeft) {
      return SystemMouseCursors.resizeUpRightDownLeft;
    }
    if (alignment == Alignment.topCenter ||
        alignment == Alignment.bottomCenter) {
      return SystemMouseCursors.resizeUpDown;
    }
    if (alignment == Alignment.centerLeft ||
        alignment == Alignment.centerRight) {
      return SystemMouseCursors.resizeLeftRight;
    }
    return SystemMouseCursors.move;
  }

  Color _parseElementColor(String colorName) {
    switch (colorName) {
      case 'blue':
      case 'สีน้ำเงิน':
        return Colors.blue;
      case 'red':
      case 'สีแดง':
        return Colors.red;
      case 'black':
      case 'สีดำ':
      default:
        return Colors.black;
    }
  }

  String _normalizeColorKey(String colorName) {
    switch (colorName) {
      case 'blue':
      case 'สีน้ำเงิน':
        return 'blue';
      case 'red':
      case 'สีแดง':
        return 'red';
      default:
        return 'black';
    }
  }

  String _normalizeAlignKey(String align) {
    if (align == 'left' || align == 'right' || align == 'center') {
      return align;
    }
    return 'center';
  }

  String _getDisplayText(BarcodeElement e) {
    if (e.dataSource != BarcodeDataSource.none &&
        (e.content.isEmpty || e.content == 'ข้อความ')) {
      switch (e.dataSource) {
        case BarcodeDataSource.productName:
          return 'ชื่อสินค้า';
        case BarcodeDataSource.barcode:
          return '885000011111';
        case BarcodeDataSource.retailPrice:
          return '฿125.00';
        case BarcodeDataSource.wholesalePrice:
          return '฿100.00';
        case BarcodeDataSource.none:
          break;
      }
    }
    return e.content;
  }

  Widget _buildElementContent(BarcodeElement e) {
    final elColor = _parseElementColor(e.color);
    switch (e.type) {
      case BarcodeElementType.text:
        final align = _normalizeAlignKey(e.textAlign);
        return Align(
          alignment: align == 'left'
              ? Alignment.centerLeft
              : (align == 'right' ? Alignment.centerRight : Alignment.center),
          child: Text(
            _getDisplayText(e),
            overflow: TextOverflow.ellipsis,
            textAlign: align == 'left'
                ? TextAlign.left
                : (align == 'right' ? TextAlign.right : TextAlign.center),
            style: TextStyle(
              fontSize: e.fontSize,
              fontWeight: FontWeight.bold,
              color: elColor,
            ),
          ),
        );
      case BarcodeElementType.barcode:
        return Container(
          color: Colors.grey[200],
          child: Center(
            child: Icon(Icons.barcode_reader, size: 40, color: elColor),
          ),
        );
      case BarcodeElementType.qrCode:
        return Container(
          color: Colors.grey[200],
          child: Center(
            child: Icon(Icons.qr_code, size: 40, color: elColor),
          ),
        );
      case BarcodeElementType.rectangle:
        return Container(
          decoration: BoxDecoration(
            border: Border.all(color: elColor),
          ),
        );
      case BarcodeElementType.logo:
        return Container(
          color: Colors.grey[200],
          child: const Center(
            child: Icon(Icons.image, size: 40),
          ),
        );
    }
  }

  Widget _buildPropertiesPanel(BarcodeDesignerController controller, BarcodeDesignerState state) {
    final selected = state.selectedElement;
    return Container(
      width: 300,
      color: Colors.white,
      padding: const EdgeInsets.all(16),
      child: selected == null
          ? const Center(child: Text('กรุณาเลือกองค์ประกอบ'))
          : SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('คุณสมบัติ',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const Divider(),
                  _propDropdown<String>(
                    fieldKey: '${selected.id}_color',
                    label: 'สี',
                    value: _normalizeColorKey(selected.color),
                    items: const ['black', 'blue', 'red'],
                    labelMapper: (v) {
                      switch (v) {
                        case 'blue':
                          return 'สีน้ำเงิน';
                        case 'red':
                          return 'สีแดง';
                        default:
                          return 'สีดำ';
                      }
                    },
                    onChanged: (v) {
                      if (v != null) controller.updateElementColor(v);
                    },
                  ),
                  if (selected.type == BarcodeElementType.text) ...[
                    _propTextField(
                      'ข้อความ',
                      controller.contentCtrl,
                      (v) => controller.updateElementContent(v),
                    ),
                    _propNumberField(
                      'ขนาด Font',
                      controller.fontSizeCtrl,
                      (v) => controller.updateElementFontSize(v > 0 ? v : 1),
                    ),
                    _propDropdown<String>(
                      fieldKey: '${selected.id}_align',
                      label: 'จัดวาง',
                      value: _normalizeAlignKey(selected.textAlign),
                      items: const ['left', 'center', 'right'],
                      labelMapper: (v) {
                        switch (v) {
                          case 'left':
                            return 'ชิดซ้าย';
                          case 'right':
                            return 'ชิดขวา';
                          default:
                            return 'กึ่งกลาง';
                        }
                      },
                      onChanged: (v) {
                        if (v != null) controller.updateElementTextAlign(v);
                      },
                    ),
                    _propDropdown<BarcodeDataSource>(
                      fieldKey: '${selected.id}_ds',
                      label: 'เชื่อมข้อมูล',
                      value: selected.dataSource,
                      items: BarcodeDataSource.values,
                      labelMapper: (v) {
                        switch (v) {
                          case BarcodeDataSource.none:
                            return 'ไม่ลิ้งข้อมูล';
                          case BarcodeDataSource.barcode:
                            return 'บาร์โค้ด';
                          case BarcodeDataSource.productName:
                            return 'ชื่อสินค้า';
                          case BarcodeDataSource.retailPrice:
                            return 'ราคาสินค้า';
                          case BarcodeDataSource.wholesalePrice:
                            return 'ราคาส่ง (Wholesale)';
                        }
                      },
                      onChanged: (v) {
                        if (v != null) controller.updateElementDataSource(v);
                      },
                    ),
                  ],
                  if (selected.type == BarcodeElementType.barcode ||
                      selected.type == BarcodeElementType.qrCode) ...[
                    _propDropdown<BarcodeDataSource>(
                      fieldKey: '${selected.id}_ds_code',
                      label: 'เชื่อมข้อมูล',
                      value: selected.dataSource == BarcodeDataSource.barcode
                          ? BarcodeDataSource.barcode
                          : BarcodeDataSource.none,
                      items: const [
                        BarcodeDataSource.none,
                        BarcodeDataSource.barcode,
                      ],
                      labelMapper: (v) => v == BarcodeDataSource.none
                          ? 'ไม่ลิ้งข้อมูล'
                          : 'บาร์โค้ด',
                      onChanged: (v) {
                        if (v != null) controller.updateElementDataSource(v);
                      },
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Text('ตำแหน่งและขนาด (มม.)',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  _propNumberField(
                    'X',
                    controller.xCtrl,
                    (v) => controller.updateElementProperty(() => selected.x = v),
                  ),
                  _propNumberField(
                    'Y',
                    controller.yCtrl,
                    (v) => controller.updateElementProperty(() => selected.y = v),
                  ),
                  _propNumberField(
                    'กว้าง',
                    controller.widthCtrl,
                    (v) => controller.updateElementProperty(
                        () => selected.width = v < 1 ? 1 : v),
                  ),
                  _propNumberField(
                    'สูง',
                    controller.heightCtrl,
                    (v) => controller.updateElementProperty(
                        () => selected.height = v < 1 ? 1 : v),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: CustomButton(
                      onPressed: () {
                        controller.removeSelectedElement();
                      },
                      icon: Icons.delete,
                      label: 'ลบองค์ประกอบ',
                      type: ButtonType.danger,
                    ),
                  )
                ],
              ),
            ),
    );
  }

  Widget _propTextField(
    String label,
    TextEditingController textController,
    Function(String) onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        children: [
          SizedBox(width: 80, child: Text(label)),
          Expanded(
            child: CustomTextField(
              controller: textController,
              hint: label,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  Widget _propNumberField(
    String label,
    TextEditingController textController,
    Function(double) onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        children: [
          SizedBox(width: 80, child: Text(label)),
          Expanded(
            child: CustomTextField(
              controller: textController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true, signed: true),
              hint: label,
              onChanged: (v) {
                final d = double.tryParse(v);
                if (d != null) onChanged(d);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _propDropdown<T>({
    required String fieldKey,
    required String label,
    required T value,
    required List<T> items,
    String Function(T)? labelMapper,
    ValueChanged<T?>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        children: [
          SizedBox(width: 80, child: Text(label)),
          Expanded(
            child: DropdownButtonFormField<T>(
              key: ValueKey('$fieldKey-$value'),
              initialValue: value,
              isExpanded: true,
              decoration: const InputDecoration(
                  isDense: true, border: OutlineInputBorder()),
              items: items
                  .map((i) => DropdownMenuItem<T>(
                        value: i,
                        child: Text(
                          labelMapper != null ? labelMapper(i) : i.toString(),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ))
                  .toList(),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
