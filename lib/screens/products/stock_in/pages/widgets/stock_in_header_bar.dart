import 'package:flutter/material.dart';
import '../../../../../widgets/common/custom_buttons.dart';

class StockInHeaderBar extends StatelessWidget {
  final String title;
  final bool showActionControls;
  final TextEditingController barcodeCtrl;
  final FocusNode barcodeFocusNode;
  final bool isBarcodeLookupInProgress;
  final ValueChanged<String> onBarcodeChanged;
  final VoidCallback onSubmitBarcode;
  final VoidCallback onCreateNewProduct;
  final VoidCallback onAddProduct;

  const StockInHeaderBar({
    super.key,
    required this.title,
    required this.showActionControls,
    required this.barcodeCtrl,
    required this.barcodeFocusNode,
    required this.isBarcodeLookupInProgress,
    required this.onBarcodeChanged,
    required this.onSubmitBarcode,
    required this.onCreateNewProduct,
    required this.onAddProduct,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          if (showActionControls) ...[
            SizedBox(
              width: 360,
              child: TextField(
                key: const Key('stock-in-barcode-input'),
                controller: barcodeCtrl,
                focusNode: barcodeFocusNode,
                autofocus: true,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: 'สแกนบาร์โค้ดเพื่อเพิ่มสินค้า',
                  hintText: 'สแกนแล้วเพิ่มรายการทันที',
                  prefixIcon: const Icon(Icons.qr_code_scanner),
                  suffixIcon: isBarcodeLookupInProgress
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          ),
                        )
                      : null,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: onBarcodeChanged,
                onSubmitted: (_) => onSubmitBarcode(),
              ),
            ),
            const SizedBox(width: 10),
            CustomButton(
              onPressed: onCreateNewProduct,
              icon: Icons.add_box,
              label: 'สร้างสินค้าใหม่',
              backgroundColor: Colors.teal,
              foregroundColor: Colors.white,
            ),
            const SizedBox(width: 10),
            CustomButton(
              onPressed: onAddProduct,
              icon: Icons.add_shopping_cart,
              label: 'เพิ่มสินค้า (F1)',
              backgroundColor: Colors.indigo,
              foregroundColor: Colors.white,
            ),
          ],
        ],
      ),
    );
  }
}
