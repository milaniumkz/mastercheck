import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mastercheck_mobile/order_list.dart';

void main() {
  testWidgets('updates a returned order and removes it when archived',
      (tester) async {
    var loads = 0;
    Map<String, dynamic>? returned;
    late StateSetter update;

    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (context, setState) {
        update = setState;
        return OrderList(
          specialist: false,
          returnedOrder: returned,
          open: (_) async {},
          close: () {},
          load: (history, cursor) async {
            loads++;
            return {
              'items': [
                {
                  'id': 'first',
                  'title': 'Сборка',
                  'status': history ? 'accepted' : 'handover',
                },
              ],
              'nextCursor': history ? null : 'first',
            };
          },
        );
      }),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Ожидает приёмки'), findsOneWidget);

    update(() => returned = {'id': 'first', 'status': 'in_progress'});
    await tester.pumpAndSettle();
    expect(find.text('В работе'), findsOneWidget);
    expect(loads, 1);

    update(() => returned = {'id': 'first', 'status': 'accepted'});
    await tester.pumpAndSettle();
    expect(find.text('Сборка'), findsNothing);
    expect(find.text('Показать ещё'), findsOneWidget);
    expect(loads, 1);

    await tester.tap(find.text('История'));
    await tester.pumpAndSettle();
    expect(find.text('Завершён'), findsOneWidget);
    expect(loads, 2);
  });
}
