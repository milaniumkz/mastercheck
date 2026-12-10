import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'controller.dart';
import 'domain.dart';
import 'staging.dart';
import 'provider_login.dart';

const _forest = Color(0xff102f28);
const _green = Color(0xff087251);
const _mint = Color(0xffe2f0e8);
const _paper = Color(0xfff7f5ef);
const _white = Color(0xfffffefa);
const _ink = Color(0xff102e27);
const _muted = Color(0xff53675f);
const _line = Color(0xffd8e1d8);
const _sand = Color(0xfff8e8d8);
const _rust = Color(0xff924828);

void main() => runApp(const MasterCheckApp());

String money(int amount) {
  final main = (amount ~/ 100).toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ',
  );
  return '$main${amount % 100 == 0 ? '' : ',${(amount % 100).toString().padLeft(2, '0')}'} ₸';
}

class MasterCheckApp extends StatelessWidget {
  const MasterCheckApp({super.key, this.controller});
  final FrontController? controller;
  @override
  Widget build(BuildContext context) {
    const mode = String.fromEnvironment('MASTERCHECK_FRONT_MODE', defaultValue: 'demo');
    final scheme = ColorScheme.fromSeed(seedColor: _green, brightness: Brightness.light,
      primary: _green, surface: _white, onSurface: _ink);
    return MaterialApp(
      title: 'МастерЧек', debugShowCheckedModeBanner: false, restorationScopeId: 'mastercheck-$mode',
      theme: ThemeData(
        useMaterial3: true, colorScheme: scheme, scaffoldBackgroundColor: _paper,
        filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        )),
        outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 46), foregroundColor: _forest,
          side: const BorderSide(color: Color(0xffbdcfc3)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        )),
        inputDecorationTheme: InputDecorationTheme(
          filled: true, fillColor: _white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      home: switch (mode) {
        'demo' when !kReleaseMode => _Home(controller: controller),
        'staging' when !kReleaseMode => const StagingHome(),
        'provider-auth' => const ProviderLogin(),
        _ => const _DisabledRelease(),
      },
    );
  }
}

class _DisabledRelease extends StatelessWidget {
  const _DisabledRelease();
  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(child: Padding(padding: EdgeInsets.all(32), child: Text(
      'Релиз не активирован. Этот комплект содержит только демонстрационный режим.',
      textAlign: TextAlign.center,
    ))),
  );
}

class _Home extends StatefulWidget {
  const _Home({this.controller});
  final FrontController? controller;
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> with RestorationMixin {
  late final FrontController c;
  final _draftSnapshot = RestorableString('');
  final _phone = TextEditingController(text: '+7 700 000 00 00');
  final _otp = TextEditingController();
  bool _restoring = false;
  @override
  String get restorationId => 'prototype-shell';
  @override
  void initState() { super.initState(); c = widget.controller ?? FrontController(); c.addListener(_changed); }
  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    _restoring = true;
    registerForRestoration(_draftSnapshot, 'synthetic-draft');
    try {
      if (_draftSnapshot.value.isNotEmpty) {
        final map = jsonDecode(_draftSnapshot.value);
        if (map is Map<String, dynamic>) c.restoreDraft(MasterDraft.fromDemoSnapshot(map));
      }
    } catch (_) { /* Invalid local synthetic snapshot is ignored. */ }
    _restoring = false;
  }

  void _changed() {
    if (!mounted) return;
    if (!_restoring) _draftSnapshot.value = jsonEncode(c.draft.toDemoSnapshot());
    setState(() {});
  }

