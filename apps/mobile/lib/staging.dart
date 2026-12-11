import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import 'estimate_editor.dart';
import 'inspection_document.dart';
import 'order_list.dart';
import 'order_photo_image.dart'
    if (dart.library.js_interop) 'order_photo_image_web.dart';
import 'service_picker.dart';
import 'mastercheck_design.dart';

typedef Json = Map<String, dynamic>;

class StagingHome extends StatefulWidget {
  const StagingHome({super.key});

  @override
  State<StagingHome> createState() => _StagingHomeState();
}

enum _OrderPage {
  order('Заказ'),
  quality('Проверка качества'),
  report('Отчёт о качестве'),
  dispute('Претензия'),
  refund('Возврат'),
  payout('Выплата');

  const _OrderPage(this.label);
  final String label;
}

class _StagingHomeState extends State<StagingHome> {
  bool _showOrderScreen = false;
  bool _showOrderList = false;
  Json? _returnedListOrder;
  _OrderPage _orderPage = _OrderPage.order;
  final client = http.Client();
  final code = TextEditingController();
  final enteredPhone = TextEditingController();
  static const screenOtp = bool.fromEnvironment('MASTERCHECK_SCREEN_OTP');
  String? visibleOtp;
  final specialistId = TextEditingController();
  final jobId = TextEditingController();
  final handoverNote = TextEditingController();
  Uint8List? handoverPhoto;
  final commandKeys = <String, String>{};
  String phone = '+70000000001';
  String? challenge;
  String? accessToken;
  bool specialist = false;
  bool busy = false;
  String? error;
  Json? application;
  List<Service> services = [];
  Service? selectedWork;
  Service? selectedJob;
  final scope = TextEditingController();
  final portfolioDescription = TextEditingController();
  Json? order;
  Json? estimate;
  Json? payment;
  Json? payout;
  Json? dispute;
  List<Json> disputePhotos = [];
  Json? inspection;
  Json? lastInspectionRefund;
  Json? inspectionQuote;
  String? inspectionSlot;
  final disputeReason = TextEditingController();
  final partialAmount = TextEditingController();

  @override
  void dispose() {
    client.close();
    code.dispose();
    enteredPhone.dispose();
    specialistId.dispose();
    jobId.dispose();
    handoverNote.dispose();
    disputeReason.dispose();
    partialAmount.dispose();
    scope.dispose();
    portfolioDescription.dispose();
    super.dispose();
  }

  Future<Json> api(String path, {Json? body, String? method}) async {
    final verb = method ?? (body == null ? 'GET' : 'POST');
    const configuredOrigin = String.fromEnvironment('MASTERCHECK_API_ORIGIN');
    final Uri origin;
    if (configuredOrigin.isEmpty && kIsWeb) {
      origin = Uri.base;
    } else {
      final configured = Uri.tryParse(configuredOrigin);
      if (configured == null ||
          configured.scheme != 'https' ||
          !configured.hasAuthority ||
          configured.userInfo.isNotEmpty ||
          configured.hasQuery ||
          configured.hasFragment ||
          (configured.path.isNotEmpty && configured.path != '/')) {
        throw StateError('Укажите HTTPS-адрес API при сборке');
      }
      origin = configured;
    }
    final request = http.Request(verb, origin.resolve(path));
    final token = accessToken;
    if (token != null) request.headers['authorization'] = 'Bearer $token';
    if (body != null) {
      final encoded = jsonEncode(body);
      final random = Random.secure();
      final key = commandKeys.putIfAbsent(
          '$verb $path $encoded',
          () => List.generate(24,
                  (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
              .join());
      request.headers
          .addAll({'content-type': 'application/json', 'idempotency-key': key});
      request.body = encoded;
    }
    final response = await http.Response.fromStream(
        await client.send(request).timeout(const Duration(seconds: 15)));
    final payload = jsonDecode(utf8.decode(response.bodyBytes)) as Json;
    if (response.statusCode >= 400) {
      throw StateError((payload['message'] ?? payload['title'])?.toString() ??
          'Ошибка запроса');
    }
    return payload;
  }

  Future<void> perform(Future<void> Function() operation) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await operation();
    } catch (exception) {
      if (mounted)
        error = exception is StateError
            ? exception.message
            : 'Не удалось выполнить запрос';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget action(String label, Future<void> Function() operation) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: FilledButton(
            onPressed: busy ? null : () => perform(operation),
            child: Text(label)),
      );

  Widget field(TextEditingController controller, String label) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: TextField(
            controller: controller,
            decoration: InputDecoration(labelText: label)),
      );

