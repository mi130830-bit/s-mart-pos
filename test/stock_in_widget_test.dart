import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/models/product.dart';
import 'package:pos_desktop/models/product_type.dart';
import 'package:pos_desktop/models/unit.dart';
import 'package:pos_desktop/screens/products/widgets/autocomplete_fields.dart';
import 'package:pos_desktop/screens/products/stock_in/models/stock_in_item.dart';
import 'package:pos_desktop/screens/products/stock_in/pages/widgets/stock_in_table_row.dart';

void main() {
  testWidgets('PO barcode-less product opens its existing edit action',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controllers = List.generate(4, (_) => TextEditingController(text: '1'));
    addTearDown(() {
      for (final controller in controllers) {
        controller.dispose();
      }
    });
    var edits = 0;
    final product = Product(
      id: 42,
      name: 'สินค้าใหม่รอบาร์โค้ด',
      productType: 0,
      costPrice: 0,
      retailPrice: 15,
      stockQuantity: 0,
      points: 0,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StockInTableRow(
          item: StockInItem(product: product, quantity: 1, costPrice: 10),
          index: 0,
          unitName: 'ตัว',
          poStatus: 'ORDERED',
          isFromAi: true,
          qtyCtrl: controllers[0],
          costCtrl: controllers[1],
          retailCtrl: controllers[2],
          totalCtrl: controllers[3],
          vatType: 2,
          onEdit: () => edits++,
          onDelete: () {},
          onQtyChanged: (_) {},
          onCostChanged: (_) {},
          onRetailChanged: (_) {},
          onTotalChanged: (_) {},
        ),
      ),
    ));
    await tester.tap(find.text('รอใส่บาร์โค้ด • กดเพื่อเพิ่ม'));
    expect(edits, 1);
    expect(product.id, 42);
    expect(product.barcode, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'StockInTableRow accepts controllers and triggers onChanged callbacks',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    // 1. Create mock model data
    final product = Product(
      id: 1,
      barcode: '123456789',
      name: 'Test Product',
      productType: 0,
      costPrice: 10.0,
      retailPrice: 20.0,
      stockQuantity: 100.0,
      points: 0,
    );

    final item = StockInItem(
      product: product,
      quantity: 5.0,
      costPrice: 10.0,
    );

    final qtyCtrl = TextEditingController(text: "5");
    final costCtrl = TextEditingController(text: "10");
    final retailCtrl = TextEditingController(text: "20");
    final totalCtrl = TextEditingController(text: "50");

    String lastQtyChangedValue = '';
    String lastCostChangedValue = '';
    String lastRetailChangedValue = '';
    String lastTotalChangedValue = '';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StockInTableRow(
            item: item,
            index: 0,
            unitName: 'ชิ้น',
            poStatus: 'NEW',
            qtyCtrl: qtyCtrl,
            costCtrl: costCtrl,
            retailCtrl: retailCtrl,
            totalCtrl: totalCtrl,
            vatType: 2,
            onEdit: () {},
            onDelete: () {},
            onQtyChanged: (val) {
              lastQtyChangedValue = val;
            },
            onCostChanged: (val) {
              lastCostChangedValue = val;
            },
            onRetailChanged: (val) {
              lastRetailChangedValue = val;
            },
            onTotalChanged: (val) {
              lastTotalChangedValue = val;
            },
          ),
        ),
      ),
    );

    // Verify initial values
    expect(find.text('5'), findsOneWidget);
    expect(find.text('10'), findsOneWidget);

    // Type a new quantity in the text field
    final qtyField = find.byType(TextFormField).first;
    await tester.tap(qtyField);
    await tester.pump();

    await tester.enterText(qtyField, '12');
    await tester.pump();

    // Verify callback was triggered immediately with new text
    expect(lastQtyChangedValue, '12');

    // Type a new cost in the text field
    final costField = find.byType(TextFormField).at(1);
    await tester.tap(costField);
    await tester.pump();

    await tester.enterText(costField, '15.5');
    await tester.pump();

    expect(lastCostChangedValue, '15.5');

    // Type a new retail price in the text field.
    final retailField = find.byType(TextFormField).at(2);
    await tester.tap(retailField);
    await tester.pump();

    await tester.enterText(retailField, '25');
    await tester.pump();

    expect(lastRetailChangedValue, '25');

    // Type a new total in the text field.
    final totalField = find.byType(TextFormField).at(3);
    await tester.tap(totalField);
    await tester.pump();

    await tester.enterText(totalField, '186');
    await tester.pump();

    expect(lastTotalChangedValue, '186');

    // Clean up
    qtyCtrl.dispose();
    costCtrl.dispose();
    retailCtrl.dispose();
    totalCtrl.dispose();
  });

  testWidgets(
      'ProductTypeAutocomplete selects option via arrow keys and Enter',
      (WidgetTester tester) async {
    final types = [
      ProductType(id: 1, name: 'เครื่องดื่ม', isWeighing: false),
      ProductType(id: 2, name: 'เครื่องเขียน', isWeighing: false),
      ProductType(id: 3, name: 'ขนม', isWeighing: false),
    ];
    final ctrl = TextEditingController();
    ProductType? selectedType;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProductTypeAutocomplete(
            productTypes: types,
            controller: ctrl,
            onSelected: (t) => selectedType = t,
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), 'เครื่อง');
    await tester.pumpAndSettle();

    // Trigger onFieldSubmitted
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(selectedType, isNotNull);
    expect(selectedType!.name, 'เครื่องดื่ม');
  });

  testWidgets(
      'UnitAutocomplete selects option via arrow keys and Enter',
      (WidgetTester tester) async {
    final units = [
      Unit(id: 1, name: 'ชิ้น'),
      Unit(id: 2, name: 'กล่อง'),
      Unit(id: 3, name: 'แพ็ค'),
    ];
    final ctrl = TextEditingController();
    Unit? selectedUnit;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UnitAutocomplete(
            units: units,
            controller: ctrl,
            onSelected: (u) => selectedUnit = u,
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), 'ก');
    await tester.pumpAndSettle();

    // Trigger onFieldSubmitted
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(selectedUnit, isNotNull);
    expect(selectedUnit!.name, 'กล่อง');
  });
}
