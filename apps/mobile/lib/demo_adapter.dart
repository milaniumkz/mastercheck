import 'domain.dart';

/// In-memory state-machine demo only. No SDKs, URLs, HTTP, real OTP or funds.
final class DemoAdapter implements FrontAdapter {
  const DemoAdapter();
  @override
  bool get isDemo => true;

  @override
  bool beginCode(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    return digits.length == 11 && digits.startsWith('7');
  }

  @override
  bool verifyCode(String code) => code == '2468';

  void _require(bool condition, String message) {
    if (!condition) throw RuleException(message);
  }

  @override
  Job pay(Job j) {
    _require(j.status == JobStatus.estimate && j.payment == PaymentStatus.unpaid,
        'Этот заказ уже оплачен или закрыт.');
    return j.copy(status: JobStatus.paid, payment: PaymentStatus.platformReceived);
  }

  @override
  Job submit(Job j) {
    _require(j.status == JobStatus.paid && j.payment == PaymentStatus.platformReceived,
        'Сдать неоплаченный заказ нельзя.');
    return j.copy(status: JobStatus.submitted);
  }

  @override
  Job book(Job j, String time) {
    _require(j.status == JobStatus.submitted && j.inspection == InspectionStatus.none && !j.hasIssue,
        'Вызов проверки недоступен на этом этапе.');
    _require(['17:00', '18:30', '19:30'].contains(time), 'Выберите доступное окно.');
    return j.copy(inspection: InspectionStatus.booked, inspectionTime: time);
  }

  @override
  Job inspect(Job j) {
    _require(j.inspection == InspectionStatus.booked && j.status == JobStatus.submitted,
        'Сначала запишите выезд.');
    return j.copy(inspection: InspectionStatus.defect, hasIssue: true);
  }

  @override
  Job reportIssue(Job j) {
    _require(j.status == JobStatus.submitted && j.payment == PaymentStatus.platformReceived,
        'Этот заказ уже закрыт или спор уже открыт.');
    return j.copy(status: JobStatus.disputed, hasIssue: true, payout: PayoutStatus.unavailable);
  }

  @override
  Job showRefusal(Job j) {
    _require(j.status == JobStatus.disputed, 'Сначала зафиксируйте замечание.');
    return j.copy(masterRefused: true);
  }

  @override
  Job repair(Job j) {
    _require(j.status == JobStatus.disputed && !j.masterRefused, 'Этот спор нельзя закрыть исправлением.');
    return j.copy(
      status: JobStatus.submitted, hasIssue: false,
      inspection: j.inspection == InspectionStatus.defect ? InspectionStatus.corrected : j.inspection,
    );
  }

  @override
  Job accept(Job j) {
    _require(j.canAccept && j.inspection != InspectionStatus.booked,
        'Сначала дождитесь отчёта или разрешите замечание.');
    return j.copy(status: JobStatus.accepted, payout: PayoutStatus.available);
  }

  @override
  Job requestPayout(Job j, {required bool approved}) {
    _require(approved, 'Выплаты доступны только проверенным мастерам.');
    _require(j.status == JobStatus.accepted && j.payment == PaymentStatus.platformReceived &&
        j.payout == PayoutStatus.available && !j.hasIssue, 'Запрос выплаты недоступен.');
    return j.copy(payout: PayoutStatus.review);
  }

  @override
  Job requestRefund(Job j) {
    _require(j.status == JobStatus.disputed && j.masterRefused &&
        j.payment == PaymentStatus.platformReceived && j.payout == PayoutStatus.unavailable,
        'Возврат доступен после согласования отказа, до выплаты.');
    return j.copy(status: JobStatus.refundPending, payment: PaymentStatus.refundPending);
  }

  @override
  Job confirmRefund(Job j) {
    _require(j.status == JobStatus.refundPending && j.payment == PaymentStatus.refundPending,
        'Нет возврата, ожидающего подтверждения.');
    return j.copy(status: JobStatus.refunded, payment: PaymentStatus.refunded);
  }
}
