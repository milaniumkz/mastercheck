import 'package:web/web.dart';

const _key = 'mastercheck.trial.v1';

String? readTrialSession() {
  try {
    return window.sessionStorage.getItem(_key);
  } catch (_) {
    return null;
  }
}

void writeTrialSession(String? value) {
  try {
    final storage = window.sessionStorage;
    if (value == null) {
      storage.removeItem(_key);
    } else {
      storage.setItem(_key, value);
    }
  } catch (_) {
    // Storage can be disabled by the browser.
  }
}
