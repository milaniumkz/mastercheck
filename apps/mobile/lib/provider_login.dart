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

import 'service_picker.dart';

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
  Service? _trialService;
  Service? _trialDraft;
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
      if (response.statusCode != 200) return;
      final availability = jsonDecode(response.body) as Map<String, dynamic>;
      if (mounted) {
        setState(() {
          _loginAvailable = availability['login'] == true;
          _trial = availability['trial'] == true;
        });
      }
    } catch (_) {
      // The login form can still report its own connection error.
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
        setState(() {
          if (_trial && _confirmed) _trialService = selected;
          _message = '${selected.name} · ${selected.group}';
        });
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
      final phone = _phone.text.replaceAll(RegExp(r'[\s()-]'), '');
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
        _code.clear();
        _phone.clear();
        _screenCode = null;
        _message = _trial ? 'Пробный вход выполнен' : 'Номер подтверждён';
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
        _trialService = null;
        _trialDraft = null;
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
          _message = null;
        });
    } catch (_) {
      if (mounted) setState(() => _message = 'Не удалось завершить сеанс');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('МастерЧек Pro')),
        body: Center(
            child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            OutlinedButton(
              onPressed: _busy ? null : _openCatalog,
              child: const Text('Каталог услуг'),
            ),
            const SizedBox(height: 12),
            if (!_confirmed && _loginAvailable == false && !_trial)
              const Text(
                  'Вход через WhatsApp пока недоступен. Каталог открыт.'),
            if (_trial)
              const Text(
                  'Пробный режим. Код появится на экране. Заявка останется в этом браузере до выхода.'),
            if (!_confirmed && (_loginAvailable == true || _trial)) ...[
              TextField(
                controller: _phone,
                enabled: !_busy && _challenge == null,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                    labelText: 'Мобильный номер', hintText: '+7XXXXXXXXXX'),
              ),
              const SizedBox(height: 8),
              if (_screenCode != null)
                Semantics(
                    liveRegion: true,
                    child: Text('Код на экране: $_screenCode')),
              if (_challenge != null)
                TextField(
                  controller: _code,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6)
                  ],
                  autofillHints: const [AutofillHints.oneTimeCode],
                  decoration:
                      const InputDecoration(labelText: 'Одноразовый код'),
                ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _busy ? null : () => _run(_challenge != null),
                child: Text(_challenge == null
                    ? (_trial
                        ? 'Получить код на экране'
                        : 'Получить код в WhatsApp')
                    : 'Войти'),
              ),
              if (_challenge != null)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _challenge = null;
                            _screenCode = null;
                            _message = null;
                            _code.clear();
                          }),
                  child: const Text('Запросить новый код или изменить номер'),
                ),
            ],
            if (_confirmed) ...[
              if (_trial && _trialService != null)
                FilledButton(
                  onPressed: () => setState(() {
                    _trialDraft = _trialService;
                    _message = null;
                  }),
                  child: const Text('Создать пробную заявку'),
                ),
              if (_trialDraft != null)
                Text('Черновик заявки: ${_trialDraft!.name}'),
              if (!_trial &&
                  !kIsWeb &&
                  (defaultTargetPlatform == TargetPlatform.android ||
                      defaultTargetPlatform == TargetPlatform.iOS))
                FilledButton(
                    onPressed: _busy ? null : _enablePush,
                    child: const Text('Включить уведомления')),
              TextButton(
                  onPressed: _busy ? null : _logout,
                  child: const Text('Выйти')),
            ],
            if (_message != null)
              Semantics(liveRegion: true, child: Text(_message!)),
          ]),
        )),
      );
}
