enum AccountRole { client, master }
enum MasterStatus { draft, review, changes, approved }
enum Proof { digital, passport }
enum WorkKind { assembly, cleaning, doors, shelves }
enum JobStatus { estimate, paid, submitted, accepted, disputed, refundPending, refunded }
enum PaymentStatus { unpaid, platformReceived, refundPending, refunded }
enum PayoutStatus { unavailable, available, review }
enum InspectionStatus { none, booked, defect, corrected }

extension ServiceName on WorkKind {
  String get title => switch (this) {
    WorkKind.assembly => 'Сборка мебели',
    WorkKind.cleaning => 'Уборка после ремонта',
    WorkKind.doors => 'Регулировка дверей',
    WorkKind.shelves => 'Монтаж полок',
  };
  String get example => switch (this) {
    WorkKind.assembly => 'Шкафы, столы, комоды',
    WorkKind.cleaning => 'Полы, стёкла, строительная пыль',
    WorkKind.doors => 'Дверцы, петли, зазоры',
    WorkKind.shelves => 'Кронштейны и полки',
  };
}

class RuleException implements Exception {
  const RuleException(this.message);
  final String message;
}

class MasterDraft {
  const MasterDraft({
    this.proof, this.works = const [], this.example, this.photo = false,
    this.status = MasterStatus.draft, this.step = 0,
  });
  final Proof? proof;
  final List<WorkKind> works;
  final int? example;
  final bool photo;
  final MasterStatus status;
  final int step;
  bool get complete => proof != null && works.isNotEmpty &&
      example != null && example! >= 0 && example! < 3;
  MasterDraft copy({
    Proof? proof, List<WorkKind>? works, int? example, bool? photo,
    MasterStatus? status, int? step,
  }) => MasterDraft(
    proof: proof ?? this.proof, works: List<WorkKind>.unmodifiable(works ?? this.works),
    example: example ?? this.example, photo: photo ?? this.photo,
    status: status ?? this.status, step: (step ?? this.step).clamp(0, 2).toInt(),
  );
  // Only synthetic choices are serialized. Do not add phone, OTP or real ID data.
  Map<String, Object?> toDemoSnapshot() => {
    'proof': proof?.index, 'works': works.map((v) => v.index).toList(),
    'example': example, 'photo': photo, 'step': step,
    'status': status == MasterStatus.approved ? MasterStatus.draft.index : status.index,
  };
  factory MasterDraft.fromDemoSnapshot(Map<String, dynamic> data) {
    T? safe<T>(Object? raw, List<T> values) =>
      raw is int && raw >= 0 && raw < values.length ? values[raw] : null;
    final items = data['works'];
    final status = safe(data['status'], MasterStatus.values);
    final step = data['step'];
    final example = data['example'];
    return MasterDraft(
      proof: safe(data['proof'], Proof.values),
      works: items is List
          ? List<WorkKind>.unmodifiable(items.map((v) => safe(v, WorkKind.values)).whereType<WorkKind>().toSet())
          : const [],
      example: example is int && example >= 0 && example < 3 ? example : null,
      photo: data['photo'] == true,
      step: step is int ? step.clamp(0, 2).toInt() : 0,
      status: status == MasterStatus.review || status == MasterStatus.changes
          ? status! : MasterStatus.draft,
    );
  }
}

class Job {
  const Job({
    this.kind = WorkKind.assembly, this.status = JobStatus.estimate,
    this.payment = PaymentStatus.unpaid, this.payout = PayoutStatus.unavailable,
    this.inspection = InspectionStatus.none, this.inspectionTime,
    this.masterRefused = false, this.hasIssue = false,
    this.amount = 4000000, this.inspectionAmount = 800000,
    this.feeBasisPoints = 1200,
  });
  final WorkKind kind;
  final JobStatus status;
  final PaymentStatus payment;
  final PayoutStatus payout;
  final InspectionStatus inspection;
  final String? inspectionTime;
  final bool masterRefused;
  final bool hasIssue;
  // Amounts in minor units; example commission set at the estimate.
  final int amount;
  final int inspectionAmount;
  final int feeBasisPoints;
  int get platformFee => (amount * feeBasisPoints + 5000) ~/ 10000;
  int get contractorShare => amount - platformFee;
  bool get canAccept => status == JobStatus.submitted &&
      payment == PaymentStatus.platformReceived && !hasIssue;
  bool get isFinal => status == JobStatus.refunded ||
      status == JobStatus.refundPending || status == JobStatus.accepted;
  Job copy({
    JobStatus? status, PaymentStatus? payment, PayoutStatus? payout,
    InspectionStatus? inspection, String? inspectionTime,
    bool? masterRefused, bool? hasIssue,
  }) => Job(
    kind: kind, status: status ?? this.status, payment: payment ?? this.payment,
    payout: payout ?? this.payout, inspection: inspection ?? this.inspection,
    inspectionTime: inspectionTime ?? this.inspectionTime,
    masterRefused: masterRefused ?? this.masterRefused, hasIssue: hasIssue ?? this.hasIssue,
    amount: amount, inspectionAmount: inspectionAmount, feeBasisPoints: feeBasisPoints,
  );
}

abstract interface class FrontAdapter {
  bool get isDemo;
  bool beginCode(String phone);
  bool verifyCode(String code);
  Job pay(Job job);
  Job submit(Job job);
  Job book(Job job, String time);
  Job inspect(Job job);
  Job reportIssue(Job job);
  Job showRefusal(Job job);
  Job repair(Job job);
  Job accept(Job job);
  Job requestPayout(Job job, {required bool approved});
  Job requestRefund(Job job);
  Job confirmRefund(Job job);
}
