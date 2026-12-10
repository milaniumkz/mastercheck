import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'master_application.dart';
import 'service_picker.dart';
import 'trial_session.dart';

class ProviderLogin extends StatefulWidget {
  const ProviderLogin({super.key});

  @override
  State<ProviderLogin> createState() => _ProviderLoginState();
}

class _ProviderLoginState extends State<ProviderLogin> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _client = http.Client();
  String? _challenge;
  String? _message;
  bool _busy = false;
  bool _confirmed = false;
  String? _accessToken;
  bool? _loginAvailable;
  bool _trial = false;
  String? _screenCode;
  int _section = 0;
  String _search = '';
  final _drafts = <String, Service>{};
  final _profileName = TextEditingController();
  MasterApplicationDraft _masterDraft = MasterApplicationDraft();
  bool _masterMode = false;
  String _maskedPhone = '';
  int? _trialExpiresAt;
  Future<List<Service>>? _services;

  @override
  void initState() {
    super.initState();
    _checkAvailability();
  }

  Future<void> _checkAvailability() async {
    try {
      final response = await _client
          .get(_endpoint('session').resolve('/availability'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) throw StateError('Settings unavailable');
      final availability = jsonDecode(response.body) as Map<String, dynamic>;
      if (mounted) {
        setState(() {
          _loginAvailable = availability['login'] == true;
          _trial = availability['trial'] == true;
          if (_trial) {
            _restoreWorkspace();
          } else {
            writeTrialSession(null);
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loginAvailable = false);
    }
  }

  Future<List<Service>> _loadServices() async {
    final response = await _client
        .get(_endpoint('session').resolve('/catalog/services'))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200)
      throw StateError('Каталог временно недоступен');
    final payload =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    return [
      for (final group in payload['groups'] as List)
        for (final service in group['services'] as List)
          (
            id: service['id'] as String,
            name: service['name'] as String,
            group: group['name'] as String,
            searchTerms: group['searchTerms'] as String
          ),
    ];
  }

  Future<void> _openCatalog() async {
    setState(() => _busy = true);
    try {
      final services = await (_services ??= _loadServices());
      if (!mounted) return;
      final selected = await showServicePicker(context, services);
      if (selected != null && mounted) {
        setState(() => _message = '${selected.name} · ${selected.group}');
      }
    } catch (_) {
      _services = null;
      if (mounted) setState(() => _message = 'Каталог временно недоступен');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  StreamSubscription<String>? _pushRefresh;
  StreamSubscription<RemoteMessage>? _pushForeground;
  StreamSubscription<RemoteMessage>? _pushOpen;
  final Set<String> _seenPushIds = {};

  @override
  void dispose() {
    _pushRefresh?.cancel();
    _pushForeground?.cancel();
    _pushOpen?.cancel();
    _phone.dispose();
    _profileName.dispose();
    _code.dispose();
    _client.close();
    super.dispose();
  }

  Uri _endpoint(String path) {
    const settings = String.fromEnvironment('MASTERCHECK_API_ORIGIN');
    final origin =
        settings.isEmpty && kIsWeb ? Uri.base : Uri.tryParse(settings);
    if (origin == null ||
        origin.scheme != 'https' ||
        !origin.hasAuthority ||
        origin.userInfo.isNotEmpty) {
      throw StateError('Для входа нужен HTTPS-адрес сервера МастерЧек');
    }
    return origin.resolve('/auth/provider/$path');
  }

  Future<void> _run(bool verify) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final phone = '+7${_phone.text}';
      if (!verify && !RegExp(r'^\+7[67]\d{9}$').hasMatch(phone)) {
        throw StateError('Введите номер в формате +7XXXXXXXXXX');
      }
      final code = _code.text;
      if (verify && code.length != 6) {
        throw StateError('Введите шесть цифр из сообщения');
      }
      final random = Random.secure();
      final key = List.generate(
              24, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join();
      final response = await _client
          .post(
            _trial
                ? _endpoint('session')
                    .resolve('/trial/otp/${verify ? 'verify' : 'challenges'}')
                : _endpoint(verify ? 'otp/verify' : 'otp/challenges'),
            headers: {
              'content-type': 'application/json',
              'idempotency-key': key
            },
            body: jsonEncode(verify
                ? {'challengeId': _challenge, 'code': code}
                : {
                    'phone': phone,
                    'channel': 'whatsapp',
                    'locale': 'ru',
                    'consentVersion': 'whatsapp-auth-v1'
                  }),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 404) {
        throw StateError('Вход через WhatsApp пока недоступен в этой среде');
      }
      final data =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode >= 400) {
        throw StateError(data['message'] as String? ?? 'Запрос не выполнен');
      }
      if (verify && !_trial) {
        final token = data['accessToken'] as String;
        final session = await _client.get(_endpoint('session'), headers: {
          'authorization': 'Bearer $token',
        }).timeout(const Duration(seconds: 15));
        if (session.statusCode != 200) {
          throw StateError('Сервер не подтвердил сессию. Запросите новый код.');
        }
      }
      if (!mounted) return;
      if (verify) {
        _accessToken = data['accessToken'] as String?;
        _confirmed = true;
        _section = 0;
        _search = '';
        _code.clear();
        _maskedPhone = '+7 ••• ••• ${phone.substring(phone.length - 4)}';
        _phone.clear();
        _screenCode = null;
        _message = null;
        if (_trial) {
          _trialExpiresAt = DateTime.now()
              .add(const Duration(hours: 1))
              .millisecondsSinceEpoch;
          _saveWorkspace();
        }
      } else {
        _challenge = data['challengeId'] as String;
        _code.clear();
        _screenCode = data['screenCode'] as String?;
        _message = _trial ? null : 'Код отправлен в WhatsApp';
      }
    } on StateError catch (error) {
      _message = error.message;
    } catch (_) {
      _message = 'Не удалось связаться с сервером. Попробуйте ещё раз.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _registerPush(String token, String sessionToken) async {
    if (_accessToken != sessionToken) return;
    final response = await _client
        .post(
          _endpoint('push/devices'),
          headers: {
            'content-type': 'application/json',
            'authorization': 'Bearer $sessionToken',
          },
          body: jsonEncode({
            'token': token,
            'platform':
                defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode >= 300) {
      throw StateError('Сервер не подключил уведомления');
    }
  }

  void _showPush(RemoteMessage message) {
    final id = message.data['eventId'];
    if (!mounted ||
        _accessToken == null ||
        id is! String ||
        !_seenPushIds.add(id)) return;
    if (_seenPushIds.length > 64) _seenPushIds.remove(_seenPushIds.first);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('В МастерЧеке есть обновление')),
    );
  }

  Future<void> _enablePush() async {
    final sessionToken = _accessToken;
    if (sessionToken == null) return;
    setState(() => _busy = true);
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        throw StateError('Разрешение на уведомления не предоставлено');
      }
      if (defaultTargetPlatform == TargetPlatform.iOS &&
          await messaging.getAPNSToken() == null) {
        throw StateError(
            'Устройство ещё не получило токен APNs. Повторите через несколько секунд.');
      }
      final token = await messaging.getToken();
      if (token == null)
        throw StateError('Устройство не получило токен уведомлений');
      await _registerPush(token, sessionToken);
      _pushRefresh ??= messaging.onTokenRefresh.listen((token) async {
        try {
          await _registerPush(token, sessionToken);
        } catch (_) {
          if (mounted)
            setState(() => _message = 'Обновите подключение уведомлений');
        }
      });
      _pushForeground ??= FirebaseMessaging.onMessage.listen(_showPush);
      _pushOpen ??= FirebaseMessaging.onMessageOpenedApp.listen(_showPush);
      final initial = await messaging.getInitialMessage();
      if (initial != null) _showPush(initial);
      if (mounted) setState(() => _message = 'Уведомления подключены');
    } catch (error) {
      if (mounted)
        setState(() => _message =
            error is StateError ? error.message : 'Уведомления недоступны');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    if (_trial) {
      setState(() {
        _confirmed = false;
        _challenge = null;
        _screenCode = null;
        _clearWorkspace();
        _message = null;
      });
      return;
    }
    setState(() => _busy = true);
    try {
      final response =
          await _client.post(_endpoint('session/logout'), headers: {
        'authorization': 'Bearer $_accessToken',
      }).timeout(const Duration(seconds: 15));
      if (response.statusCode != 401 && response.statusCode >= 300) {
        throw StateError('Не удалось завершить сеанс');
      }
      _accessToken = null;
      await _pushRefresh?.cancel();
      await _pushForeground?.cancel();
      await _pushOpen?.cancel();
      _pushRefresh = null;
      _pushForeground = null;
      _pushOpen = null;
      _seenPushIds.clear();
      if (!kIsWeb && Firebase.apps.isNotEmpty) {
        await FirebaseMessaging.instance
            .deleteToken()
            .catchError((Object _) {});
      }
      if (mounted)
        setState(() {
          _confirmed = false;
          _challenge = null;
          _phone.clear();
          _clearWorkspace();
          _message = null;
        });
    } catch (_) {
      if (mounted) setState(() => _message = 'Не удалось завершить сеанс');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, String> _serviceSnapshot(Service service) => {
        'id': service.id,
        'name': service.name,
        'group': service.group,
        'searchTerms': service.searchTerms,
      };

  Service _readService(Map<String, dynamic> value) => (
        id: value['id'] as String,
        name: value['name'] as String,
        group: value['group'] as String,
        searchTerms: value['searchTerms'] as String,
      );

  void _saveWorkspace() {
    if (!_trial || !_confirmed || _trialExpiresAt == null) return;
    writeTrialSession(jsonEncode({
      'until': _trialExpiresAt,
      'section': _section,
      'name': _profileName.text,
      'phone': _maskedPhone,
      'masterMode': _masterMode,
      'drafts': _drafts.values.map(_serviceSnapshot).toList(),
      'master': {
        'step': _masterDraft.step,
        'city': _masterDraft.city,
        'services': _masterDraft.services.values.map(_serviceSnapshot).toList(),
        'workName': _masterDraft.workName,
        'portfolioTitle': _masterDraft.portfolioTitle,
        'portfolioDescription': _masterDraft.portfolioDescription,
        'reviewed': _masterDraft.reviewed,
      },
    }));
  }

  void _restoreWorkspace() {
    final raw = readTrialSession();
    if (raw == null) return;
    try {
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      final expires = saved['until'] as int;
      if (expires <= DateTime.now().millisecondsSinceEpoch) {
        writeTrialSession(null);
        return;
      }
      final master = saved['master'] as Map<String, dynamic>;
      _trialExpiresAt = expires;
      _section = (saved['section'] as int).clamp(0, 2);
      _profileName.text = saved['name'] as String;
      _maskedPhone = saved['phone'] as String;
      _masterMode = saved['masterMode'] as bool;
      _drafts.addEntries(
        (saved['drafts'] as List)
            .cast<Map<String, dynamic>>()
            .map(_readService)
            .map((service) => MapEntry(service.id, service)),
      );
      _masterDraft
        ..step = (master['step'] as int).clamp(0, 4)
        ..city = master['city'] as String
        ..workName = master['workName'] as String
        ..portfolioTitle = master['portfolioTitle'] as String
        ..portfolioDescription = master['portfolioDescription'] as String
        ..reviewed = master['reviewed'] as bool;
      _masterDraft.services.addEntries(
        (master['services'] as List)
            .cast<Map<String, dynamic>>()
            .map(_readService)
            .map((service) => MapEntry(service.id, service)),
      );
      _confirmed = true;
    } catch (_) {
      _section = 0;
      _clearWorkspace();
    }
  }

  void _clearWorkspace() {
    writeTrialSession(null);
    _trialExpiresAt = null;
    _drafts.clear();
    _profileName.clear();
    _masterDraft = MasterApplicationDraft();
    _masterMode = false;
    _maskedPhone = '';
  }

  Future<void> _openMasterApplication() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => MasterApplicationPage(
        draft: _masterDraft,
        onChanged: _saveWorkspace,
        loadServices: () => _services ??= _loadServices(),
      ),
    ));
    if (mounted) setState(() {});
  }

  Future<void> _editProfile() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        appBar: AppBar(title: const Text('Личные данные')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  TextField(
                    controller: _profileName,
                    onChanged: (_) => _saveWorkspace(),
                    maxLength: 80,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Имя'),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.phone_outlined),
                    title: Text(_maskedPhone),
                    subtitle: Text(
                        _trial ? 'Номер не подтверждён' : 'Номер подтверждён'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Сохранить'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
    if (mounted) setState(() {});
  }

  List<Widget> _profile(BuildContext context) {
    final displayName = _profileName.text.trim();
    return [
      Card(
        child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.person_outline)),
          title: Text(displayName.isEmpty ? 'Мой аккаунт' : displayName),
          subtitle: Text(_maskedPhone),
          trailing: const Icon(Icons.chevron_right),
          onTap: _editProfile,
        ),
      ),
      const SizedBox(height: 12),
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(
              value: false,
              label: Text('Клиент'),
              icon: Icon(Icons.home_outlined)),
          ButtonSegment(
              value: true,
              label: Text('Мастер'),
              icon: Icon(Icons.handyman_outlined)),
        ],
        selected: {_masterMode},
        onSelectionChanged: (options) => setState(() {
          _masterMode = options.single;
          _saveWorkspace();
        }),
      ),
      const SizedBox(height: 12),
      if (_masterMode)
        Card(
          child: ListTile(
            leading: const Icon(Icons.assignment_ind_outlined),
            title: const Text('Анкета мастера'),
            subtitle: Text(_masterDraft.reviewed
                ? 'Черновик сохранён'
                : 'Проверка не пройдена'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openMasterApplication,
          ),
        )
      else
        Card(
          child: ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('Мои заказы'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() {
              _section = 1;
              _saveWorkspace();
            }),
          ),
        ),
      if (!_trial &&
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS))
        OutlinedButton.icon(
          onPressed: _busy ? null : _enablePush,
          icon: const Icon(Icons.notifications_outlined),
          label: const Text('Включить уведомления'),
        )
      else
        const ListTile(
          leading: Icon(Icons.notifications_outlined),
          title: Text('Уведомления'),
          subtitle: Text(
              'Доступны после подключения подтверждённого входа в приложении'),
        ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _busy ? null : _logout,
        icon: const Icon(Icons.logout),
        label: const Text('Выйти'),
      ),
      if (_message != null) Semantics(liveRegion: true, child: Text(_message!)),
    ];
  }

  void _changeNumber() {
    setState(() {
      _challenge = null;
      _screenCode = null;
      _message = null;
      _code.clear();
    });
  }

  List<Widget> _signInFields(BuildContext context) {
    final theme = Theme.of(context);
    final waitingForCode = _challenge != null;
    return [
      if (!waitingForCode)
        TextField(
          controller: _phone,
          enabled: !_busy,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumberNational],
          inputFormatters: [
            TextInputFormatter.withFunction((oldValue, newValue) {
              final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
              final hasCountryCode =
                  newValue.text.trimLeft().startsWith('+7') ||
                      (digits.length == 11 &&
                          (digits.startsWith('7') || digits.startsWith('8')));
              if (!hasCountryCode) return newValue;
              final national = digits.substring(1);
              return TextEditingValue(
                text: national,
                selection: TextSelection.collapsed(offset: national.length),
              );
            }),
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(10),
          ],
          textInputAction: TextInputAction.go,
          onSubmitted: (_) {
            if (!_busy) _run(false);
          },
          decoration: const InputDecoration(
            prefixIcon: Padding(
              padding: EdgeInsets.only(left: 14, right: 8),
              child: Center(widthFactor: 1, child: Text('+7')),
            ),
            labelText: 'Мобильный номер',
            hintText: '700 000 00 00',
          ),
        )
      else ...[
        Text('+7 ${_phone.text}', style: theme.textTheme.bodyLarge),
        const SizedBox(height: 16),
        if (_screenCode != null) ...[
          Semantics(
            liveRegion: true,
            label: 'Код на экране: $_screenCode',
            child: ExcludeSemantics(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xffedf4ee),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Код на экране'),
                      Text(_screenCode!,
                          style: theme.textTheme.titleLarge?.copyWith(
                            letterSpacing: 4,
                            fontWeight: FontWeight.w700,
                          )),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        TextField(
          controller: _code,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) {
            if (!_busy) _run(true);
          },
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          autofillHints: const [AutofillHints.oneTimeCode],
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.password_outlined),
            labelText: 'Одноразовый код',
          ),
        ),
      ],
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _busy ? null : () => _run(waitingForCode),
        child: Text(waitingForCode
            ? 'Войти'
            : _trial
                ? 'Получить код'
                : 'Получить код в WhatsApp'),
      ),
      if (waitingForCode)
        TextButton(
          onPressed: _busy ? null : _changeNumber,
          child: const Text('Изменить номер или запросить новый код'),
        ),
    ];
  }

  Widget _homeCatalog() {
    return FutureBuilder<List<Service>>(
      future: _services ??= _loadServices(),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Не удалось загрузить каталог.'),
              TextButton(
                onPressed: () => setState(() => _services = _loadServices()),
                child: const Text('Повторить'),
              ),
            ],
          );
        }
        String normalize(String text) =>
            text.toLowerCase().replaceAll('ё', 'е').trim();
        final terms = normalize(_search).split(RegExp(r'\s+'));
        final groups = <String, List<Service>>{};
        for (final service in snapshot.data!) {
          final text = normalize(
              '${service.name} ${service.group} ${service.searchTerms}');
          if (terms.every(text.contains)) {
            groups.putIfAbsent(service.group, () => []).add(service);
          }
        }
        return Column(
          children: [
            TextField(
              key: const ValueKey('home-service-search'),
              onChanged: (value) => setState(() => _search = value),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Поиск услуг',
              ),
            ),
            const SizedBox(height: 16),
            if (groups.isEmpty)
              const Text('Услуги не найдены')
            else
              for (final group in groups.entries)
                Card(
                  key: ValueKey((group.key, _search.isNotEmpty)),
                  child: ExpansionTile(
                    initiallyExpanded: _search.isNotEmpty,
                    title: Text(group.key),
                    children: [
                      for (final service in group.value)
                        ListTile(
                          title: Text(service.name),
                          trailing: _trial && !_masterMode
                              ? IconButton(
                                  tooltip: 'В черновик: ${service.name}',
                                  icon: const Icon(Icons.add_circle_outline),
                                  onPressed: () => setState(() {
                                    _drafts[service.id] = service;
                                    _section = 1;
                                    _search = '';
                                    _saveWorkspace();
                                  }),
                                )
                              : null,
                        ),
                    ],
                  ),
                ),
          ],
        );
      },
    );
  }

  Widget _home(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: const Color(0xffeef3ee),
      appBar: AppBar(title: const Text('МастерЧек')),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _section,
        onDestinationSelected: (index) => setState(() {
          _section = index;
          _search = '';
          _saveWorkspace();
        }),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined), label: 'Главная'),
          NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined), label: 'Заказы'),
          NavigationDestination(
              icon: Icon(Icons.person_outline), label: 'Профиль'),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: ListView(
              key: ValueKey(_section),
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
              children: [
                Text(
                  const ['Каталог услуг', 'Мои заказы', 'Профиль'][_section],
                  style: theme.textTheme.headlineMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                if (_section == 0) _homeCatalog(),
                if (_section == 1) ...[
                  if (_drafts.isEmpty)
                    const Text('Заказов пока нет.')
                  else
                    for (final draft in _drafts.values)
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.description_outlined),
                          title: Text(draft.name),
                          subtitle: const Text('Черновик в этой вкладке'),
                          trailing: IconButton(
                            tooltip: 'Убрать черновик: ${draft.name}',
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () => setState(() {
                              _drafts.remove(draft.id);
                              _saveWorkspace();
                            }),
                          ),
                        ),
                      ),
                ],
                if (_section == 2) ..._profile(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_confirmed) return _home(context);
    final theme = Theme.of(context);
    final title = _challenge == null ? 'Вход по номеру' : 'Введите код';
    return Scaffold(
      backgroundColor: const Color(0xffeef3ee),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 780;
            final card = Container(
              padding: EdgeInsets.all(wide ? 48 : 24),
              decoration: const BoxDecoration(color: Colors.white),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                      )),
                  const SizedBox(height: 24),
                  if (_loginAvailable == true || _trial)
                    ..._signInFields(context)
                  else if (_loginAvailable == null)
                    const Center(child: CircularProgressIndicator())
                  else
                    const Text('Вход временно недоступен.'),
                  if (_message != null) ...[
                    const SizedBox(height: 12),
                    Semantics(liveRegion: true, child: Text(_message!)),
                  ],
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _openCatalog,
                    icon: const Icon(Icons.grid_view_outlined, size: 18),
                    label: const Text('Каталог услуг'),
                  ),
                ],
              ),
            );
            final brand = Container(
              padding: EdgeInsets.all(wide ? 40 : 22),
              color: const Color(0xff143c31),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xffd9f1e0),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: SizedBox.square(
                      dimension: wide ? 56 : 42,
                      child: Icon(Icons.home_repair_service_outlined,
                          size: wide ? 30 : 23, color: const Color(0xff143c31)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('МастерЧек',
                      style: TextStyle(
                        fontSize: wide ? 34 : 24,
                        letterSpacing: -0.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      )),
                ],
              ),
            );
            return Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(wide ? 32 : 16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: Material(
                    elevation: 3,
                    shadowColor: const Color(0x28304736),
                    borderRadius: BorderRadius.circular(24),
                    clipBehavior: Clip.antiAlias,
                    child: wide
                        ? IntrinsicHeight(
                            child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(width: 300, child: brand),
                              Expanded(child: card),
                            ],
                          ))
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [brand, card],
                          ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
