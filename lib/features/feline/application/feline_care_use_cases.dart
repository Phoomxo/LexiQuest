import '../domain/feline_care.dart';

final class FelineCareUseCases {
  const FelineCareUseCases({required this.repository, required this.nowUtc});

  final FelineCareRepository repository;
  final DateTime Function() nowUtc;

  Future<FelineCareProgress> load({required String expectedOwnerId}) =>
      repository.load(expectedOwnerId: expectedOwnerId, nowUtc: nowUtc());

  Future<FelineCareResult> recordCare({
    required String expectedOwnerId,
    required FelineCareActivity activity,
    required String operationId,
  }) => repository.recordCare(
    expectedOwnerId: expectedOwnerId,
    activity: activity,
    operationId: operationId,
    nowUtc: nowUtc(),
  );
}
