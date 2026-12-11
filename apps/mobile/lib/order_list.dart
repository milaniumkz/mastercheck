import 'package:flutter/material.dart';

class OrderList extends StatefulWidget {
  const OrderList({super.key, required this.specialist, required this.load});

  final bool specialist;
  final Future<Map<String, dynamic>> Function(bool history, String? cursor)
      load;

  @override
  State<OrderList> createState() => _OrderListState();
}

class _OrderListState extends State<OrderList> {
  final orders = <Map<String, dynamic>>[];
  bool history = false;
  bool loading = true;
  String? cursor;
  String? error;

  @override
  void initState() {
    super.initState();
    fetch();
  }

  Future<void> fetch({bool more = false}) async {
    setState(() {
      if (!more) {
        orders.clear();
        cursor = null;
      }
      loading = true;
      error = null;
    });
    try {
      final result = await widget.load(history, more ? cursor : null);
      if (!mounted) return;
      setState(() {
        orders.addAll((result['items'] as List).cast<Map<String, dynamic>>());
        cursor = result['nextCursor'] as String?;
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Не удалось загрузить заказы');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void choose(bool value) {
    if (loading || history == value) return;
    setState(() => history = value);
    fetch();
  }

  String status(Object? value) => switch (value) {
        'draft' => 'Черновик',
        'assigned' => 'Мастер назначен',
        'estimate_agreed' => 'Ожидает оплаты',
        'paid' => 'Оплачено',
        'in_progress' => 'В работе',
        'handover' => 'Ожидает приёмки',
        'accepted' => 'Завершён',
        'cancelled' => 'Отменён',
        _ => 'Статус уточняется',
      };

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.specialist ? 'Рабочие заказы' : 'Мои заказы'),
          actions: [
            IconButton(
              onPressed: loading ? null : () => fetch(),
              tooltip: 'Обновить список',
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Wrap(spacing: 8, children: [
                    ChoiceChip(
                        label: const Text('Текущие'),
                        selected: !history,
                        onSelected: loading ? null : (_) => choose(false)),
                    ChoiceChip(
                        label: const Text('История'),
                        selected: history,
                        onSelected: loading ? null : (_) => choose(true)),
                  ]),
                  const SizedBox(height: 12),
                  for (final order in orders)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.receipt_long_outlined),
                        title: Text(order['title'] as String),
                        subtitle: Text(status(order['status'])),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () =>
                            Navigator.pop(context, order['id'] as String),
                      ),
                    ),
                  if (loading)
                    const Center(child: CircularProgressIndicator())
                  else if (error != null) ...[
                    Semantics(liveRegion: true, child: Text(error!)),
                    TextButton(
                        onPressed: () => fetch(more: orders.isNotEmpty),
                        child: const Text('Повторить')),
                  ] else if (orders.isEmpty)
                    Text(history
                        ? 'История заказов пока пуста.'
                        : 'Текущих заказов пока нет.')
                  else if (cursor != null)
                    OutlinedButton(
                        onPressed: () => fetch(more: true),
                        child: const Text('Показать ещё')),
                ],
              ),
            ),
          ),
        ),
      );
}
