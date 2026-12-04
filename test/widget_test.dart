import 'package:flutter_test/flutter_test.dart';
import 'package:flox/main.dart';

void main() {
  testWidgets('FLOX app smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const FloxApp());
  });
}