  Widget sectionHeader(String label, String title) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(),
              style: const TextStyle(
                color: Color(0xff84624c),
                fontSize: 10,
                letterSpacing: 1.3,
                fontWeight: FontWeight.w700,
              )),
          const SizedBox(height: 4),
          Text(title,
              style: const TextStyle(
                  fontSize: 28,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.7)),
        ]),
      );

  Widget amountCard(String label, int amount) => Card(
        color: MasterCheckDesign.sage,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: MasterCheckDesign.green)),
            Text('${formatTiyn(amount)} ₸',
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                )),
          ]),
        ),
      );

  Future<void> openSpecialist(String id) async {
    final profile = await api('/staging/jobs/$id/specialist');
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        appBar: AppBar(title: const Text('Профиль мастера'), actions: const [
          Padding(
              padding: EdgeInsets.only(right: 16), child: MasterCheckMark()),
        ]),
        body: SafeArea(
            child: Center(
                child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            sectionHeader('Исполнитель заказа', 'Профиль мастера'),
            Card(
                child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(profile['service'] as String? ?? 'Услуга по заказу'),
              subtitle: Text(profile['approved'] == true
                  ? 'Допуск к услуге подтверждён'
                  : 'Допуск к услуге недоступен'),
            )),
            if (profile['rating'] case final Map rating
                when rating['count'] != 0)
              _orderFacts('Оценки заказчиков', [
                Text('${rating['average']} из 5 · оценок: ${rating['count']}'),
              ]),
            sectionHeader('Опыт', 'Примеры работы'),
            if ((profile['portfolio'] as List).isEmpty)
              const Text('Примеров по этой услуге пока нет.'),
            for (final item in profile['portfolio'] as List)
              Card(
                  child: ListTile(
                leading: const Icon(Icons.work_outline),
                title: Text(item['title'] as String),
                subtitle: Text(item['description'] as String),
              )),
          ]),
        ))),
      ),
    ));
  }

  Future<void> openChat(String id) async {
    final path = '/staging/jobs/$id/chat';
    final initial = await api(path);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _OrderChat(
        service: serviceName(order?['categoryId']),
        initial: initial,
        load: ({before, after}) => api(Uri(
          path: path,
          queryParameters: {
            if (before != null) 'before': before,
            if (after != null) 'after': after
          },
        ).toString()),
        send: (text) async {
          await api(path, body: {'text': text});
          commandKeys.removeWhere((key, _) => key.startsWith('POST $path '));
        },
      ),
    ));
  }

  Widget details(String text) => Semantics(
        key: ValueKey(text),
        container: true,
        label: text,
        excludeSemantics: true,
        child: SelectableText(text),
      );

  Future<void> loadServices() async {
    if (services.isNotEmpty) return;
    final catalog = await api('/catalog/services');
    services = [
      for (final group in catalog['groups'] as List)
        for (final service in group['services'] as List)
          (
            id: service['id'] as String,
            name: service['name'] as String,
            group: group['name'] as String,
            searchTerms: group['searchTerms'] as String? ?? ''
          ),
    ];
  }

  Future<void> selectService({required bool forApplication}) async {
    await loadServices();
    if (!mounted) return;
    final selected = await showServicePicker(context, services);
    if (selected == null) return;
    if (forApplication) {
      selectedWork = selected;
      final portfolio = application?['portfolio'] as List? ?? [];
      final existing =
          portfolio.where((item) => item['categoryId'] == selected.id);
      portfolioDescription.text =
          existing.isEmpty ? '' : existing.first['description'] as String;
    } else {
      selectedJob = selected;
    }
  }

  String serviceName(Object? id) {
    for (final service in services) {
      if (service.id == id) return service.name;
    }
    return id?.toString() ?? '';
  }

  Future<void> refreshApplication() async {
    application = await api('/me/specialist-application');
  }

  Future<void> refreshOrder() async {
    final refreshed = await api('/jobs/${jobId.text.trim()}');
    final id = refreshed['id'];
    final activeDispute = refreshed['disputeOpen'] == true
        ? await api('/staging/jobs/$id/dispute')
        : null;
    final photos = activeDispute == null
        ? <Json>[]
        : ((await api('/staging/disputes/${activeDispute['id']}/evidence'))[
                'items'] as List)
            .cast<Json>();
    final visit = await api('/staging/jobs/$id/inspection');
    final latestEstimate = refreshed['estimateId'] == null
        ? null
        : await api('/staging/jobs/$id/estimate');
    final latestPayment = refreshed['paymentId'] == null
        ? null
        : await api('/payments/${refreshed['paymentId']}');
    if (!mounted) return;
    if (order?['id'] != id) {
      handoverPhoto = null;
      handoverNote.clear();
      payout = null;
      inspectionQuote = null;
      _orderPage = _OrderPage.order;
    }
    order = refreshed;
    dispute = activeDispute;
    disputePhotos = photos;
    inspection = visit['id'] == null ? null : visit;
    lastInspectionRefund = visit['lastRefund'] as Json?;
    estimate = latestEstimate;
    payment = latestPayment;
  }

  Future<void> loadDisputePhotos(String id) async {
    final result = await api('/staging/disputes/$id/evidence');
    disputePhotos = (result['items'] as List).cast<Json>();
  }

  Future<Uint8List?> pickOrderPhoto() async {
    final photo = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 75,
      requestFullMetadata: false,
    );
    if (photo == null) return null;
    if (await photo.length() > 1024 * 1024) {
      throw StateError('Выберите фотографию JPEG или PNG размером до 1 МБ.');
    }
    return photo.readAsBytes();
  }

  Future<void> addDisputePhoto(String id) async {
    final bytes = await pickOrderPhoto();
    if (bytes == null) return;
    await api('/staging/disputes/$id/evidence', body: {
      'imageBase64': base64Encode(bytes),
    });
    await loadDisputePhotos(id);
  }

  Future<Uint8List> readOrderPhoto(String id) async {
    final result = await api('/staging/order-photos/$id');
    return base64Decode(result['imageBase64'] as String);
  }

  Future<void> previewDisputePhoto(String id) async {
    final result = await api('/staging/evidence/$id');
    final bytes = base64Decode(result['imageBase64'] as String);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Фото к претензии'),
        content: SizedBox(
          width: 400,
          height: 300,
          child: InteractiveViewer(
              child: Image.memory(bytes, fit: BoxFit.contain)),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Закрыть')),
        ],
      ),
    );
  }

  List<Widget> signIn() => [
        DropdownButtonFormField<String>(
          initialValue: phone,
          decoration:
              const InputDecoration(labelText: 'Учебная учётная запись'),
          items: const [
            DropdownMenuItem(value: '+70000000001', child: Text('Заказчик')),
            DropdownMenuItem(value: '+70000000002', child: Text('Мастер')),
          ],
          onChanged: busy
              ? null
              : (value) => setState(() {
                    phone = value!;
                    challenge = null;
                    code.clear();
                    visibleOtp = null;
                    commandKeys.clear();
                  }),
        ),
        if (screenOtp && phone == '+70000000001' && challenge == null)
          TextField(
            controller: enteredPhone,
            enabled: !busy,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Мобильный номер',
              hintText: '+7XXXXXXXXXX',
            ),
          ),
        if (challenge == null)
          action('Получить учебный код', () async {
            final raw = enteredPhone.text.replaceAll(RegExp(r'[\s()-]'), '');
            final input = raw.startsWith('8') ? '+7${raw.substring(1)}' : raw;
            final custom =
                screenOtp && phone == '+70000000001' && input.isNotEmpty;
            if (custom && !RegExp(r'^\+7[67]\d{9}$').hasMatch(input)) {
              throw StateError('Введите номер в формате +7XXXXXXXXXX');
            }
            final result = await api('/auth/otp/challenges', body: {
              'phone': custom ? input : phone,
              'channel': 'whatsapp',
              'locale': 'ru',
              'consentVersion': 'stage-1',
            });
            code.clear();
            challenge = result['challengeId'] as String;
            visibleOtp = result['screenCode'] as String?;
            enteredPhone.clear();
            commandKeys.clear();
          })
        else ...[
          if (visibleOtp != null)
            Semantics(
              liveRegion: true,
              child: Text('Код на экране: $visibleOtp'),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: TextField(
              controller: code,
              keyboardType: TextInputType.number,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'Одноразовый код'),
            ),
          ),
          action('Войти', () async {
            final result = await api('/auth/otp/verify',
                body: {'challengeId': challenge, 'code': code.text.trim()});
            accessToken = result['accessToken'] as String;
            visibleOtp = null;
            code.clear();
            await loadServices();
            specialist = phone.endsWith('02');
            if (specialist) await refreshApplication();
          }),
          if (screenOtp)
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                        challenge = null;
                        visibleOtp = null;
                        code.clear();
                        commandKeys.clear();
                      }),
              child: const Text('Изменить номер или запросить новый код'),
            ),
        ],
      ];

  Future<void> switchRole() async {
    _showOrderScreen = false;
    handoverPhoto = null;
    handoverNote.clear();
    if (!specialist) await refreshApplication();
    specialist = !specialist;
    order = null;
    estimate = null;
    payment = null;
    payout = null;
    inspection = null;
    lastInspectionRefund = null;
    inspectionQuote = null;
    jobId.clear();
  }

  List<Widget> applicationControls() {
    final draft = application;
    return [
      sectionHeader('Кабинет мастера', 'Анкета мастера'),
      if (draft != null)
        details(
            'Анкета: ${draft['id']} · версия ${draft['version']} · ${draft['status']}'),
      action('Обновить анкету', refreshApplication),
      if (draft != null)
        for (final id in draft['workIds'] as List)
          details(
              '${serviceName(id)}${(draft['portfolio'] as List).any((item) => item['categoryId'] == id) ? ' · портфолио добавлено' : ''}'),
      if (draft?['status'] == 'approved')
        action('Добавить новые услуги', () async {
          application = await api('/staging/application/expansion',
              body: {'version': draft!['version']});
        }),
      if (draft != null)
        for (final reason in draft['requestedChanges'] as List)
          details('Замечание модератора: $reason'),
      if (['draft', 'changes'].contains(draft?['status'])) ...[
        action('Подтвердить учебный документ', () async {
          await api('/me/specialist-application/identity-checks', body: {
            'version': draft!['version'],
            'documentType': 'identity_card',
            'consentVersion': 'stage-1',
          });
          await refreshApplication();
        }),
        action('Выбрать услугу для анкеты',
            () => selectService(forApplication: true)),
        if (selectedWork case final Service work) ...[
          details('Выбранная услуга: ${work.name}'),
          if (!(draft!['workIds'] as List).contains(work.id))
            action('Добавить услугу в анкету', () async {
              application = await api('/me/specialist-application/steps/works',
                  method: 'PATCH',
                  body: {
                    'version': draft['version'],
                    'workIds': [...draft['workIds'] as List, work.id],
                  });
            })
          else ...[
            field(portfolioDescription, 'Описание примера работы'),
            action('Добавить учебное портфолио', () async {
              final description = portfolioDescription.text.trim();
              application = await api(
                  '/me/specialist-application/steps/portfolio',
                  method: 'PATCH',
                  body: {
                    'version': draft['version'],
                    'portfolio': [
                      ...(draft['portfolio'] as List)
                          .where((item) => item['categoryId'] != work.id),
                      {
                        'title': work.name,
                        'description': description.isEmpty
                            ? 'Учебный пример'
                            : description,
                        'categoryId': work.id
                      },
                    ],
                  });
            }),
          ],
        ],
        action('Отправить анкету', () async {
          application = await api('/me/specialist-application/submissions',
              body: {'version': draft!['version']});
        }),
      ],
    ];
  }

  String formatTiyn(int value) {
    final remainder = value % 100;
    return remainder == 0
        ? '${value ~/ 100}'
        : '${value ~/ 100},${remainder.toString().padLeft(2, '0')}';
  }

  String slotLabel(String slot) {
    final label = RegExp(r'^(\d{4}-\d{2}-\d{2})-1000Z$').firstMatch(slot);
    return label == null ? slot : '${label.group(1)} · 15:00 (Павлодар)';
  }

  Widget _orderFacts(String title, List<Widget> rows) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  ...rows,
                ]),
          ),
        ),
      );

  Widget _workLine(Map work, {bool showPrice = true}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(work['title'] as String)),
          if (showPrice)
            if (work['amount']?['amountTiyn'] case final int amount)
              Text('${formatTiyn(amount)} ₸'),
        ]),
      );

  List<Widget> estimateTerms(Json agreed) => [
        if (agreed['terms'] case final Map terms)
          _orderFacts('Условия выполнения', [
            if (terms['workDate'] case final String date)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_today_outlined),
                title: const Text('Дата выполнения'),
                subtitle: Text(
                  '${date.split('-').reversed.join('.')}${terms['workTime'] == null ? '' : ' · ${terms['workTime']} (Павлодар)'}',
                ),
              ),
            if (terms['materials'] case final String materials)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('Материалы'),
                subtitle: Text(materials),
              ),
          ]),
      ];

  List<Widget> estimateSummary(Json agreed) {
    final works = (agreed['works'] as List? ?? const []).cast<Map>();
    return [
      _orderFacts('Смета №${agreed['version']}', [
        for (final work in works) _workLine(work),
        const Divider(),
        _workLine({'title': 'Итого за работу', 'amount': agreed['total']}),
      ]),
      if (specialist)
        _orderFacts('Расчёт выплаты', [
          _workLine({'title': 'Комиссия', 'amount': agreed['commission']}),
          _workLine({'title': 'После приёмки', 'amount': agreed['masterNet']}),
        ]),
      _orderFacts('Критерии приёмки', [
        for (final work in works)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.check_circle_outline),
            title: Text(work['title'] as String),
            subtitle: Text(work['acceptanceCriteria'] as String),
          ),
      ]),
      ...estimateTerms(agreed),
      const Text('Дополнительные работы требуют отдельного согласования.'),
    ];
  }

  Future<void> viewAgreedEstimate(Json agreed) =>
      Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Согласованная смета')),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: estimateSummary(agreed),
                ),
              ),
            ),
          ),
        ),
      ));

  Future<void> openListedOrder(String selected) async {
    final previous = jobId.text;
    jobId.text = selected;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await refreshOrder();
      if (mounted) {
        _orderPage = _OrderPage.order;
        _showOrderScreen = true;
      }
    } catch (_) {
      if (mounted) jobId.text = previous;
      rethrow;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<Widget> jobControls({bool focused = false}) {
    final current = order;
    final agreed = estimate;
    final partial = dispute?['partialProposal'] as Json?;
    final works = (agreed?['works'] as List? ?? const []).cast<Map>();
    final path = '/jobs/${current?['id']}';
    final stagePath = '/staging$path';
    final version = current?['version'];
    final state = current?['status'];
    final isHandover = state == 'handover' && !specialist;
    final available = [
      _OrderPage.order,
      if (!specialist &&
          (state == 'handover' ||
              inspection != null ||
              lastInspectionRefund != null))
        _OrderPage.quality,
      if (inspection?['report'] != null) _OrderPage.report,
      if ((!specialist && state == 'handover') ||
          current?['disputeOpen'] == true)
        _OrderPage.dispute,
      if (current?['disputeOpen'] == true ||
          state == 'cancelled' ||
          ['refunded', 'partially_refunded', 'return_pending']
              .contains(payment?['status']))
        _OrderPage.refund,
      if (specialist && (state == 'accepted' || payout != null))
        _OrderPage.payout,
    ];
    final page = available.contains(_orderPage) ? _orderPage : _OrderPage.order;
    return [
      if (!focused) ...[
        if (current == null || page == _OrderPage.order && state == 'draft')
          sectionHeader(
              'Заказы', specialist ? 'Мои рабочие заказы' : 'Мои заказы'),
        if (!specialist && (current == null || state == 'draft'))
          action('Выбрать услугу для заявки',
              () => selectService(forApplication: false)),
        if (!specialist && selectedJob != null && current == null) ...[
          sectionHeader('Новая заявка', 'Расскажите о задаче'),
          details('Выбранная услуга: ${selectedJob!.name}'),
          field(scope, 'Описание заявки'),
          action('Создать учебную заявку', () async {
            // One key per explicit creation intent. An uncertain response retains the key.
            const path = '/jobs';
            final created = await api(path, body: {
              'cityId': 'pavlodar',
              'categoryId': selectedJob!.id,
              'addressId': 'synthetic-address',
              'summary': selectedJob!.name,
              'scope': scope.text.trim().isEmpty
                  ? selectedJob!.name
                  : scope.text.trim(),
            });
            commandKeys.removeWhere((key, _) => key.startsWith('POST $path '));
            jobId.text = created['id'] as String;
            await refreshOrder();
          }),
        ],
        field(jobId, 'ID заявки'),
        action('Открыть заявку', () async {
          _orderPage = _OrderPage.order;
          await refreshOrder();
        }),
        if (current != null && !specialist)
          TextButton(
            onPressed: busy
                ? null
                : () => setState(() {
                      order = null;
                      jobId.clear();
                      selectedJob = null;
                      _orderPage = _OrderPage.order;
                    }),
            child: const Text('Новая заявка'),
          ),
        if (current != null && state != 'draft')
          OutlinedButton.icon(
            onPressed:
                busy ? null : () => setState(() => _showOrderScreen = true),
            icon: const Icon(Icons.open_in_new),
            label: const Text('К деталям заказа'),
          ),
      ],
      if (current != null) ...[
        if (focused)
          Text(serviceName(current['categoryId']),
              style: Theme.of(context).textTheme.titleLarge),
        if (available.length > 1)
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final item in available)
              ChoiceChip(
                label: Text(item.label),
                selected: item == page,
                onSelected:
                    busy ? null : (_) => setState(() => _orderPage = item),
              ),
          ]),
        if (!focused) ...[
          details('Заявка: ${current['id']} · $state'),
          details('Услуга: ${serviceName(current['categoryId'])}'),
          if (agreed != null)
            details(
                'Смета: ${agreed['total']['amountTiyn']} тиын · версия ${agreed['version']}'),
          if (payment != null)
            details('Счёт: ${payment!['id']} · ${payment!['status']}'),
          if (payout != null)
            details(
                'Выплата: ${payout!['id']} · версия ${payout!['version']} · ${payout!['status']}'),
        ],
        if (page == _OrderPage.order) ...[
          if (state == 'accepted')
            const Align(
              alignment: Alignment.centerLeft,
              child: CircleAvatar(
                backgroundColor: MasterCheckDesign.sage,
                radius: 26,
                child: Icon(Icons.check),
              ),
            ),
          sectionHeader(
              state == 'accepted' ? 'Заказ завершён' : 'Заказ',
              switch (state) {
                'assigned' when agreed != null =>
                  specialist ? 'Смета для клиента' : 'Смета на работы',
                'estimate_agreed' => 'Оплата заказа',
                'paid' ||
                'in_progress' =>
                  specialist ? 'Сдать работу' : 'Заказ в работе',
                'handover' => 'Проверьте результат',
                'accepted' => current['acceptance']?['partial'] == true
                    ? 'Работа принята частично'
                    : 'Работа принята',
                _ => current['title'] as String? ?? 'Детали заказа',
              }),
          if (current['acceptance']?['amount']?['amountTiyn']
              case final int amount) ...[
            amountCard('Принято на сумму', amount),
            _orderFacts('Подтверждение', const [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.check_circle_outline),
                title: Text('Приёмка записана'),
                subtitle: Text('Второго платежа нет'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.schedule),
                title: Text('Выплата мастеру отдельно'),
                subtitle: Text('Статус перевода подтверждается по банку'),
              ),
            ]),
            if (current['review'] case final Map review)
              _orderFacts(specialist ? 'Отзыв заказчика' : 'Ваш отзыв', [
                Text('Оценка: ${review['rating']} из 5'),
                if ((review['comment'] as String).isNotEmpty)
                  Text(review['comment'] as String),
              ])
            else if (!specialist)
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => perform(() async {
                          final saved = await showDialog<bool>(
                            context: context,
                            barrierDismissible: false,
                            builder: (_) =>
                                _OrderReview(save: (rating, comment) async {
                              await api('$stagePath/review',
                                  body: {'rating': rating, 'comment': comment});
                            }),
                          );
                          if (saved == true && mounted) await refreshOrder();
                        }),
                icon: const Icon(Icons.rate_review_outlined),
                label: const Text('Оставить отзыв'),
              ),
          ] else if (agreed != null && !isHandover && state != 'assigned')
            amountCard(
              state == 'estimate_agreed'
                  ? 'К оплате'
                  : payment == null
                      ? 'Сумма заказа'
                      : 'Сумма счёта',
              agreed['total']['amountTiyn'] as int,
            ),
          if (state == 'assigned' && agreed != null) ...estimateSummary(agreed),
          if (current['handover'] case final Map delivery
              when state == 'handover') ...[
            Text(delivery['note'] as String),
            if (delivery['photoId'] case final String id)
              _OrderPhoto(
                  key: ValueKey(id),
                  load: () => readOrderPhoto(id),
                  label: 'Фото результата работы'),
          ],
          if (state == 'handover' && works.isNotEmpty)
            _orderFacts('Что согласовали', [
              for (final work in works)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text(work['title'] as String),
                  subtitle: Text(work['acceptanceCriteria'] as String),
                ),
            ]),
          if (isHandover) ...[
            if (payment?['status'] == 'paid' && agreed != null)
              _orderFacts('Оплачено через Kaspi', [
                Text('${formatTiyn(agreed['total']['amountTiyn'] as int)} ₸'),
              ]),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                  'Приёмка подтверждает результат. Второго списания не будет.'),
            ),
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () => setState(() => _orderPage = _OrderPage.quality),
              icon: const Icon(Icons.verified_user_outlined),
              label: const Text('Вызвать отдел качества'),
            ),
          ],
          if (state == 'estimate_agreed') ...[
            _orderFacts('Kaspi Pay', [
              if (agreed != null)
                Text('Согласована смета №${agreed['version']}'),
              Text(payment == null
                  ? 'Счёт ещё не выставлен'
                  : 'Ожидается подтверждение по выписке'),
            ]),
            if (!specialist && payment != null)
              OutlinedButton.icon(
                onPressed: busy ? null : () => perform(refreshOrder),
                icon: const Icon(Icons.refresh),
                label: const Text('Проверить статус оплаты'),
              ),
          ],
          if (agreed != null &&
              ['estimate_agreed', 'paid', 'in_progress'].contains(state))
            OutlinedButton.icon(
              onPressed: busy ? null : () => viewAgreedEstimate(agreed),
              icon: const Icon(Icons.description_outlined),
              label: const Text('Посмотреть смету'),
            ),
          if (agreed != null && ['paid', 'in_progress'].contains(state))
            ...estimateTerms(agreed),
          if (['paid', 'in_progress'].contains(state))
            _orderFacts('Ход заказа', [
              const Text('Оплата подтверждена'),
              Text(state == 'paid'
                  ? 'Ожидается начало работы'
                  : 'Мастер начал работу'),
            ]),
          if (!specialist && state == 'draft') ...[
            field(specialistId, 'ID одобренного мастера'),
            action('Назначить мастера', () async {
              await api('$stagePath/assignment', body: {
                'version': version,
                'specialistId': specialistId.text.trim()
              });
              await refreshOrder();
            }),
          ],
          if (specialist && state == 'assigned' && agreed == null)
            action('Составить смету', () async {
              final saved = await Navigator.push<bool>(
                context,
                MaterialPageRoute(
                    builder: (_) => EstimateEditor(
                          service: serviceName(current['categoryId']),
                          save: (draft) async {
                            await api('$path/estimates',
                                body: {'jobVersion': version, ...draft});
                          },
                        )),
              );
              if (saved != true || !mounted) return;
              await refreshOrder();
            }),
          if (state == 'assigned' && agreed != null)
            action('Согласовать смету', () async {
              await api('/estimates/${agreed['id']}/consents',
                  body: {'version': agreed['version']});
              await refreshOrder();
            }),
          if (!specialist && state == 'estimate_agreed' && payment == null)
            action('Выставить учебный счёт', () async {
              await api('$path/payment-intents', body: {'version': version});
              await refreshOrder();
            }),
          if (specialist && state == 'paid')
            action('Начать работу', () async {
              await api('$stagePath/work-start', body: {'version': version});
              await refreshOrder();
            }),
          if (specialist && state == 'in_progress') ...[
            field(handoverNote, 'Комментарий к работе'),
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () => perform(() async {
                        final bytes = await pickOrderPhoto();
                        if (bytes != null) handoverPhoto = bytes;
                      }),
              icon: const Icon(Icons.add_a_photo_outlined),
              label: Text(handoverPhoto == null
                  ? 'Добавить фото работы'
                  : 'Заменить фото работы'),
            ),
            if (handoverPhoto != null)
              TextButton(
                onPressed:
                    busy ? null : () => setState(() => handoverPhoto = null),
                child: const Text('Убрать фото работы'),
              ),
            action('Сдать работу', () async {
              final photo = handoverPhoto;
              final note = handoverNote.text.trim();
              await api(
                  photo == null
                      ? '$path/handovers'
                      : '$stagePath/handover-photo',
                  body: {
                    'jobVersion': version,
                    'note': note.isEmpty ? 'Работа завершена' : note,
                    if (photo != null) 'imageBase64': base64Encode(photo),
                  });
              handoverPhoto = null;
              handoverNote.clear();
              await refreshOrder();
            }),
          ],
          if (!specialist &&
              state == 'handover' &&
              agreed != null &&
              current['disputeOpen'] == false)
            action('Подтвердить приёмку', () async {
              await api('$path/acceptances', body: {
                'jobVersion': version,
                'estimateId': agreed['id'],
                'estimateVersion': agreed['version'],
                'acceptedAmount': agreed['total'],
                'confirmed': true,
              });
              await refreshOrder();
            }),
          if (isHandover)
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () => setState(() => _orderPage = _OrderPage.dispute),
              icon: const Icon(Icons.chat_bubble_outline),
              label: const Text('Есть замечания'),
            ),
          if (state != 'draft')
            TextButton(
              onPressed: busy
                  ? null
                  : () => perform(() => openChat(current['id'] as String)),
              child: const Text('Чат заказа'),
            ),
          if (!specialist && state != 'draft')
            TextButton(
              onPressed: busy
                  ? null
                  : () =>
                      perform(() => openSpecialist(current['id'] as String)),
              child: const Text('Профиль мастера'),
            ),
        ] else if (page == _OrderPage.quality) ...[
          sectionHeader('Отдел качества', 'Проверка качества'),
          if (lastInspectionRefund != null)
            details(
                'Возврат за выезд подтверждён: ${formatTiyn(lastInspectionRefund!['amount']['amountTiyn'] as int)} ₸'),
          if (inspection != null) ...[
            details(
                'Выезд: ${inspection!['id']} · версия ${inspection!['version']} · ${inspection!['status']}'),
            details('Счёт выезда: ${inspection!['paymentIntentId']}'),
            if (inspection!['refund'] case final Map refund)
              details(
                  'Возврат за выезд: ${refund['id']} · ${refund['status']}'),
            if (inspection!['slotId'] case final String slot)
              details('Время выезда: ${slotLabel(slot)}'),
          ],
          if (!specialist &&
              state == 'handover' &&
              (inspection == null ||
                  ['reserved', 'paid'].contains(inspection!['status']))) ...[
            action(
                inspection == null
                    ? 'Узнать цену выезда'
                    : 'Выбрать другое время выезда', () async {
              final quote =
                  await api('/inspection-quotes?jobId=${current['id']}');
              final slots = (quote['availableSlotIds'] as List).cast<String>();
              inspectionQuote = quote;
              inspectionSlot = slots.isEmpty ? null : slots.first;
            }),
            if (inspectionQuote case final Json quote) ...[
              if (inspection == null) ...[
                amountCard(
                    'Стоимость выезда', quote['price']['amountTiyn'] as int),
                details('Цена выезда: ${quote['price']['amountTiyn']} тиын'),
              ],
              if (inspectionSlot == null)
                const Text('Свободных слотов пока нет')
              else ...[
                DropdownButtonFormField<String>(
                  key: ValueKey(quote['id']),
                  initialValue: inspectionSlot,
                  decoration: const InputDecoration(labelText: 'Время выезда'),
                  items: [
                    for (final slot
                        in (quote['availableSlotIds'] as List).cast<String>())
                      DropdownMenuItem(
                          value: slot, child: Text(slotLabel(slot))),
                  ],
                  onChanged: busy
                      ? null
                      : (slot) => setState(() => inspectionSlot = slot),
                ),
                action(
                    inspection == null
                        ? 'Забронировать выезд'
                        : 'Перенести выезд', () async {
                  final selection = {
                    'quoteId': quote['id'],
                    'slotId': inspectionSlot
                  };
                  final visit = inspection;
                  if (visit == null) {
                    await api('$path/inspections',
                        body: {...selection, 'jobVersion': version});
                  } else {
                    await api('/staging/inspections/${visit['id']}/reschedule',
                        body: {...selection, 'version': visit['version']});
                  }
                  inspectionQuote = null;
                  await refreshOrder();
                }),
              ],
            ],
          ],
          if (!specialist &&
              ['reserved', 'paid'].contains(inspection?['status']))
            action(
                inspection?['status'] == 'paid'
                    ? 'Отменить выезд и запросить возврат'
                    : 'Отменить неоплаченный выезд', () async {
              final visit = inspection!;
              await api('/staging/inspections/${visit['id']}/cancellation',
                  body: {'version': visit['version']});
              inspectionQuote = null;
              await refreshOrder();
            }),
        ] else if (page == _OrderPage.report) ...[
          if (inspection!['report'] case final Map report) ...[
            sectionHeader('Версия ${report['version']}', 'Отчёт о качестве'),
            if (inspection!['slotId'] case final String slot)
              Text('Выезд · ${slotLabel(slot)}'),
            _orderFacts(
              report['result'] == 'nonconformance_act'
                  ? 'Нужна корректировка'
                  : 'Заключение проверяющего',
              [
                Text(report['summary'] as String),
                for (final item
                    in (report['checklist'] as List? ?? const []).cast<Map>())
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(switch (item['result']) {
                      'pass' => Icons.check_circle_outline,
                      'fail' => Icons.error_outline,
                      _ => Icons.remove_circle_outline,
                    }),
                    title: Text(switch (item['result']) {
                      'pass' => 'Критерий выполнен',
                      'fail' => 'Есть замечание',
                      _ => 'Критерий не проверен',
                    }),
                    subtitle: item['note'] is String &&
                            (item['note'] as String).isNotEmpty &&
                            item['note'] != report['summary']
                        ? Text(item['note'] as String)
                        : null,
                  ),
              ],
            ),
            if (report['photoId'] case final String id)
              _OrderPhoto(
                  key: ValueKey(id),
                  load: () => readOrderPhoto(id),
                  label: 'Фото выезда'),
            Builder(
                builder: (buttonContext) => OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () {
                              final box = buttonContext.findRenderObject()!
                                  as RenderBox;
                              final origin =
                                  box.localToGlobal(Offset.zero) & box.size;
                              perform(() => exportInspectionDocument(
                                    id: report['id'] as String,
                                    version: report['version'] as int,
                                    service: serviceName(current['categoryId']),
                                    visit: slotLabel(
                                        inspection!['slotId'] as String),
                                    result:
                                        report['result'] == 'nonconformance_act'
                                            ? 'Нужна корректировка'
                                            : 'Заключение проверяющего',
                                    summary: report['summary'] as String,
                                    checklist: (report['checklist'] as List? ??
                                            const [])
                                        .cast<Map>(),
                                    shareOrigin: origin,
                                  ));
                            },
                      icon: const Icon(Icons.file_download_outlined),
                      label: const Text('Скачать отчёт'),
                    )),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Отчёт не означает приёмку и не запускает выплату.'),
            ),
            if (isHandover)
              action('Описать замечание',
                  () async => _orderPage = _OrderPage.dispute),
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() => _orderPage = _OrderPage.order),
              child: Text(isHandover ? 'К приёмке' : 'К заказу'),
            ),
          ],
        ] else if (page == _OrderPage.dispute) ...[
          if (dispute == null) sectionHeader('Претензия', 'Есть замечания'),
          if (dispute != null && current['disputeOpen'] == true) ...[
            sectionHeader('Претензия', 'Есть замечания'),
            details(
                'Претензия: ${dispute!['reason']} · ${dispute!['status']} · ${dispute!['id']} · версия ${dispute!['version']}'),
          ],
          if (specialist &&
              dispute?['status'] == 'open' &&
              current['disputeOpen'] == true) ...[
            field(partialAmount, 'Принятая стоимость, ₸'),
            action('Предложить частичную приёмку', () async {
              final input = partialAmount.text.trim().replaceAll(',', '.');
              final parsed =
                  RegExp(r'^(\d{1,12})(?:\.(\d{1,2}))?$').firstMatch(input);
              if (parsed == null)
                throw StateError(
                    'Введите сумму в тенге, не более двух знаков после запятой');
              final tiyn = int.parse(parsed.group(1)!) * 100 +
                  int.parse((parsed.group(2) ?? '').padRight(2, '0'));
              await api('/disputes/${dispute!['id']}/proposals', body: {
                'version': dispute!['version'],
                'kind': 'partial_acceptance',
                'reason': 'Предлагаю согласовать стоимость выполненной части',
                'amount': {'currency': 'KZT', 'amountTiyn': tiyn},
              });
              partialAmount.clear();
              await refreshOrder();
            }),
          ],
          if (dispute != null && current['disputeOpen'] == true) ...[
            for (final (index, photo) in disputePhotos.indexed)
              action('Открыть фото ${index + 1}',
                  () => previewDisputePhoto(photo['id'] as String)),
            if (!specialist && disputePhotos.length < 3)
              action('Добавить фото к претензии',
                  () => addDisputePhoto(dispute!['id'] as String)),
          ],
          if (!specialist &&
              state == 'handover' &&
              current['disputeOpen'] == false) ...[
            field(disputeReason, 'Причина претензии'),
            action('Подать претензию', () async {
              await api('$path/disputes', body: {
                'jobVersion': version,
                'reason': disputeReason.text.trim(),
              });
              disputeReason.clear();
              await refreshOrder();
            }),
          ],
          if (specialist &&
              current['disputeOpen'] == true &&
              dispute?['status'] == 'open')
            action('Взять на исправление', () async {
              await api('/disputes/${dispute!['id']}/proposals', body: {
                'version': dispute!['version'],
                'kind': 'repair',
                'reason': 'Исправлю замечания и сдам работу повторно',
              });
              await refreshOrder();
            }),
          if (specialist &&
              current['disputeOpen'] == true &&
              dispute?['status'] == 'open')
            action('Передать на проверку возврата', () async {
              await api('/staging/disputes/${dispute!['id']}/return-review',
                  body: {
                    'version': dispute!['version'],
                    'reason': 'Исправление невозможно',
                  });
              await refreshOrder();
            }),
        ] else if (page == _OrderPage.refund) ...[
          sectionHeader('Возврат', 'Решение по претензии'),
          if (dispute != null && partial == null)
            _orderFacts(
                'Состояние претензии', [Text(dispute!['reason'] as String)]),
          if (payment != null)
            _orderFacts('Состояние счёта', [
              Text(switch (payment!['status']) {
                'refunded' => 'Возврат подтверждён',
                'partially_refunded' => 'Частичный возврат подтверждён',
                'return_pending' => 'Возврат ожидает сверки',
                _ => 'Подтверждение возврата ещё не получено',
              }),
            ]),
          if (partial != null &&
              agreed != null &&
              current['disputeOpen'] == true) ...[
            details(
                'Частичная приёмка: ${formatTiyn(partial['acceptedAmount']['amountTiyn'] as int)} ₸'),
            details(
                'К возврату: ${formatTiyn((agreed['total']['amountTiyn'] as int) - (partial['acceptedAmount']['amountTiyn'] as int))} ₸'),
            if (dispute?['status'] == 'return_review')
              const Text('Ожидается согласование и сверка возврата')
            else if (!specialist &&
                dispute?['status'] == 'awaiting_agreement') ...[
              action('Подтвердить частичную приёмку', () async {
                await api('$path/acceptances', body: {
                  'jobVersion': version,
                  'estimateId': agreed['id'],
                  'estimateVersion': agreed['version'],
                  'acceptedAmount': partial['acceptedAmount'],
                  'agreedPartialResolutionId': partial['id'],
                  'confirmed': true,
                });
                await refreshOrder();
              }),
              action('Отклонить предложение', () async {
                await api('/staging/disputes/${dispute!['id']}/decline-partial',
                    body: {'version': dispute!['version']});
                await refreshOrder();
              }),
            ],
          ],
        ] else if (page == _OrderPage.payout) ...[
          sectionHeader('Расчёты', 'Выплата мастеру'),
          if (payout?['amount']?['amountTiyn'] case final int amount)
            amountCard('Сумма выплаты', amount),
          if (specialist && state == 'accepted' && payout == null)
            action('Запросить выплату', () async {
              payout = await api('/payout-requests',
                  body: {'jobId': current['id'], 'jobVersion': version});
            }),
          if (payout != null)
            action('Обновить статус выплаты', () async {
              payout = await api('/payout-requests/${payout!['id']}');
            }),
        ],
      ],
    ];
  }

  Widget orderDetails(VoidCallback closeOrder) => Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: busy ? null : closeOrder,
            icon: const Icon(Icons.arrow_back),
            tooltip: 'Назад к заказам',
          ),
          title: const Text('Детали заказа'),
          actions: [
            IconButton(
              onPressed: busy ? null : () => perform(refreshOrder),
              icon: const Icon(Icons.refresh),
              tooltip: 'Обновить заказ',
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
                  if (error != null)
                    Semantics(liveRegion: true, child: Text(error!)),
                  ...jobControls(focused: true),
                ],
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (accessToken != null && (_showOrderList || _showOrderScreen)) {
      void close() {
        setState(() {
          if (_showOrderScreen) {
            if (_showOrderList) _returnedListOrder = order;
            _showOrderScreen = false;
          } else {
            _showOrderList = false;
            _returnedListOrder = null;
          }
        });
      }

      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !busy) close();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_showOrderList)
              Offstage(
                offstage: _showOrderScreen,
                child: OrderList(
                  specialist: specialist,
                  returnedOrder: _returnedListOrder,
                  close: close,
                  open: openListedOrder,
                  load: (history, cursor) => api(Uri(
                    path: '/staging/orders',
                    queryParameters: {
                      'role': specialist ? 'specialist' : 'customer',
                      'history': '$history',
                      if (cursor != null) 'cursor': cursor,
                    },
                  ).toString()),
                ),
              ),
            if (_showOrderScreen && order != null) orderDetails(close),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          MasterCheckMark(),
          SizedBox(width: 9),
          Text('МастерЧек'),
        ]),
        actions: [
          if (accessToken != null)
            TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                          accessToken = null;
                          challenge = null;
                          application = null;
                          order = null;
                          estimate = null;
                          payment = null;
                          payout = null;
                          inspection = null;
                          lastInspectionRefund = null;
                          inspectionQuote = null;
                          dispute = null;
                          disputePhotos = [];
                          error = null;
                          selectedWork = null;
                          selectedJob = null;
                          scope.clear();
                          portfolioDescription.clear();
                          code.clear();
                          enteredPhone.clear();
                          visibleOtp = null;
                          jobId.clear();
                          handoverPhoto = null;
                          handoverNote.clear();
                          specialistId.clear();
                          commandKeys.clear();
                        }),
                child: const Text('Выйти')),
        ],
      ),
      body: Center(
          child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
                'Синтетические данные · учебный код · без реальных платежей'),
            if (error != null) Semantics(liveRegion: true, child: Text(error!)),
            if (accessToken == null) ...[
              sectionHeader('Вход в МастерЧек',
                  challenge == null ? 'Ваш номер телефона' : 'Введите код'),
              ...signIn(),
            ] else ...[
              action(
                  specialist ? 'Режим клиента' : 'Режим мастера', switchRole),
              FilledButton(
                onPressed:
                    busy ? null : () => setState(() => _showOrderList = true),
                child: const Text('Список заказов'),
              ),
              if (specialist) ...applicationControls(),
              const Divider(),
              ...jobControls(),
            ],
          ],
        ),
      )),
    );
  }
}

