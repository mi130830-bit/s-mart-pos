import 'package:flutter_test/flutter_test.dart';
import 'package:check_pieces/main.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const CheckRakhaApp());
    expect(find.byType(CheckRakhaApp), findsOneWidget);
  });
}
