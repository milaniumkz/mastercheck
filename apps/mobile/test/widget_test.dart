import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mastercheck_mobile/main.dart';

void main() {
  testWidgets('opens catalog and reaches the fixed Kaspi estimate', (tester) async {
    await tester.pumpWidget(const MasterCheckApp());
    expect(find.text('Кого ищем?'), findsOneWidget);
    expect(find.text('Павлодар'), findsOneWidget);
    await tester.tap(find.text('Сборка мебели'));
    await tester.pumpAndSettle();
    expect(find.text('Сборка мебели'), findsOneWidget);
    final pay = find.text('Оплатить через Kaspi');
    await tester.scrollUntilVisible(pay, 110);
    await tester.tap(pay);
    await tester.pumpAndSettle();
    expect(find.text('Показать успешную оплату'), findsOneWidget);
  });
  testWidgets('customer authenticates with demo code and returns to catalog', (tester) async {
    await tester.pumpWidget(const MasterCheckApp());
    await tester.tap(find.byTooltip('Войти'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Продолжить как клиент'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Получить код в WhatsApp'));
    await tester.pumpAndSettle();
    expect(find.text('Код из WhatsApp'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('otp-field')), '2468');
    await tester.tap(find.widgetWithText(FilledButton, 'Войти'));
    await tester.pumpAndSettle();
    expect(find.text('Кого ищем?'), findsOneWidget);
  });
}
