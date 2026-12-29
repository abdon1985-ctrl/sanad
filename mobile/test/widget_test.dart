import 'package:flutter_test/flutter_test.dart';
import 'package:sanad_app/main.dart';

void main() {
  testWidgets('SanadApp renders Arabic shell navigation', (tester) async {
    await tester.pumpWidget(const SanadApp());
    expect(find.text('الرئيسية'), findsOneWidget);
    expect(find.text('التفويضات'), findsOneWidget);
    expect(find.text('التنفيذ'), findsOneWidget);
    expect(find.text('السجل'), findsOneWidget);
  });
}
