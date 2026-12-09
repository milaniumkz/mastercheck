import 'package:flutter/foundation.dart';
import 'demo_adapter.dart';
import 'domain.dart';

enum Screen {
  home, roles, phone, code, master, review, masterStatus, profile,
  estimate, handover, quality, act, dispute, payout,
}

class FrontController extends ChangeNotifier {
  FrontController({FrontAdapter? adapter}) : adapter = adapter ?? const DemoAdapter();
  final FrontAdapter adapter;
  final List<Screen> _history = [];
  Screen screen = Screen.home;
  AccountRole targetRole = AccountRole.client;
  bool authenticated = false;
  bool _challengeOpen = false;
  MasterDraft draft = const MasterDraft();
  Job? job;
  String? error;
  String slot = '18:30';
  int futureFeeBasisPoints = 1200;

  void goto(Screen next) {
    if (next != screen) _history.add(screen);
    screen = next;
    error = null;
    notifyListeners();
  }

  void back() {
    screen = _history.isEmpty ? Screen.home : _history.removeLast();
    error = null;
    notifyListeners();
  }

  void openOrder() {
    final j = job;
    goto(j == null ? Screen.home : switch (j.status) {
      JobStatus.estimate || JobStatus.paid => Screen.estimate,
      JobStatus.disputed || JobStatus.refundPending || JobStatus.refunded => Screen.dispute,
      _ => Screen.handover,
    });
  }

  void beginRole(AccountRole role) {
    targetRole = role;
    if (!authenticated) { _challengeOpen = false; goto(Screen.phone); return; }
    goto(role == AccountRole.client ? Screen.home :
        draft.status == MasterStatus.review || draft.status == MasterStatus.changes
        ? Screen.masterStatus : Screen.master);
  }

  void sendCode(String input) {
    if (!adapter.beginCode(input)) { fail('Введите номер в формате +7 XXX XXX XX XX.'); return; }
    _challengeOpen = true; goto(Screen.code);
  }

  void verifyCode(String input) {
    if (!_challengeOpen || screen != Screen.code) { fail('Сначала запросите код.'); return; }
    if (!adapter.verifyCode(input)) { fail('Код неверный. Попробуйте снова.'); return; }
    _challengeOpen = false; authenticated = true;
    beginRole(targetRole);
  }

  void restartAuth() { _challengeOpen = false; goto(Screen.phone); }

  void fail(String message) { error = message; notifyListeners(); }

  void restoreDraft(MasterDraft value) { draft = value; notifyListeners(); }

  bool get _draftEditable => draft.status == MasterStatus.draft || draft.status == MasterStatus.changes;

  void setProof(Proof proof) {
    if (!_draftEditable) return;
    draft = draft.copy(proof: proof); error = null; notifyListeners();
  }

  void toggleWork(WorkKind kind) {
    if (!_draftEditable) return;
    final works = [...draft.works];
    if (works.contains(kind)) { works.remove(kind); } else { works.add(kind); }
    draft = draft.copy(works: works); error = null; notifyListeners();
  }

  void setExample(int? example) {
    if (example == null || !_draftEditable) return;
    draft = draft.copy(example: example); error = null; notifyListeners();
  }

  void togglePhoto() {
    if (!_draftEditable) return;
    draft = draft.copy(photo: !draft.photo); notifyListeners();
  }

  void editStep(int i) {
    if (!_draftEditable) return;
    draft = draft.copy(step: i); goto(Screen.master);
  }

  void nextStep() {
    if (!_draftEditable) return;
    final step = draft.step;
    if (step == 0 && draft.proof == null) { fail('Выберите документ личности.'); return; }
    if (step == 1 && draft.works.isEmpty) { fail('Выберите хотя бы одну услугу.'); return; }
    if (step == 2 && draft.example == null) { fail('Добавьте один пример работы.'); return; }
    if (step == 2) { goto(Screen.review); } else {
      draft = draft.copy(step: step + 1); error = null; notifyListeners();
    }
  }

  void submitMaster() {
    if (!_draftEditable || !draft.complete) { fail('Проверьте документ, работы и портфолио.'); return; }
    draft = draft.copy(status: MasterStatus.review); goto(Screen.masterStatus);
  }

  void showMasterChanges() {
    if (!adapter.isDemo || draft.status != MasterStatus.review) return;
    draft = draft.copy(status: MasterStatus.changes, step: 2);
    goto(Screen.masterStatus);
  }

  bool get mayTakeMasterJob => authenticated && draft.status == MasterStatus.approved;

  void startOrder(WorkKind kind) {
    if (job != null && !job!.isFinal) { openOrder(); return; }
    job = Job(kind: kind, feeBasisPoints: futureFeeBasisPoints);
    goto(Screen.estimate);
  }

  void chooseSlot(String value) { slot = value; notifyListeners(); }

  void updateJob(Job Function(Job) operation, {Screen? next}) {
    final current = job;
    if (current == null) { fail('Сначала выберите услугу.'); return; }
    try {
      job = operation(current);
      error = null;
      if (next != null) { goto(next); } else { notifyListeners(); }
    } on RuleException catch (e) { fail(e.message); }
  }

  void requestSamplePayout() {
    if (!adapter.isDemo) { fail('Демонстрационные выплаты отключены.'); return; }
    // The fictional case uses an already vetted contractor. The signed-in user
    // is still acting as the customer and does not gain contractor approval.
    updateJob((j) => adapter.requestPayout(j, approved: true));
  }

  void reset() {
    _history.clear();
    _challengeOpen = false; job = null; draft = const MasterDraft(); authenticated = false;
    slot = '18:30'; error = null; screen = Screen.home; targetRole = AccountRole.client;
    futureFeeBasisPoints = 1200; notifyListeners();
  }
}