  @override
  void dispose() {
    c.removeListener(_changed);
    if (widget.controller == null) c.dispose();
    _phone.dispose(); _otp.dispose(); _draftSnapshot.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nav = c.screen == Screen.home ? 0 :
        (c.screen == Screen.profile || c.screen == Screen.roles || c.screen == Screen.masterStatus) ? 2 : 1;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _white, surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: false,
        leading: c.screen == Screen.home ? null :
          IconButton(tooltip: 'Назад', onPressed: c.back, icon: const Icon(Icons.arrow_back_rounded)),
        titleSpacing: c.screen == Screen.home ? 16 : 0,
        title: const Row(children: [
          _BrandMark(),
          SizedBox(width: 9),
          Flexible(child: Text('МастерЧек', overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -.75))),
        ]),
        actions: [
          const Padding(padding: EdgeInsets.only(right: 8), child: Center(child: _City())),
          IconButton(icon: const Icon(Icons.person_outline_rounded), tooltip: c.authenticated ? 'Профиль' : 'Войти',
              onPressed: () => c.goto(c.authenticated ? Screen.profile : Screen.roles)),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            key: ValueKey(c.screen), padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
            children: [
              const Align(alignment: Alignment.centerLeft,
                child: _Tag('ДЕМОНСТРАЦИЯ · БЕЗ РЕАЛЬНЫХ ПЛАТЕЖЕЙ', small: true)),
              const SizedBox(height: 12),
              ..._body(),
              if (c.error case final text?) ...[
                const SizedBox(height: 8),
                Semantics(liveRegion: true, child: _Notice('Проверьте данные', text, warn: true)),
              ],
            ],
          ),
        )),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: nav, height: 62,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Главная'),
          NavigationDestination(icon: Icon(Icons.receipt_long_outlined), label: 'Заказы'),
          NavigationDestination(icon: Icon(Icons.person_outline_rounded), label: 'Профиль'),
        ],
        onDestinationSelected: (i) {
          if (i == 0) c.goto(Screen.home);
          if (i == 1) c.openOrder();
          if (i == 2) c.goto(c.authenticated ? Screen.profile : Screen.roles);
        },
      ),
    );
  }

  List<Widget> _body() => switch (c.screen) {
    Screen.home => _catalog(),
    Screen.roles => _roles(),
    Screen.phone => _identity(false),
    Screen.code => _identity(true),
    Screen.profile => _profile(),
    Screen.master => _master(),
    Screen.review => _review(),
    Screen.masterStatus => _status(),
    Screen.estimate => _estimate(),
    Screen.handover => _handover(),
    Screen.quality => _quality(),
    Screen.act => _act(),
    Screen.dispute => _dispute(),
    Screen.payout => _payout(),
  };

  List<Widget> _catalog() => [
    const _Heading('Мастера в Павлодаре', 'Кого ищем?', 'Проверим мастера и поможем принять работу по смете.'),
    const _Hero(),
    const _Section('Популярное рядом'),
    _Choice(Icons.chair_outlined, 'Сборка мебели', 'Шкафы, столы и стеллажи', () => c.startOrder(WorkKind.assembly)),
    _Choice(Icons.auto_awesome_outlined, 'Уборка после ремонта', 'С понятным чек-листом результата', () => c.startOrder(WorkKind.cleaning)),
    const _Section('Проверенный специалист'),
    const _Card(child: _MasterBadge()),
    OutlinedButton(onPressed: () => c.goto(c.authenticated ? Screen.profile : Screen.roles),
        child: Text(c.authenticated ? 'Открыть профиль' : 'Войти или стать мастером')),
  ];

  List<Widget> _roles() => [
    const _Heading('Один аккаунт', 'Как хотите начать?', 'Клиенту достаточно телефона. Роль мастера можно добавить потом.'),
    _Choice(Icons.home_outlined, 'Продолжить как клиент', 'Найти мастера и заказать работу', () => c.beginRole(AccountRole.client)),
    _Choice(Icons.handyman_outlined, 'Стать мастером', 'Документ личности, список работ и портфолио', () => c.beginRole(AccountRole.master)),
  ];

  List<Widget> _identity(bool code) => [
    _Heading(c.targetRole == AccountRole.client ? 'Вход для клиента' : 'Вход для мастера',
      code ? 'Код из WhatsApp' : 'Вход по телефону',
      code ? 'Введите код для демонстрационного входа.' : 'Номер не сохраняется и не передаётся.'),
    TextField(
      key: ValueKey(code ? 'otp-field' : 'phone-field'), controller: code ? _otp : _phone,
      keyboardType: code ? TextInputType.number : TextInputType.phone,
      maxLength: code ? 4 : 22, decoration: InputDecoration(labelText: code ? 'Одноразовый код' : 'Номер телефона'),
      onSubmitted: (s) { if (code) { c.verifyCode(s); } else { _otp.clear(); c.sendCode(s); } },
    ),
    FilledButton(onPressed: () {
      if (code) { c.verifyCode(_otp.text); } else { _otp.clear(); c.sendCode(_phone.text); }
    }, child: Text(code ? 'Войти' : 'Получить код в WhatsApp')),
    if (code) TextButton(onPressed: c.restartAuth, child: const Text('Изменить номер')),
  ];

  List<Widget> _profile() => [
    const _Heading('Мой аккаунт', 'Профиль', 'Роли и доступы на одном экране.'),
    _Choice(Icons.home_work_outlined, 'Клиент', 'Заказы и безопасная оплата', () => c.beginRole(AccountRole.client)),
    _Choice(Icons.handyman_outlined, c.draft.status == MasterStatus.draft ? 'Анкета мастера' : 'Статус мастера',
      c.mayTakeMasterJob ? 'Доступ открыт' : 'Не одобрен: отклики и выплаты недоступны', () => c.beginRole(AccountRole.master)),
    const _Notice('Конфиденциальность', 'Демо не делает запросов в интернет. Системное восстановление хранит только синтетический черновик.'),
    OutlinedButton(onPressed: () { c.reset(); _otp.clear(); _phone.text = '+7 700 000 00 00'; },
        child: const Text('Сбросить демонстрацию')),
  ];

  List<Widget> _master() {
    final d = c.draft;
    final step = d.step;
    const samples = ['Собрал трёхдверный шкаф', 'Установил настенные полки', 'Убрал квартиру после ремонта'];
    return [
      _Heading('Шаг ${step + 1} из 3 · мастер',
        ['Документ личности', 'Какие работы берёте?', 'Добавьте пример работы'][step],
        ['Используйте цифровой документ или удостоверение / паспорт.',
         'Можно отметить несколько видов работ.',
         'Для демонстрации выберите один из готовых примеров.'][step]),
      LinearProgressIndicator(value: (step + 1) / 3, minHeight: 4, borderRadius: BorderRadius.circular(8)),
      const SizedBox(height: 8),
      if (step == 0) ...[
        _Choice(Icons.verified_user_outlined, 'Цифровой документ', 'Только образец, без подключения реестра',
          () => c.setProof(Proof.digital), selected: d.proof == Proof.digital),
        _Choice(Icons.badge_outlined, 'Удостоверение или паспорт', 'Проверка сотрудником в рабочем сервисе',
          () => c.setProof(Proof.passport), selected: d.proof == Proof.passport),
        const _Notice('Только демонстрация', 'Настоящие документы не загружаются.'),
      ],
      if (step == 1)
        for (final kind in WorkKind.values)
          _Choice(Icons.handyman_outlined, kind.title, kind.example,
            () => c.toggleWork(kind), selected: d.works.contains(kind)),
      if (step == 2) ...[
        if (d.status == MasterStatus.changes) const _Notice('Нужно уточнение', 'Покажите, что именно вы сделали.', warn: true),
        for (var i = 0; i < samples.length; i++)
          _Choice(Icons.work_outline, samples[i], 'Демонстрационный пример',
            () => c.setExample(i), selected: d.example == i),
        OutlinedButton.icon(onPressed: c.togglePhoto, icon: const Icon(Icons.photo_outlined),
          label: Text(d.photo ? 'Убрать демо-фото' : 'Добавить демо-фото (необязательно)')),
        if (d.photo) const _Notice('Фото добавлено', 'В демонстрации используется условное изображение.'),
      ],
      FilledButton(onPressed: c.nextStep, child: Text(step < 2 ? 'Далее' : 'Проверить анкету')),
      TextButton(onPressed: () => c.goto(Screen.profile), child: const Text('Сохранить и выйти')),
    ];
  }

  List<Widget> _review() => [
    const _Heading('Анкета мастера', 'Перед отправкой', 'Проверьте данные и исправьте любой пункт.'),
    _Choice(Icons.badge_outlined, 'Документ', c.draft.proof == Proof.digital ? 'Цифровой образец' : 'Паспорт или удостоверение',
      () => c.editStep(0)),
    _Choice(Icons.handyman_outlined, 'Виды работ', c.draft.works.map((w) => w.title).join(', '), () => c.editStep(1)),
    _Choice(Icons.photo_outlined, 'Портфолио', 'Один пример выполненной работы', () => c.editStep(2)),
    const _Notice('Заказы после проверки', 'До одобрения можно продолжать пользоваться клиентской ролью.'),
    FilledButton(onPressed: c.submitMaster, child: const Text('Отправить на проверку')),
  ];

  List<Widget> _status() {
    final fix = c.draft.status == MasterStatus.changes;
    return [
      _Heading('Анкета мастера', fix ? 'Нужно уточнение' : 'Анкета на проверке',
        'До допуска мастер не может принять заказ или запросить выплату.'),
      _Notice(fix ? 'Запрошены изменения' : 'Анкета получена',
         fix ? 'Уточните пример работы и отправьте заявку повторно.' : 'Статус обновится после решения модератора.', warn: fix),
      if (fix)
        FilledButton(onPressed: () => c.editStep(2), child: const Text('Исправить портфолио'))
      else
        OutlinedButton(onPressed: c.showMasterChanges, child: const Text('Показать запрос уточнения')),
      TextButton(onPressed: () => c.goto(Screen.home), child: const Text('Продолжить как клиент')),
    ];
  }

  Future<void> _confirm(String title, String detail, String label, VoidCallback yes) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(title), content: Text(detail), actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Назад')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(label)),
      ],
    ));
    if (mounted && ok == true) yes();
  }

  List<String> _checklist(WorkKind k) => k == WorkKind.cleaning
      ? ['Убрать пыль с доступных поверхностей', 'Протереть полы и плинтусы', 'Вымыть стёкла изнутри']
      : ['Собрать корпус, полки и ящики', 'Отрегулировать дверцы', 'Проверить ход ящиков'];

  List<Widget> _estimate() {
    final j = c.job!;
    return [
      _Heading('Заказ № МЧ-1042 · смета v1', j.kind.title, 'Сумма и перечень работ фиксируются до начала.'),
      if (j.kind == WorkKind.assembly) const _Card(child: _MasterBadge()),
      _Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const _Section('Что входит в заказ'),
        ..._checklist(j.kind).map((t) => _Tick(t)),
      ])),
      _Card(child: _Amount('Работа мастера', money(j.amount))),
      if (j.payment == PaymentStatus.unpaid) ...[
        const _Notice('Оплата через Kaspi', 'Деньги списываются в пользу платформы. Мастер сможет запросить выплату после приёмки.'),
        FilledButton(onPressed: () => _confirm('Оплата через Kaspi', 'Демонстрация: реального списания нет.',
          'Показать успешную оплату', () => c.updateJob(c.adapter.pay)), child: const Text('Оплатить через Kaspi')),
      ] else ...[
        const _Notice('Оплачено', 'Мастер ещё не получил деньги.'),
        FilledButton(onPressed: () => c.updateJob(c.adapter.submit, next: Screen.handover),
          child: const Text('Показать сдачу работы')),
      ],
    ];
  }

  List<Widget> _handover() {
    final j = c.job!;
    if (j.status == JobStatus.accepted) return [
      const _Heading('Заказ МЧ-1042', 'Работа принята', 'Теперь мастер может запросить выплату. Автоматического перевода нет.'),
      _Card(child: _Amount('Стоимость принятой работы', money(j.amount))),
      OutlinedButton(onPressed: () => c.goto(Screen.payout), child: const Text('Показать выплату мастера')),
    ];
    return [
      _Heading('Заказ МЧ-1042 · работа сдана', 'Примите работу', 'Оплата получена платформой. Исполнителю ещё не перечислена.'),
      _Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Section(j.kind.title), ..._checklist(j.kind).map((t) => _Tick(t)),
      ])),
      if (j.hasIssue || j.inspection == InspectionStatus.booked)
        const _Notice('Приёмка приостановлена', 'Ожидаем проверку или исправление замечания.', warn: true),
      FilledButton(onPressed: j.canAccept && j.inspection != InspectionStatus.booked ? () => _confirm(
        'Принять работу?', 'Работа уже оплачена. После приёмки мастер сможет запросить выплату.',
        'Подтвердить приёмку', () => c.updateJob(c.adapter.accept)) : null,
        child: const Text('Принять работу')),
      OutlinedButton(onPressed: () => c.updateJob(c.adapter.reportIssue, next: Screen.dispute),
        child: const Text('Есть замечания')),
      TextButton(onPressed: () => c.goto(j.inspection == InspectionStatus.defect ? Screen.act : Screen.quality),
        child: Text(j.inspection == InspectionStatus.none ? 'Вызвать отдел качества' : 'Открыть проверку')),
    ];
  }

  List<Widget> _quality() {
    final j = c.job!;
    return [
      const _Heading('Отдельная услуга', 'Проверка на месте', 'Проверяющий сверит результат со сметой и подготовит отчёт.'),
      _Card(child: _Amount('Выезд и отчёт', money(j.inspectionAmount))),
      const _Notice('Оплачивается отдельно', 'Выплата за работу не меняется. Поддержка по претензии доступна бесплатно.'),
      if (j.inspection == InspectionStatus.none) ...[
        Wrap(spacing: 8, children: [
          for (final slot in ['17:00','18:30','19:30'])
            ChoiceChip(label: Text(slot), selected: c.slot == slot, onSelected: (_) => c.chooseSlot(slot)),
        ]),
        FilledButton(onPressed: () => _confirm('Записать выезд?', 'Это отдельная демонстрационная оплата.',
          'Подтвердить выезд', () => c.updateJob((v) => c.adapter.book(v, c.slot))),
          child: const Text('Записать и оплатить выезд')),
      ],
      if (j.inspection == InspectionStatus.booked)
        FilledButton(onPressed: () => c.updateJob(c.adapter.inspect, next: Screen.act),
          child: const Text('Показать акт проверки')),
      if (j.inspection == InspectionStatus.defect)
        OutlinedButton(onPressed: () => c.goto(Screen.act), child: const Text('Открыть акт')),
    ];
  }

  List<Widget> _act() => [
    const _Heading('Отчёт ОК-1042', 'Акт несоответствия', 'Документ виден обеим сторонам. Сам по себе выплату не запускает.'),
    _Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const _Tag('1 замечание', warning: true),
      const SizedBox(height: 8),
      Text(c.job?.kind == WorkKind.cleaning ? 'Осталась пыль на верхней полке' : 'Средняя дверца задевает соседнюю',
        style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 4), const Text('Нужно устранение и повторная сдача.'),
    ])),
    FilledButton(onPressed: () => c.updateJob(c.adapter.reportIssue, next: Screen.dispute),
      child: const Text('Открыть замечание')),
  ];

  List<Widget> _dispute() {
    final j = c.job!;
    if (j.status == JobStatus.refunded) return [
      const _Heading('Заказ закрыт', 'Деньги возвращены', 'В демонстрации возврат подтверждён на исходный платёж.'),
      _Card(child: _Amount('Возврат по работе', money(j.amount))),
      if (j.inspection != InspectionStatus.none)
        const _Notice('Выезд учтён отдельно', 'Оплата завершённой проверки не была автоматически отменена.'),
    ];
    if (j.status == JobStatus.refundPending) return [
      const _Heading('Расчёты', 'Возврат оформляется', 'Запрос отправлен для возврата на исходный платёж.'),
      FilledButton(onPressed: () => c.updateJob(c.adapter.confirmRefund), child: const Text('Показать подтверждение')),
    ];
    return [
      const _Heading('Заказ на разборе', 'Замечание по работе', 'Пока замечание не разрешено, исполнитель не получает деньги.'),
      _Notice(j.masterRefused ? 'Мастер отказался исправлять' : 'Ожидаем ответ мастера',
        'Специалист поддержки отслеживает претензию и доказательства.', warn: true),
      if (!j.masterRefused) ...[
        FilledButton(onPressed: () => c.updateJob(c.adapter.showRefusal), child: const Text('Показать отказ мастера')),
        OutlinedButton(onPressed: () => c.updateJob(c.adapter.repair, next: Screen.handover), child: const Text('Показать исправление')),
      ] else
        FilledButton(onPressed: () => _confirm('Согласовать возврат?', 'Возврат по работе: ${money(j.amount)}.',
          'Подтвердить возврат', () => c.updateJob(c.adapter.requestRefund)),
          child: const Text('Согласовать возврат')),
    ];
  }

  List<Widget> _payout() {
    final j = c.job!;
    return [
      const _Heading('Пример одобренного исполнителя', 'Выплата за работу', 'Демо-кабинет мастера по этому заказу. Вы здесь ничего не переводите.'),
      _Card(child: Column(children: [
        _Amount('Смета', money(j.amount)), const Divider(),
        _Amount('Комиссия (${j.feeBasisPoints / 100}%)', money(j.platformFee)), const Divider(),
        _Amount('Доля исполнителя', money(j.contractorShare)),
      ])),
      if (j.payout == PayoutStatus.review)
        const _Notice('Запрос на проверке', 'Финансовая служба проверяет реквизиты. Перевода пока нет.')
      else
        FilledButton(onPressed: () => _confirm('Запросить выплату?', 'Реальная выплата не выполняется.',
          'Отправить запрос', c.requestSamplePayout), child: const Text('Запросить выплату')),
    ];
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();
  @override
  Widget build(BuildContext context) => Container(
    width: 33, height: 33, decoration: BoxDecoration(
      color: _forest, borderRadius: BorderRadius.circular(10)),
    child: const CustomPaint(painter: _MarkPainter()),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 24, size.height / 24);
    final p = Paint()..color = const Color(0xfff0e8cd)..strokeWidth = 1.55
      ..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round..style = PaintingStyle.stroke;
    c.drawPath(Path()..moveTo(5,17)..lineTo(5,7)..lineTo(10,11)..lineTo(15,7)..lineTo(15,11),p);
    c.drawPath(Path()..moveTo(11,15)..lineTo(14,18)..lineTo(19,12),p);
  }
  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => false;
}

