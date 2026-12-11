import 'package:flutter/material.dart';

import 'service_picker.dart';
import 'mastercheck_design.dart';

class MasterApplicationDraft {
  int step = 0;
  String city = 'Павлодар';
  final Map<String, Service> services = {};
  String workName = '';
  String portfolioTitle = '';
  String portfolioDescription = '';
  bool reviewed = false;
}

class MasterApplicationPage extends StatefulWidget {
  const MasterApplicationPage({
    super.key,
    required this.draft,
    required this.loadServices,
    this.onChanged,
  });

  final MasterApplicationDraft draft;
  final Future<List<Service>> Function() loadServices;
  final VoidCallback? onChanged;

  @override
  State<MasterApplicationPage> createState() => _MasterApplicationPageState();
}

class _MasterApplicationPageState extends State<MasterApplicationPage> {
  static const titles = [
    'Документ',
    'Виды работ',
    'Портфолио',
    'Сводка',
    'Статус анкеты',
  ];

  MasterApplicationDraft get draft => widget.draft;
  String? _error;
  bool _selecting = false;

  Future<void> _chooseService() async {
    setState(() {
      _selecting = true;
      _error = null;
    });
    try {
      final services = await widget.loadServices();
      if (!mounted) return;
      final chosen = await showServicePicker(context, services);
      if (chosen != null && mounted) {
        setState(() => draft.services[chosen.id] = chosen);
        widget.onChanged?.call();
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Не удалось загрузить каталог.');
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  void _step(int next) => setState(() {
        draft.step = next;
        _error = null;
        widget.onChanged?.call();
      });

  void _next() {
    final error = switch (draft.step) {
      1 when draft.city.trim().isEmpty => 'Укажите город.',
      1 when draft.services.isEmpty => 'Выберите хотя бы один вид работ.',
      2
          when draft.portfolioTitle.trim().isEmpty ||
              draft.portfolioDescription.trim().isEmpty =>
        'Заполните название и описание работы.',
      _ => null,
    };
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    if (draft.step == 3) draft.reviewed = true;
    _step(draft.step + 1);
  }

  Widget _field(String label, String value, ValueChanged<String> onChanged,
      {int maxLines = 1, int maxLength = 100}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        initialValue: value,
        onChanged: (value) {
          onChanged(value);
          widget.onChanged?.call();
        },
        maxLines: maxLines,
        maxLength: maxLength,
        decoration: InputDecoration(labelText: label, alignLabelWithHint: true),
      ),
    );
  }

  List<Widget> _content() => switch (draft.step) {
        0 => const [
            Card(
              child: ListTile(
                leading: Icon(Icons.badge_outlined),
                title: Text('Подтверждение личности'),
                subtitle: Text(
                    'Проверка пока недоступна. Продолжите заполнение черновика без документа.'),
              ),
            ),
          ],
        1 => [
            _field('Город', draft.city, (value) => draft.city = value),
            OutlinedButton.icon(
              onPressed: _selecting ? null : _chooseService,
              icon: const Icon(Icons.add),
              label: const Text('Выбрать виды работ'),
            ),
            for (final service in draft.services.values)
              CheckboxListTile(
                value: true,
                title: Text(service.name),
                subtitle: Text(service.group),
                onChanged: (_) => setState(() {
                  draft.services.remove(service.id);
                  widget.onChanged?.call();
                }),
              ),
            const SizedBox(height: 12),
            _field('Своя работа (необязательно)', draft.workName,
                (value) => draft.workName = value),
          ],
        2 => [
            _field('Название работы', draft.portfolioTitle,
                (value) => draft.portfolioTitle = value),
            _field('Что сделали и какой результат', draft.portfolioDescription,
                (value) => draft.portfolioDescription = value,
                maxLines: 4, maxLength: 600),
          ],
        3 => [
            ListTile(
              leading: const Icon(Icons.badge_outlined),
              title: const Text('Документ'),
              subtitle: const Text('Ожидает подключения проверки'),
              onTap: () => _step(0),
            ),
            ListTile(
              leading: const Icon(Icons.handyman_outlined),
              title: const Text('Виды работ'),
              subtitle: Text([
                draft.city.trim(),
                ...draft.services.values.map((service) => service.name),
                if (draft.workName.trim().isNotEmpty) draft.workName.trim(),
              ].join(' · ')),
              onTap: () => _step(1),
            ),
            ListTile(
              leading: const Icon(Icons.work_outline),
              title: Text(draft.portfolioTitle.trim()),
              subtitle: Text(draft.portfolioDescription.trim()),
              onTap: () => _step(2),
            ),
          ],
        _ => const [
            Card(
              child: ListTile(
                leading: Icon(Icons.edit_document),
                title: Text('Черновик сохранён'),
                subtitle: Text(
                    'Отправка на проверку станет доступна после подключения подтверждения личности.'),
              ),
            ),
          ],
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[draft.step]),
        actions: const [
          Padding(padding: EdgeInsets.only(right: 16), child: MasterCheckMark())
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              key: ValueKey(draft.step),
              padding: const EdgeInsets.all(20),
              children: [
                Text('Шаг ${draft.step + 1} из ${titles.length}'),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                    value: (draft.step + 1) / titles.length),
                const SizedBox(height: 16),
                Text(
                    const [
                      'Подтвердите личность',
                      'Что вы умеете?',
                      'Добавьте первый пример',
                      'Проверьте анкету',
                      'Статус анкеты',
                    ][draft.step],
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    )),
                const SizedBox(height: 16),
                ..._content(),
                if (_error != null)
                  Semantics(liveRegion: true, child: Text(_error!)),
                const SizedBox(height: 16),
                if (draft.step < titles.length - 1)
                  FilledButton(
                    onPressed: _selecting ? null : _next,
                    child: Text(switch (draft.step) {
                      0 => 'Продолжить без документа',
                      3 => 'Сохранить черновик',
                      _ => 'Далее',
                    }),
                  ),
                if (draft.step > 0)
                  TextButton(
                    onPressed: _selecting ? null : () => _step(draft.step - 1),
                    child: const Text('Предыдущий шаг'),
                  ),
                OutlinedButton(
                  onPressed: _selecting ? null : () => Navigator.pop(context),
                  child: const Text('Вернуться в профиль'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
