import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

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

  @override
  void dispose() {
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
            _endpoint(verify ? 'otp/verify' : 'otp/challenges'),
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
      if (verify) {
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
        _confirmed = true;
        _code.clear();
        _message = 'Номер подтверждён';
      } else {
        _challenge = data['challengeId'] as String;
        _code.clear();
        _message = 'Код отправлен в WhatsApp';
      }
    } on StateError catch (error) {
      _message = error.message;
    } catch (_) {
      _message = 'Не удалось связаться с сервером. Попробуйте ещё раз.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('МастерЧек')),
        body: Center(
            child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (!_confirmed) ...[
              TextField(
                controller: _phone,
                enabled: !_busy && _challenge == null,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                    labelText: 'Мобильный номер', hintText: '+7XXXXXXXXXX'),
              ),
              const SizedBox(height: 8),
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
                      const InputDecoration(labelText: 'Код из WhatsApp'),
                ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _busy ? null : () => _run(_challenge != null),
                child: Text(
                    _challenge == null ? 'Получить код в WhatsApp' : 'Войти'),
              ),
              if (_challenge != null)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _challenge = null;
                            _message = null;
                            _code.clear();
                          }),
                  child: const Text('Запросить новый код или изменить номер'),
                ),
            ],
            if (_message != null)
              Semantics(liveRegion: true, child: Text(_message!)),
          ]),
        )),
      );
}