class _City extends StatelessWidget {
  const _City();
  @override
  Widget build(BuildContext context) => const Row(mainAxisSize: MainAxisSize.min, children: [
    Icon(Icons.place_outlined, size: 15, color: _green), SizedBox(width: 2),
    Text('Павлодар', style: TextStyle(fontSize: 11, color: _muted, fontWeight: FontWeight.w700)),
  ]);
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.small = false, this.warning = false});
  final String text;
  final bool small, warning;
  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(horizontal: small ? 7 : 9, vertical: 4),
    decoration: BoxDecoration(color: warning ? _sand : _mint, borderRadius: BorderRadius.circular(24)),
    child: Text(text, style: TextStyle(
      color: warning ? _rust : _green, fontWeight: FontWeight.w800, fontSize: small ? 9 : 11,
      letterSpacing: small ? .45 : 0,
    )),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.kicker, this.title, this.description);
  final String kicker, title, description;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 13),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(kicker.toUpperCase(), style: const TextStyle(color: _green, fontSize: 10,
        fontWeight: FontWeight.w800, letterSpacing: 1.0)),
      const SizedBox(height: 5),
      Text(title, style: const TextStyle(color: _ink, fontSize: 29, height: 1.08,
        letterSpacing: -1.25, fontWeight: FontWeight.w800)),
      const SizedBox(height: 5),
      Text(description, style: const TextStyle(color: _muted, fontSize: 13, height: 1.4)),
    ]),
  );
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 6),
    child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)));
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 9), padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: _white, borderRadius: BorderRadius.circular(13), border: Border.all(color: _line)),
    child: child,
  );
}

