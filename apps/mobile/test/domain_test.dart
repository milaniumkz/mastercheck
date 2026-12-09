import 'package:flutter_test/flutter_test.dart';
import 'package:mastercheck_mobile/controller.dart';
import 'package:mastercheck_mobile/demo_adapter.dart';
import 'package:mastercheck_mobile/domain.dart';

void main() {
  const a = DemoAdapter();
  test('commission is fixed and payout waits for express acceptance and approval', () {
    const j = Job();
    expect(j.platformFee, 480000);
    expect(j.contractorShare, 3520000);
    expect(() => a.accept(j), throwsA(isA<RuleException>()));
    final paid = a.pay(j);
    expect(paid.payment, PaymentStatus.platformReceived);
    expect(() => a.pay(paid), throwsA(isA<RuleException>()));
    final accepted = a.accept(a.submit(paid));
    expect(accepted.payout, PayoutStatus.available);
    expect(() => a.requestPayout(accepted, approved: false), throwsA(isA<RuleException>()));
    final requested = a.requestPayout(accepted, approved: true);
    expect(requested.payout, PayoutStatus.review);
    expect(() => a.requestPayout(requested, approved: true), throwsA(isA<RuleException>()));
  });
  test('inspection and dispute block payment release; refund remains separate', () {
    final submitted = a.submit(a.pay(const Job()));
    final booked = a.book(submitted, '18:30');
    expect(() => a.accept(booked), throwsA(isA<RuleException>()));
    final disputed = a.reportIssue(a.inspect(booked));
    expect(() => a.accept(disputed), throwsA(isA<RuleException>()));
    expect(() => a.requestRefund(disputed), throwsA(isA<RuleException>()));
    final pending = a.requestRefund(a.showRefusal(disputed));
    final done = a.confirmRefund(pending);
    expect(done.payment, PaymentStatus.refunded);
    expect(done.payout, PayoutStatus.unavailable);
    expect(done.inspection, InspectionStatus.defect);
    expect(() => a.confirmRefund(done), throwsA(isA<RuleException>()));
  });
  test('client signs in, starts master draft, validates three sections, cannot accept work', () {
    final c = FrontController();
    c.beginRole(AccountRole.client);
    c.sendCode('+7 700 000 00 00');
    c.verifyCode('1111');
    expect(c.authenticated, isFalse);
    c.verifyCode('2468');
    expect(c.screen, Screen.home);
    c.beginRole(AccountRole.master);
    expect(c.screen, Screen.master);
    c.nextStep();
    expect(c.error, isNotNull);
    c.setProof(Proof.passport);
    c.nextStep();
    c.toggleWork(WorkKind.assembly);
    c.nextStep();
    c.setExample(0);
    c.nextStep();
    expect(c.screen, Screen.review);
    c.submitMaster();
    expect(c.screen, Screen.masterStatus);
    expect(c.draft.status, MasterStatus.review);
    expect(c.mayTakeMasterJob, isFalse);
    final snapshot = c.draft.toDemoSnapshot();
    expect(snapshot.keys, unorderedEquals(['proof','works','example','photo','step','status']));
    expect(MasterDraft.fromDemoSnapshot(snapshot).complete, isTrue);
    c.showMasterChanges();
    expect(c.draft.status, MasterStatus.changes);
    expect(c.mayTakeMasterJob, isFalse);
    c.dispose();
  });
}