class _OrderChat extends StatefulWidget {
  const _OrderChat(
      {required this.initial,
      required this.load,
      required this.send,
      required this.service});
  final String service;
  final Json initial;
  final Future<Json> Function({String? before, String? after}) load;
  final Future<void> Function(String) send;

  @override
  State<_OrderChat> createState() => _OrderChatState();
}

class _OrderChatState extends State<_OrderChat> with WidgetsBindingObserver {
  late final List<Json> _messages =
      (widget.initial['messages'] as List).cast<Json>().toList();
  final _older = <Json>[];
  late bool _hasOlder = widget.initial['hasOlder'] == true;
  bool _loadingOlder = false;
  static const _messageStart = ValueKey('recent-chat-messages');
  Object? _before() => _older.isEmpty
      ? (_messages.isEmpty ? null : _messages.first['id'])
      : _older.last['id'];
  final _message = TextEditingController();
  final _scroll = ScrollController();
  Timer? _poll;
  bool _loading = false;
  bool _sending = false;
  int _newMessages = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startPolling();
    _scroll.addListener(_clearMessageIndicator);
    _scrollToLatest();
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) {
      if (ModalRoute.of(context)?.isCurrent == true) _load();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPolling();
      if (ModalRoute.of(context)?.isCurrent == true) _load();
    } else {
      _poll?.cancel();
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    _message.dispose();
    super.dispose();
  }

  bool get _nearLatest =>
      !_scroll.hasClients || _scroll.position.extentAfter < 80;

  void _clearMessageIndicator() {
    if (_newMessages != 0 && _nearLatest) {
      setState(() => _newMessages = 0);
    }
  }

  Future<void> _scrollToLatest() async {
    await WidgetsBinding.instance.endOfFrame;
    for (var attempt = 0;
        attempt < 4 && mounted && _scroll.hasClients;
        attempt++) {
      if (_scroll.position.extentAfter < 1) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  Future<void> _load({bool manual = false, bool follow = false}) async {
    if (_loading) return;
    _loading = true;
    try {
      final after = _messages.isEmpty ? null : _messages.last['id'].toString();
      final page = await widget.load(after: after);
      if (!mounted) return;
      final messages = (page['messages'] as List).cast<Json>();
      final nearBottom = _nearLatest;
      if (messages.isNotEmpty || _error == 'Не удалось обновить чат.') {
        setState(() {
          _messages.addAll(messages);
          if (!nearBottom && !follow) {
            _newMessages +=
                messages.where((message) => message['mine'] != true).length;
          }
          if (after == null) _hasOlder = page['hasOlder'] == true;
          if (_error == 'Не удалось обновить чат.') _error = null;
        });
        if (follow || nearBottom) _scrollToLatest();
      }
    } catch (_) {
      if (mounted && manual)
        setState(() => _error = 'Не удалось обновить чат.');
    } finally {
      _loading = false;
    }
  }

  Future<void> _loadOlder() async {
    final before = _before();
    if (_loadingOlder || !_hasOlder || before == null) return;
    setState(() => _loadingOlder = true);
    try {
      final page = await widget.load(before: before.toString());
      if (!mounted) return;
      setState(() {
        _older.addAll((page['messages'] as List).cast<Json>().reversed);
        _hasOlder = page['hasOlder'] == true;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось загрузить историю чата.')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _send() async {
    final text = _message.text.trim();
    if (_sending || text.isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.send(text);
      if (!mounted) return;
      _message.clear();
      await _load(manual: true, follow: true);
    } catch (_) {
      if (mounted) setState(() => _error = 'Не удалось отправить сообщение.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _bubble(Json message) => Align(
        alignment: message['mine'] == true
            ? Alignment.centerRight
            : Alignment.centerLeft,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 335),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: message['mine'] == true
                ? MasterCheckDesign.sage
                : MasterCheckDesign.warm,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                message['mine'] == true
                    ? 'Вы'
                    : switch (message['senderRole']) {
                        'customer' => 'Заказчик',
                        'specialist' => 'Мастер',
                        _ => 'Собеседник',
                      },
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              Text(message['text'] as String),
              if (message['localTime'] case final String time)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('$time · Павлодар',
                      style: Theme.of(context).textTheme.bodySmall),
                ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Чат заказа'), actions: [
          if (_hasOlder)
            IconButton(
              onPressed: _loadingOlder ? null : _loadOlder,
              icon: const Icon(Icons.history),
              tooltip: 'Загрузить более ранние сообщения',
            ),
          IconButton(
              onPressed: () => _load(manual: true),
              icon: const Icon(Icons.refresh),
              tooltip: 'Обновить чат'),
        ]),
        body: SafeArea(
            child: Center(
                child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(children: [
            if (widget.service.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(widget.service,
                    style: Theme.of(context).textTheme.titleMedium),
              ),
            Expanded(
                child: Stack(fit: StackFit.expand, children: [
              CustomScrollView(
                controller: _scroll,
                center: _messageStart,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverList.builder(
                      itemCount: _older.length,
                      itemBuilder: (_, index) => _bubble(_older[index]),
                    ),
                  ),
                  SliverPadding(
                    key: _messageStart,
                    padding: const EdgeInsets.all(16),
                    sliver: _messages.isEmpty
                        ? const SliverToBoxAdapter(
                            child: Text('Сообщений пока нет.'))
                        : SliverList.builder(
                            itemCount: _messages.length,
                            itemBuilder: (_, index) =>
                                _bubble(_messages[index]),
                          ),
                  ),
                ],
              ),
              if (_newMessages > 0)
                Positioned(
                  right: 16,
                  bottom: 12,
                  child: Semantics(
                    liveRegion: true,
                    child: FilledButton.tonalIcon(
                      onPressed: _scrollToLatest,
                      icon: const Icon(Icons.arrow_downward),
                      label: Text('Новые сообщения · $_newMessages'),
                    ),
                  ),
                ),
            ])),
            if (_error != null) Text(_error!),
            Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                        controller: _message,
                        enabled: !_sending,
                        maxLength: 2000,
                        decoration:
                            const InputDecoration(labelText: 'Сообщение')),
                    FilledButton(
                        onPressed: _sending ? null : _send,
                        child: const Text('Отправить сообщение')),
                  ],
                )),
          ]),
        ))),
      );
}

