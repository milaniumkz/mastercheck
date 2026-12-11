import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mastercheck_mobile/master_application.dart';

void main() {
  testWidgets('Master application validates work and preserves the draft',
      (tester) async {
    final draft = MasterApplicationDraft();
    await tester.pumpWidget(MaterialApp(
      home: MasterApplicationPage(
        draft: draft,
        loadServices: () async => [
          (
            id: 'assembly',
            name: 'Сборка мебели',
            group: 'Мебель',
            searchTerms: ''
          ),
        ],
      ),
    ));
    expect(find.text('Шаг 1 из 5'), findsOneWidget);
    await tester.tap(find.text('Продолжить без документа'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Далее'));
    await tester.pumpAndSettle();
    expect(find.text('Выберите хотя бы один вид работ.'), findsOneWidget);
    await tester.tap(find.text('Выбрать виды работ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Мебель'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сборка мебели'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Далее'));
    await tester.pumpAndSettle();
    expect(find.text('Шаг 3 из 5'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), 'Шкаф');
    await tester.enterText(
        find.byType(TextFormField).at(1), 'Собран и отрегулирован');
    await tester.tap(find.text('Далее'));
    await tester.pumpAndSettle();
    expect(find.text('Проверьте анкету'), findsOneWidget);
    await tester.tap(find.text('Сохранить черновик'));
    await tester.pumpAndSettle();
    expect(find.text('Шаг 5 из 5'), findsOneWidget);
    expect(draft.reviewed, isTrue);
    expect(draft.services.keys, ['assembly']);
    expect(draft.portfolioTitle, 'Шкаф');
  });
}
