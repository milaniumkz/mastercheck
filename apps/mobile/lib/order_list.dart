import 'package:flutter/material.dart';

class OrderList extends StatefulWidget {
  const OrderList(
      {super.key,
      required this.specialist,
      required this.load,
      required this.open,
      required this.close,
      this.returnedOrder});

  final bool specialist;
  final Map<String, dynamic>? returnedOrder;
  final Future<void> Function(String id) open;
  final VoidCallback close;
  final Future<Map<String, dynamic>> Function(bool history, String? cursor)
      load;

  @override
  State<OrderList> createState() => _OrderListState();
}

class _OrderListState extends State<OrderList> {
  final orders = <Map<String, dynamic>>[];
  bool history = false;
  bool loading = true;
  bool opening = false;
  bool retryMore = false;
  final scroll = ScrollController();
  String? cursor;
  String? error;

  @override
  void initState() {
    super.initState();
    fetch();
  }

  @override
  void didUpdateWidget(covariant OrderList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final updated = widget.returnedOrder;
    if (updated == null || identical(updated, oldWidget.returnedOrder)) return;
    final index = orders.indexWhere((order) => order['id'] == updated['id']);
    if (index == -1) return;
    final archived =
        updated['status'] == 'accepted' || updated['status'] == 'cancelled';
    if (archived == history) {
      orders[index] = {...orders[index], ...updated};
    } else {
      orders.removeAt(index);
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> open(String id) async {
    setState(() {
      opening = true;
    });
    try {
      await widget.open(id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось открыть заказ.')),
        );
      }
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Future<void> fetch({bool more = false}) async {
    setState(() {
      if (!more) {
        orders.clear();
        cursor = null;
      }
      loading = true;
      retryMore = more;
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
    if (loading || opening || history == value) return;
    if (scroll.hasClients) scroll.jumpTo(0);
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
          leading: IconButton(
            tooltip: 'Назад',
            icon: const BackButtonIcon(),
            onPressed: opening ? null : widget.close,
          ),
          actions: [
            IconButton(
              onPressed: loading || opening ? null : () => fetch(),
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
                controller: scroll,
                padding: const EdgeInsets.all(16),
                children: [
                  Wrap(spacing: 8, children: [
                    ChoiceChip(
                        label: const Text('Текущие'),
                        selected: !history,
                        onSelected:
                            loading || opening ? null : (_) => choose(false)),
                    ChoiceChip(
                        label: const Text('История'),
                        selected: history,
                        onSelected:
                            loading || opening ? null : (_) => choose(true)),
                  ]),
                  const SizedBox(height: 12),
                  if (opening) const LinearProgressIndicator(),
                  for (final order in orders)
                    Card(
                      key: ValueKey(order['id']),
                      child: ListTile(
                        leading: const Icon(Icons.receipt_long_outlined),
                        title: Text(order['title'] as String),
                        subtitle: Text(status(order['status'])),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: opening || loading
                            ? null
                            : () => open(order['id'] as String),
                      ),
                    ),
                  if (loading)
                    const Center(child: CircularProgressIndicator())
                  else if (error != null) ...[
                    Semantics(liveRegion: true, child: Text(error!)),
                    TextButton(
                        onPressed: () => fetch(more: retryMore),
                        child: const Text('Повторить')),
                  ] else if (orders.isEmpty && cursor == null)
                    Text(history
                        ? 'История заказов пока пуста.'
                        : 'Текущих заказов пока нет.')
                  else if (cursor != null)
                    OutlinedButton(
                        onPressed: opening ? null : () => fetch(more: true),
                        child: const Text('Показать ещё')),
                ],
              ),
            ),
          ),
        ),
      );
}