class _OrderPhoto extends StatefulWidget {
  const _OrderPhoto({super.key, required this.load, required this.label});

  final Future<Uint8List> Function() load;
  final String label;

  @override
  State<_OrderPhoto> createState() => _OrderPhotoState();
}

class _OrderPhotoState extends State<_OrderPhoto> {
  late Future<Uint8List> photo = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
        future: photo,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return TextButton(
              onPressed: () => setState(() => photo = widget.load()),
              child: const Text('Повторить загрузку фотографии'),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: double.infinity,
                height: 188,
                child: orderPhotoImage(snapshot.requireData, widget.label),
              ),
            ),
          );
        },
      );
}

class _OrderReview extends StatefulWidget {
  const _OrderReview({required this.save});

  final Future<void> Function(int rating, String comment) save;

  @override
  State<_OrderReview> createState() => _OrderReviewState();
}

class _OrderReviewState extends State<_OrderReview> {
  final comment = TextEditingController();
  int? rating;
  bool saving = false;
  String? error;

  @override
  void dispose() {
    comment.dispose();
    super.dispose();
  }

  Future<void> submit(int value) async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.save(value, comment.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (exception) {
      if (mounted)
        setState(() {
          saving = false;
          error = exception is StateError
              ? exception.message
              : 'Не удалось сохранить отзыв';
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !saving,
        child: AlertDialog(
          title: const Text('Оставить отзыв'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Wrap(
                spacing: 4,
                children: [
                  for (var value = 1; value <= 5; value++)
                    ChoiceChip(
                      label: Text('$value'),
                      tooltip: 'Оценка $value из 5',
                      selected: rating == value,
                      onSelected:
                          saving ? null : (_) => setState(() => rating = value),
                    ),
                ],
              ),
              TextField(
                controller: comment,
                enabled: !saving,
                maxLength: 1000,
                maxLines: 3,
                decoration:
                    const InputDecoration(labelText: 'Комментарий к отзыву'),
              ),
              if (error != null)
                Semantics(liveRegion: true, child: Text(error!)),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed:
                  saving || rating == null ? null : () => submit(rating!),
              child: const Text('Сохранить отзыв'),
            ),
          ],
        ),
      );
}