class _Choice extends StatelessWidget {
  const _Choice(this.icon, this.title, this.sub, this.action, {this.selected});
  final IconData icon;
  final String title, sub;
  final VoidCallback action;
  final bool? selected;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected, button: true,
    child: Padding(padding: const EdgeInsets.only(bottom: 8), child: Material(
      color: selected == true ? _mint : _white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13),
        side: BorderSide(color: selected == true ? _green : _line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: action, child: Padding(
        padding: const EdgeInsets.all(9), child: Row(children: [
          Container(width: 35, height: 35,
            decoration: BoxDecoration(color: _mint, borderRadius: BorderRadius.circular(9)),
            child: Icon(icon, size: 18, color: _green)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            if (sub.isNotEmpty) Text(sub, style: const TextStyle(color: _muted, fontSize: 11)),
          ])),
          Icon(selected == true ? Icons.check_rounded : Icons.chevron_right_rounded, size: 18, color: _green),
        ]),
      )),
    )),
  );
}

class _Notice extends StatelessWidget {
  const _Notice(this.title, this.detail, {this.warn = false});
  final String title, detail;
  final bool warn;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10), margin: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(color: warn ? _sand : _mint, borderRadius: BorderRadius.circular(12)),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(warn ? Icons.info_outline_rounded : Icons.verified_user_outlined, color: warn ? _rust : _green, size: 17),
      const SizedBox(width: 8), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: warn ? _rust : _forest)),
        const SizedBox(height: 2), Text(detail, style: const TextStyle(fontSize: 11, height: 1.35)),
      ])),
    ]),
  );
}

