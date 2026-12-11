import 'package:flutter/material.dart';

class EstimateEditor extends StatefulWidget {
  const EstimateEditor({super.key, required this.service, required this.save});

  final String service;
  final Future<void> Function(Map<String, dynamic>) save;

  @override
  State<EstimateEditor> createState() => _EstimateEditorState();
}

class _EstimateLine {
  _EstimateLine([String title = ''])
      : title = TextEditingController(text: title);
  final TextEditingController title;
  final criteria = TextEditingController();
  final price = TextEditingController();

  void dispose() {
    title.dispose();
    criteria.dispose();
    price.dispose();
  }

  int? get amount {
    final match =
        RegExp(r'^(\d{1,12})(?:[.,](\d{1,2}))?$').firstMatch(price.text.trim());
    if (match == null) return null;
    return int.parse(match[1]!) * 100 +
        int.parse((match[2] ?? '').padRight(2, '0'));
  }
}

class _EstimateEditorState extends State<EstimateEditor> {
  final form = GlobalKey<FormState>();
  final workDate = TextEditingController();
  final workTime = TextEditingController();
  final materials = TextEditingController();
  late final lines = [_EstimateLine(widget.service)];
  String? error;
  bool saving = false;

  @override
  void dispose() {
    for (final line in lines) {
      line.dispose();
    }
    workDate.dispose();
    workTime.dispose();
    materials.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final visibleFieldsValid = form.currentState!.validate();
    if (!visibleFieldsValid ||
        lines.any((line) =>
            line.title.text.trim().isEmpty ||
            line.criteria.text.trim().isEmpty ||
            line.amount == null)) {
      setState(() =>
          error = 'Заполните название, критерий и стоимость каждой работы.');
      return;
    }
    final total = lines.fold(0, (sum, line) => sum + line.amount!);
    if (total < 2) {
      setState(() => error = 'Укажите положительную сумму сметы.');
      return;
    }
    final date = workDate.text.trim();
    final time = workTime.text.trim();
    final termsText = materials.text.trim();
    final parsed = DateTime.tryParse(date);
    if (date.isNotEmpty &&
        (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
            parsed == null ||
            parsed.toIso8601String().split('T').first != date)) {
      setState(() => error = 'Укажите существующую дату в формате ГГГГ-ММ-ДД.');
      return;
    }
    if (time.isNotEmpty &&
        (date.isEmpty ||
            !RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(time))) {
      setState(() => error = 'Для времени укажите дату и формат ЧЧ:ММ.');
      return;
    }
    final terms = {
      if (date.isNotEmpty) 'workDate': date,
      if (time.isNotEmpty) 'workTime': time,
      if (termsText.isNotEmpty) 'materials': termsText,
    };
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.save({
        if (terms.isNotEmpty) 'terms': terms,
        'works': [
          for (final line in lines)
            <String, dynamic>{
              'title': line.title.text.trim(),
              'acceptanceCriteria': line.criteria.text.trim(),
              'amount': {'currency': 'KZT', 'amountTiyn': line.amount},
            },
        ],
      });
      if (mounted) Navigator.pop(context, true);
    } catch (exception) {
      if (mounted)
        setState(() {
          saving = false;
          error = exception is StateError
              ? exception.message
              : 'Не удалось сохранить смету.';
        });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Смета для клиента')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Form(
                key: form,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text('Объём работ',
                        style: Theme.of(context).textTheme.headlineSmall),
                    for (final (index, line) in lines.indexed)
                      Card(
                        key: ObjectKey(line),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(children: [
                            input(line.title, 'Работа ${index + 1}'),
                            input(
                                line.criteria, 'Критерий приёмки ${index + 1}'),
                            input(line.price, 'Стоимость ${index + 1}, ₸',
                                amount: line),
                            if (lines.length > 1)
                              TextButton(
                                onPressed: saving
                                    ? null
                                    : () {
                                        setState(() => lines.remove(line));
                                        WidgetsBinding.instance
                                            .addPostFrameCallback(
                                                (_) => line.dispose());
                                      },
                                child: Text('Удалить работу ${index + 1}'),
                              ),
                          ]),
                        ),
                      ),
                    if (lines.length < 30)
                      OutlinedButton(
                        onPressed: saving
                            ? null
                            : () => setState(() => lines.add(_EstimateLine())),
                        child: const Text('Добавить работу'),
                      ),
                    const SizedBox(height: 12),
                    Text('Дата и материалы',
                        style: Theme.of(context).textTheme.titleLarge),
                    TextField(
                      controller: workDate,
                      enabled: !saving,
                      decoration: const InputDecoration(
                        labelText: 'Дата выполнения',
                        hintText: 'ГГГГ-ММ-ДД',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: workTime,
                      enabled: !saving,
                      decoration: const InputDecoration(
                        labelText: 'Время в Павлодаре',
                        hintText: 'ЧЧ:ММ',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: materials,
                      enabled: !saving,
                      maxLength: 500,
                      maxLines: 2,
                      decoration: const InputDecoration(
                          labelText: 'Условия по материалам'),
                    ),
                    if (error != null)
                      Semantics(liveRegion: true, child: Text(error!)),
                    FilledButton(
                        onPressed: saving ? null : submit,
                        child: const Text('Передать клиенту смету')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  Widget input(TextEditingController controller, String label,
          {_EstimateLine? amount}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextFormField(
          controller: controller,
          enabled: !saving,
          keyboardType: amount == null
              ? TextInputType.text
              : const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label),
          validator: (_) {
            if (amount != null)
              return amount.amount == null ? 'Введите сумму в тенге' : null;
            return controller.text.trim().isEmpty ? 'Заполните поле' : null;
          },
        ),
      );
}
