import '../../identity/domain/local_owner_repository.dart';
import '../data/drift_progress_queries.dart';
import '../domain/progress_models.dart';

typedef ProgressUtcNow = DateTime Function();

final class ProgressUseCases {
  const ProgressUseCases({
    required this.owners,
    required this.queries,
    required this.nowUtc,
  });

  final LocalOwnerRepository owners;
  final DriftProgressQueries queries;
  final ProgressUtcNow nowUtc;

  Future<LocalDatabaseHealth> readDatabaseHealth() =>
      queries.readDatabaseHealth();

  Future<RetentionProjection> loadRetentionProjection(
    String expectedOwnerId,
  ) async {
    if ((await owners.getOrCreateActiveOwner()).id != expectedOwnerId) {
      throw StateError('progress owner changed');
    }
    final curve = await queries.readRetentionProjection(
      expectedOwnerId,
      nowUtc(),
    );
    if ((await owners.getOrCreateActiveOwner()).id != expectedOwnerId) {
      throw StateError('progress owner changed');
    }
    return curve;
  }

  Future<ProgressSnapshot> load() async {
    final owner = await owners.getOrCreateActiveOwner();
    final now = nowUtc();
    if (!now.isUtc) {
      throw ArgumentError.value(now, 'nowUtc', 'must be UTC');
    }
    final snapshot = await queries.load(ownerId: owner.id, nowUtc: now);
    final currentOwner = await owners.getOrCreateActiveOwner();
    if (currentOwner.id != owner.id) throw StateError('progress owner changed');
    return snapshot;
  }

  Future<SessionHistoryEntry?> loadSession(
    String sessionId, {
    String? expectedOwnerId,
  }) async {
    final owner = await owners.getOrCreateActiveOwner();
    if (expectedOwnerId != null && owner.id != expectedOwnerId) {
      throw StateError('progress owner changed');
    }
    final entry = await queries.loadSession(
      ownerId: owner.id,
      sessionId: sessionId,
    );
    final currentOwner = await owners.getOrCreateActiveOwner();
    if (currentOwner.id != owner.id) throw StateError('progress owner changed');
    return entry;
  }

  Future<SessionHistoryEntry?> loadLatestSessionForCategory(
    String categoryId,
  ) async {
    final owner = await owners.getOrCreateActiveOwner();
    final entry = await queries.loadLatestSessionForCategory(
      ownerId: owner.id,
      categoryId: categoryId,
    );
    final currentOwner = await owners.getOrCreateActiveOwner();
    if (currentOwner.id != owner.id) throw StateError('progress owner changed');
    return entry;
  }
}
