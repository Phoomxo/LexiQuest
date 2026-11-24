enum FelineCareActivity { feed, brush }

final class FelineCareProgress {
  const FelineCareProgress({
    required this.careActions,
    required this.qualifyingReviewCoins,
    required this.asOfUtc,
    this.lastFedAtUtc,
    this.lastBrushedAtUtc,
  });

  static const careInterval = Duration(hours: 24);
  static const collarBondLevel = 2;
  static const collarReviewCoins = 3;
  static const _careActionsPerBondLevel = 3;

  final int careActions;
  final int qualifyingReviewCoins;
  final DateTime asOfUtc;
  final DateTime? lastFedAtUtc;
  final DateTime? lastBrushedAtUtc;

  int get bondLevel => 1 + careActions ~/ _careActionsPerBondLevel;

  double get collarBondProgress =>
      (careActions / (_careActionsPerBondLevel * (collarBondLevel - 1))).clamp(
        0.0,
        1.0,
      );

  bool get collarUnlocked =>
      bondLevel >= collarBondLevel &&
      qualifyingReviewCoins >= collarReviewCoins;

  DateTime? nextCareAtUtc(FelineCareActivity activity) => switch (activity) {
    FelineCareActivity.feed => lastFedAtUtc?.add(careInterval),
    FelineCareActivity.brush => lastBrushedAtUtc?.add(careInterval),
  };

  bool canCare(FelineCareActivity activity) {
    final next = nextCareAtUtc(activity);
    return next == null || !asOfUtc.isBefore(next);
  }
}

typedef FelineCareResult = ({FelineCareProgress progress, bool recorded});

abstract interface class FelineCareRepository {
  Future<FelineCareProgress> load({
    required String expectedOwnerId,
    required DateTime nowUtc,
  });

  Future<FelineCareResult> recordCare({
    required String expectedOwnerId,
    required FelineCareActivity activity,
    required String operationId,
    required DateTime nowUtc,
  });
}

final class FelineCareOwnerChanged implements Exception {
  const FelineCareOwnerChanged();
}