class _Tick extends StatelessWidget {
  const _Tick(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [const Icon(Icons.check, size: 15, color: _green), const SizedBox(width: 6),
      Expanded(child: Text(text, style: const TextStyle(color: _muted, fontSize: 12)))],
  ));
}

class _Amount extends StatelessWidget {
  const _Amount(this.label, this.amount);
  final String label, amount;
  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: Text(label, style: const TextStyle(fontSize: 12, color: _muted))),
    const SizedBox(width: 8),
    Text(amount, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -.45)),
  ]);
}

class _MasterBadge extends StatelessWidget {
  const _MasterBadge();
  @override
  Widget build(BuildContext context) => const Row(children: [
    CircleAvatar(radius: 18, backgroundColor: _mint, child: Icon(Icons.person_outline, color: _green)),
    SizedBox(width: 9),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Арман Т.', style: TextStyle(fontWeight: FontWeight.w800)),
      Text('Сборка мебели · личность и ИП проверены', style: TextStyle(fontSize: 10, color: _muted)),
    ])),
    _Tag('★ 4,9'),
  ]);
}

class _Hero extends StatelessWidget {
  const _Hero();
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8), clipBehavior: Clip.antiAlias,
    constraints: const BoxConstraints(minHeight: 138),
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(15),
      gradient: const LinearGradient(colors: [_forest, Color(0xff245f4e)])),
    child: Stack(children: [
      const Positioned.fill(child: CustomPaint(painter: _HeroPainter())),
      const Padding(padding: EdgeInsets.fromLTRB(14, 14, 44, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('БЕЗОПАСНАЯ СДЕЛКА', style: TextStyle(color: Color(0xffd2eede),
            fontSize: 9, letterSpacing: 1.2, fontWeight: FontWeight.w800)),
          SizedBox(height: 7),
          Text('Спокойно за\nрезультат.', style: TextStyle(
            color: _white, fontSize: 27, fontWeight: FontWeight.w700, letterSpacing: -1.1, height: .99)),
          SizedBox(height: 7),
          Text('Мастер получает деньги после приёмки.', style: TextStyle(color: Color(0xffdbeee2), fontSize: 11)),
        ]),
      ),
    ]),
  );
}

class _HeroPainter extends CustomPainter {
  const _HeroPainter();
  @override
  void paint(Canvas canvas, Size s) {
    final center = Offset(s.width*.86, s.height*.61);
    final accent = Paint()..color=const Color(0x37e0b46f)..style=PaintingStyle.stroke..strokeWidth=1;
    for (final r in [28.0, 42.0, 57.0, 74.0]) { canvas.drawCircle(center,r,accent); }
    final shield = Path()..moveTo(center.dx,center.dy-26)
      ..relativeLineTo(23,10)..relativeLineTo(0,14)
      ..relativeCubicTo(0,12,-12,22,-23,26)
      ..relativeCubicTo(-11,-4,-23,-14,-23,-26)
      ..relativeLineTo(0,-14)..close();
    canvas.drawPath(shield,Paint()..color=const Color(0xffd8b172));
    canvas.drawPath(Path()..moveTo(center.dx-8,center.dy+1)..relativeLineTo(6,6)
      ..relativeLineTo(12,-13),Paint()..color=_forest..style=PaintingStyle.stroke
      ..strokeWidth=3..strokeCap=StrokeCap.round..strokeJoin=StrokeJoin.round);
  }
  @override
  bool shouldRepaint(_HeroPainter oldDelegate) => false;
}
