enum OwnerUpgradeMode {
  anonymousBound,
  mergedExisting,
  alreadyBound,
  localGuestCreated,
}

final class OwnerUpgradeResult {
  const OwnerUpgradeResult({
    required this.targetOwnerId,
    required this.mode,
    required this.conflictCount,
  });

  final String targetOwnerId;
  final OwnerUpgradeMode mode;
  final int conflictCount;
}

abstract interface class OwnerUpgradeRepository {
  Future<OwnerUpgradeResult> upgrade({
    required String activeOwnerId,
    required String firebaseUid,
  });

  Future<OwnerUpgradeResult> createLocalGuestAfterLogout();

  Future<void> rollbackLocalGuestLogout({
    required String previousOwnerId,
    required String guestOwnerId,
  });
}

// Parents precede their dependents; local deletion reverses this order.
const Set<String> ownerUpgradeInventory = <String>{
  'research_consents',
  'vocabulary_categories',
  'vocabulary_words',
  'vocabulary_imports',
  'learning_sessions',
  'answer_attempts',
  'srs_states',
  'reading_progress_entries',
  'reading_events',
  'points_ledger_entries',
  'achievement_unlocks',
  'reward_transactions',
  'owned_reward_items',
  'equipped_reward_items',
  'outbox_operations',
  'sync_checkpoints',
  'sync_conflicts',
  'events_v2',
  'owner_calendar_epochs',
  // Phase 0 Week 10-11 — quest instances are owner-scoped.
  // quest_objective_progress is excluded: it has no owner_id column and
  // cascades automatically when quest_instances rows are re-owned.
  'quest_instances',
  'quest_claim_receipts',
  // Phase 1 D7.2 — streak state is owner-scoped.
  'streak_states',
  'learning_day_log',
  'streak_baselines',
  'streak_token_adjustments',
  // Phase 2 D8.3 — associative learning data is owner-scoped.
  'association_records',
  'associative_memory_states',
  'local_content_reports',
  'focus_sessions',
  'learning_preferences',
  'archived_v25_records',
  'feline_progress_events',
};
