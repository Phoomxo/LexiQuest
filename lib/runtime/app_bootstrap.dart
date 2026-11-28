import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;
import 'package:uuid/uuid.dart';
import 'package:timezone/data/latest_all.dart' as timezone_data;

import '../config/app_config.dart';
import '../data/local/app_database.dart';
import '../data/local/shared_preferences_account_deletion_journal.dart';
import '../features/feline/application/feline_care_use_cases.dart';
import '../features/feline/data/drift_feline_care_repository.dart';
import '../firebase_options.dart';
import '../features/account/application/account_use_cases.dart';
import '../features/account/data/firebase_account_gateway.dart';
import '../features/account/data/google_sign_in_credential_source.dart';
import '../features/account/domain/account_contracts.dart';
import '../features/account_deletion/application/account_deletion_use_cases.dart';
import '../features/account_deletion/domain/account_deletion_contracts.dart';
import '../features/account_deletion/data/drift_account_snapshot.dart';
import '../features/account_deletion/data/drift_full_account_exporter.dart';
import '../features/account_deletion/data/drift_local_account_deletion_gateway.dart';
import '../features/account_deletion/data/firebase_account_deletion_authentication.dart';
import '../features/account_deletion/data/http_privileged_account_deletion_gateway.dart';
import '../features/consent/application/research_consent_use_cases.dart';
import '../features/consent/data/drift_research_consent_repository.dart';
import '../features/device_model/application/device_model_use_cases.dart';
import '../features/device_model/application/model_download_manager.dart';
import '../features/device_model/data/drift_model_download_repository.dart';
import '../features/device_model/data/http_model_byte_source.dart';
import '../features/device_model/data/litert_image_classifier.dart';
import '../features/device_model/domain/model_manifest.dart';
import '../features/export/application/export_use_cases.dart';
import '../features/export/data/drift_export_reader.dart';
import '../features/export/data/file_selector_export_store.dart';
import '../features/gemini/application/gemini_tutor_use_cases.dart';
import '../features/gemini/data/gemini_rest_gateway.dart';
import '../features/gemini/data/secure_gemini_settings_store.dart';
import '../features/gemini/domain/gemini_contracts.dart';
import '../features/identity/data/drift_local_owner_repository.dart';
import '../features/identity/application/upgrade_guest_owner.dart';
import '../features/identity/data/drift_owner_upgrade_repository.dart';
import '../features/learning/application/learning_use_cases.dart';
import '../features/learning/data/drift_learning_repository.dart';
import '../features/learning/data/drift_associative_learning_adapter.dart';
import '../features/media_practice/application/image_preprocessor.dart';
import '../features/media_practice/data/plugin_device_permission_access.dart';
import '../features/media_practice/application/object_scanner_use_cases.dart';
import '../features/media_practice/application/speech_practice_use_cases.dart';
import '../features/media_practice/data/plugin_camera_gateway.dart';
import '../features/media_practice/data/plugin_speech_recognition_gateway.dart';
import '../features/progress/application/progress_use_cases.dart';
import '../features/motivation/application/streak_use_cases.dart';
import '../features/motivation/data/drift_streak_repository.dart';
import '../features/progress/data/drift_progress_queries.dart';
import '../features/quest/data/drift_quest_repository.dart';
import '../features/quest/data/drift_quest_progress_reader.dart';
import '../features/research/domain/research_operation_authorizer.dart';
import '../features/rewards/application/reward_use_cases.dart';
import '../features/rewards/data/drift_reward_repository.dart';
import '../features/sync/application/sync_backoff.dart';
import '../features/sync/application/sync_engine.dart';
import '../features/sync/application/sync_mutex.dart';
import '../features/sync/application/sync_trigger.dart';
import '../features/sync/data/drift_cloud_policy_cache.dart';
import '../features/sync/data/drift_sync_store.dart';
import '../features/sync/data/firestore_sync_gateway.dart';
import '../features/sync/domain/sync_gateway.dart';
import '../features/vocabulary/application/import_vocabulary.dart';
import '../features/vocabulary/application/vocabulary_use_cases.dart';
import '../features/vocabulary/data/file_selector_vocabulary_import_file_picker.dart';
import '../features/vocabulary/data/file_selector_source_practice_file_picker.dart';
import '../features/vocabulary/data/drift_vocabulary_import_repository.dart';
import '../features/vocabulary/data/drift_vocabulary_repository.dart';
import '../features/vocabulary/data/drift_local_content_report_repository.dart';
import '../features/motivation/data/drift_study_preferences_repository.dart';
import '../features/motivation/application/focus_use_cases.dart';
import '../features/motivation/data/drift_focus_repository.dart';
import '../features/motivation/domain/focus_models.dart';
import '../services/guest_session_service.dart';
import '../services/study_reminders.dart';
import 'app_build_info.dart';
import 'app_dependencies.dart';
import 'app_runtime_status.dart';
import 'field_feature_registry.dart';
import 'field_feature.dart';
import 'firebase_runtime.dart';
import 'registries/feature_registry.dart';
import 'supabase_client_config.dart';

typedef RuntimeInitializer = Future<void> Function();
typedef AppConfigLoader = AppConfig Function();
typedef AppDatabaseFactory = AppDatabase Function();
typedef SyncGatewayFactory = SyncGateway Function();
typedef AccountGatewayFactory = AccountGateway Function();
typedef AccountDeletionJournalFactory =
    Future<AccountDeletionJournal> Function();
typedef QuestAnswerCatalogFactory =
    Future<TrustedQuestAnswerCatalog> Function(AppDatabase database);

// Public client identifiers, not server credentials. The Supabase URL keeps a
// public default, but the publishable key must be supplied per build.
const _productionSupabaseUrl = String.fromEnvironment(
  'LEXIQUEST_SUPABASE_URL',
  defaultValue: 'https://anyiuoqnuimtjlbjhwuf.supabase.co',
);
const _productionSupabasePublishableKey = String.fromEnvironment(
  'LEXIQUEST_SUPABASE_PUBLISHABLE_KEY',
);
const _productionAppCheckDebug = bool.fromEnvironment(
  'LEXIQUEST_APP_CHECK_DEBUG',
  defaultValue: !kReleaseMode,
);
const _productionGoogleSignInEnabled = bool.fromEnvironment(
  'LEXIQUEST_GOOGLE_SIGN_IN_ENABLED',
  defaultValue: true,
);
const _accountDeletionEnabled = bool.fromEnvironment(
  'LEXIQUEST_ACCOUNT_DELETION_ENABLED',
);

/// Selects the Android App Check provider based on the `debugMode` flag.
///
/// Kept as a pure top-level function (no Firebase state) so the provider
/// selection can be unit-tested without initializing Firebase. In production
/// the flag comes from the `LEXIQUEST_APP_CHECK_DEBUG` dart-define (default
/// `!kReleaseMode`): debug builds use [AndroidDebugProvider], release builds
/// use [AndroidPlayIntegrityProvider].
AndroidAppCheckProvider resolveAndroidAppCheckProvider({
  required bool debugMode,
}) {
  return debugMode
      ? const AndroidDebugProvider()
      : const AndroidPlayIntegrityProvider();
}

bool _productionSupabaseInitialized = false;

Future<void> _initializeFirebaseProduction() async {
  if (useFirebaseEmulatorsForBuild) {
    await initializeFirebaseEmulators();
    return;
  }
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }
  await FirebaseAppCheck.instance.activate(
    providerAndroid: resolveAndroidAppCheckProvider(
      debugMode: _productionAppCheckDebug,
    ),
  );
}

Future<void> _initializeSupabaseProduction() async {
  if (_productionSupabaseInitialized) return;
  final publishableKey = requireSupabasePublishableKey(
    _productionSupabasePublishableKey,
  );
  await Supabase.initialize(
    url: _productionSupabaseUrl,
    publishableKey: publishableKey,
  );
  _productionSupabaseInitialized = true;
}

final class AppBootstrap {
  const AppBootstrap({
    required this.initializeFirebase,
    required this.initializeSupabase,
    required this.loadConfig,
    required this.guestSessionService,
    required this.createDatabase,
    this.bindGuestOwnership = false,
    this.syncGatewayFactory,
    this.accountGatewayFactory,
    this.cloudSyncEnabled = true,
    this.accountDeletionEnabled = false,
    this.accountDeletionJournalFactory,
    this.readGeminiSession,
    this.watchGeminiSessions,
    this.geminiSettingsStoreFactory,
    this.geminiGatewayFactory,
    this.researchAuthorizer = const DenyAllResearchOperationAuthorizer(),
    this.features = const BuildFeatureRegistry.fieldDefaults(),
    this.fieldFeatures = const BuildFieldFeatureRegistry.fieldDefaults(),
    this.questCatalogFactory,
    this.enableAndroidStudyReminders = false,
  });

  factory AppBootstrap.production({
    ResearchOperationAuthorizer researchAuthorizer =
        const DenyAllResearchOperationAuthorizer(),
  }) {
    return AppBootstrap(
      initializeFirebase: _initializeFirebaseProduction,
      initializeSupabase: _initializeSupabaseProduction,
      loadConfig: AppConfig.fromEnvironment,
      guestSessionService: FirebaseGuestSessionService.production(),
      createDatabase: AppDatabase.production,
      bindGuestOwnership: true,
      syncGatewayFactory: () => FirestoreSyncGateway(
        firestore: runtimeFirestore,
        auth: runtimeFirebaseAuth,
      ),
      accountGatewayFactory: () => FirebaseAccountGateway(
        runtimeFirebaseAuth,
        google: _productionGoogleSignInEnabled && !useFirebaseEmulatorsForBuild
            ? GoogleSignInCredentialSource.production()
            : null,
      ),
      cloudSyncEnabled: cloudSyncEnabledForBuild,
      accountDeletionEnabled: _accountDeletionEnabled,
      accountDeletionJournalFactory: () async =>
          SharedPreferencesAccountDeletionJournal(
            await SharedPreferences.getInstance(),
          ),
      readGeminiSession: () =>
          _geminiAuthSession(runtimeFirebaseAuth.currentUser),
      watchGeminiSessions: () =>
          runtimeFirebaseAuth.userChanges().map(_geminiAuthSession),
      researchAuthorizer: researchAuthorizer,
      enableAndroidStudyReminders: Platform.isAndroid,
    );
  }

  final RuntimeInitializer initializeFirebase;
  final RuntimeInitializer initializeSupabase;
  final AppConfigLoader loadConfig;
  final GuestSessionService guestSessionService;
  final AppDatabaseFactory createDatabase;
  final bool bindGuestOwnership;
  final SyncGatewayFactory? syncGatewayFactory;
  final AccountGatewayFactory? accountGatewayFactory;
  final bool cloudSyncEnabled;
  final bool accountDeletionEnabled;
  final AccountDeletionJournalFactory? accountDeletionJournalFactory;
  final AccountSession? Function()? readGeminiSession;
  final Stream<AccountSession?> Function()? watchGeminiSessions;
  final GeminiSettingsStore Function()? geminiSettingsStoreFactory;
  final GeminiGateway Function()? geminiGatewayFactory;
  final ResearchOperationAuthorizer researchAuthorizer;
  final FeatureRegistry features;
  final FieldFeatureRegistry fieldFeatures;
  final QuestAnswerCatalogFactory? questCatalogFactory;
  final bool enableAndroidStudyReminders;

  Future<AppDependencies> initialize() async {
    final database = createDatabase();
    await database.customSelect('SELECT 1').getSingle();
    final idGenerator = const Uuid();
    final localOwners = DriftLocalOwnerRepository(
      database,
      generateId: idGenerator.v4,
      nowUtc: () => DateTime.now().toUtc(),
    );
    await localOwners.getOrCreateActiveOwner();
    final ownerUpgrades = DriftOwnerUpgradeRepository(
      database,
      nowUtc: () => DateTime.now().toUtc(),
      generateConflictId: idGenerator.v4,
      generateOwnerId: idGenerator.v4,
    );
    final upgradeGuestOwner = UpgradeGuestOwner(ownerUpgrades);
    final config = _loadConfig();
    const exportStore = FileSelectorExportStore();
    final geminiHttpClient = http.Client();
    final geminiStore =
        geminiSettingsStoreFactory?.call() ??
        SecureGeminiSettingsStore.production();
    var firebase = await _availability(initializeFirebase);
    final createAccountGateway = accountGatewayFactory;
    AccountUseCases? account;
    AccountDeletionUseCases? accountDeletion;
    if (firebase == RuntimeAvailability.ready && createAccountGateway != null) {
      try {
        final candidate = AccountUseCases(
          gateway: createAccountGateway(),
          owners: localOwners,
          upgradeGuestOwner: upgradeGuestOwner,
        );
        final journal = await accountDeletionJournalFactory?.call();
        final deletion = _configureAccountDeletion(
          config: config,
          account: candidate,
          database: database,
          owners: localOwners,
          exportStore: exportStore,
          geminiStore: geminiStore,
          client: geminiHttpClient,
          journal: journal,
        );
        await _recoverDeletedSession(candidate, localOwners, journal, deletion);
        await _checkRestoredDeletionGuest(candidate, localOwners);
        await candidate.reconcileLocalOwner();
        account = candidate;
        accountDeletion = deletion;
      } catch (_) {
        firebase = RuntimeAvailability.unavailable;
      }
    }
    final supabase = await _availability(initializeSupabase);
    final reminderDatabase = enableAndroidStudyReminders
        ? (await database.customSelect('PRAGMA database_list').get())
              .where((row) => row.read<String>('name') == 'main')
              .singleOrNull
              ?.read<String>('file')
        : null;
    final reminders = reminderDatabase == null || reminderDatabase.isEmpty
        ? null
        : StudyReminders(
            databasePath: reminderDatabase,
            activeOwner: () async {
              final rows =
                  await (database.select(database.localOwners)
                        ..where((row) => row.isActive.equals(true))
                        ..limit(2))
                      .get();
              return rows.singleOrNull?.id;
            },
            requestPermission: () async {
              await Permission.notification.request();
            },
          );
    if (reminders != null) {
      unawaited(reminders.reconcile().catchError((Object _) {}));
    }
    final syncStore = DriftSyncStore(database);
    SyncEngine? syncEngine;
    SyncTrigger? syncTrigger;
    final createGateway = syncGatewayFactory;
    if (firebase == RuntimeAvailability.ready && createGateway != null) {
      final gateway = createGateway();
      final policy = CloudSyncPolicyProvider(
        buildEnabled: cloudSyncEnabled,
        cache: DriftCloudPolicyCache(database),
        gateway: gateway,
        nowUtc: () => DateTime.now().toUtc(),
      );
      syncEngine = SyncEngine(
        owners: localOwners,
        store: syncStore,
        gateway: gateway,
        policyProvider: policy.call,
        mutex: SyncMutex(),
        backoff: const SyncBackoff(),
        nowUtc: () => DateTime.now().toUtc(),
        generateLeaseToken: idGenerator.v4,
      );
      syncTrigger = SyncTrigger(syncEngine.run);
    }
    final progressUpdates = ValueNotifier<int>(0);
    var disposed = false;
    void notifyProgress() {
      if (!disposed) {
        progressUpdates.value++;
      }
    }

    void notifyLocalMutation() {
      if (disposed) {
        return;
      }
      notifyProgress();
      final trigger = syncTrigger;
      if (trigger != null) {
        unawaited(trigger.request(SyncTriggerReason.localMutation));
      }
    }

    final exposedGuestSession = bindGuestOwnership
        ? OwnerBindingGuestSessionService(
            delegate: guestSessionService,
            localOwners: localOwners,
            upgradeGuestOwner: upgradeGuestOwner,
            onOwnerBound: () {
              final trigger = syncTrigger;
              if (trigger != null) {
                unawaited(trigger.request(SyncTriggerReason.accountBinding));
              }
            },
          )
        : guestSessionService;
    final vocabulary = VocabularyUseCases(
      owners: localOwners,
      vocabulary: DriftVocabularyRepository(database),
      generateId: idGenerator.v4,
      nowUtc: () => DateTime.now().toUtc(),
      onLocalMutation: notifyLocalMutation,
    );
    final vocabularyImporter = ImportVocabulary(
      owners: localOwners,
      repository: DriftVocabularyImportRepository(database),
      generateId: idGenerator.v4,
      nowUtc: () => DateTime.now().toUtc(),
      onLocalMutation: notifyLocalMutation,
    );
    try {
      timezone_data.initializeTimeZones();
    } on Object {
      // Original-answer capture records missing calendar authority independently.
    }
    bool masteryVisible() =>
        features.isVisible(Feature.mastery) &&
        fieldFeatures.isVisible(FieldFeature.mastery);
    bool questVisible() =>
        features.isVisible(Feature.questV2) && masteryVisible();
    final streakRepository = DriftStreakRepository(
      database,
      calendarVisible: masteryVisible,
    );
    final streak = StreakUseCases(
      repository: streakRepository,
      owners: localOwners,
      nowUtc: () => DateTime.now().toUtc(),
      onSettled: notifyProgress,
    );
    final focus = FocusUseCases(
      repository: DriftFocusRepository(database, calendar: streakRepository),
      owners: localOwners,
      clock: MonotonicFocusClock(continuityId: idGenerator.v4()),
      generateId: idGenerator.v4,
      onChanged: notifyProgress,
    );
    TrustedQuestAnswerCatalog? answerCatalog;
    if (questVisible()) {
      try {
        answerCatalog =
            await (questCatalogFactory?.call(database) ??
                DriftQuestRepository(database).installAnswerCatalog());
      } on Object {
        // Catalog failure cannot prevent ordinary local practice.
      }
    }
    final learning = LearningUseCases(
      owners: localOwners,
      repository: DriftLearningRepository(
        database,
        questCatalog: answerCatalog,
        questVisible: questVisible,
      ),
      generateId: idGenerator.v4,
      nowUtc: () => DateTime.now().toUtc(),
      buildInfo: const AppBuildInfo.fromEnvironment(),
      onLocalMutation: notifyLocalMutation,
      onAnswerCommitted: streak.afterAnswerCommitted,
    );
    final progress = ProgressUseCases(
      owners: localOwners,
      queries: DriftProgressQueries(
        database,
        streakRepository: streakRepository,
        questReader: questVisible()
            ? DriftQuestProgressReader(database, catalog: answerCatalog)
            : null,
        questVisible: questVisible,
      ),
      nowUtc: () => DateTime.now().toUtc(),
    );
    final researchConsent = ResearchConsentUseCases(
      owners: localOwners,
      repository: DriftResearchConsentRepository(database),
      nowUtc: () => DateTime.now().toUtc(),
    );
    final rewards = RewardUseCases(
      owners: localOwners,
      repository: DriftRewardRepository(
        database,
        questCatalog: answerCatalog,
        questVisible: questVisible,
        nowUtc: () => DateTime.now().toUtc(),
      ),
      generateId: idGenerator.v4,
      nowUtc: () => DateTime.now().toUtc(),
      onLocalMutation: notifyLocalMutation,
    );
    final exports = ExportUseCases(
      owners: localOwners,
      reader: DriftExportReader(database),
      store: exportStore,
      nowUtc: () => DateTime.now().toUtc(),
      loadThaiFont: () =>
          rootBundle.load('assets/fonts/NotoSansThai-Variable.ttf'),
      researchConsent: researchConsent,
      researchAuthorizer: researchAuthorizer,
    );
    final modelRepository = DriftModelDownloadRepository(database);
    final modelByteSource = HttpModelByteSource(http.Client());
    final modelDownloadManager = ModelDownloadManager(
      repository: modelRepository,
      source: modelByteSource,
      verifier: const LiteRtModelFileVerifier(),
      modelDirectory: () async {
        final support = await getApplicationSupportDirectory();
        return Directory('${support.path}${Platform.pathSeparator}models');
      },
      nowUtc: () => DateTime.now().toUtc(),
    );
    final deviceModels = DeviceModelUseCases(
      manifest: ModelManifest.fieldImageClassifier,
      repository: modelRepository,
      downloadManager: modelDownloadManager,
      openRuntime: ({required path, required manifest, required delegate}) =>
          LiteRtImageClassifier.open(
            path: path,
            manifest: manifest,
            delegate: delegate,
          ),
    );
    final objectScanner = ObjectScannerUseCases(
      camera: PluginCameraGateway(),
      deviceModels: deviceModels,
      vocabulary: vocabulary,
      preprocessor: const DartImagePreprocessor(),
    );
    final speechPractice = SpeechPracticeUseCases(
      PluginSpeechRecognitionGateway(),
    );
    final geminiOwnerQuery = database.select(database.localOwners)
      ..where((row) => row.isActive.equals(true));
    LocalOwner? geminiOwner = await geminiOwnerQuery.getSingleOrNull();
    final readSession = readGeminiSession ?? () => account?.currentSession;
    var geminiAuthTrusted = true;
    GeminiScope? scopeFor(LocalOwner? owner) {
      if (owner == null ||
          !geminiAuthTrusted ||
          firebase != RuntimeAvailability.ready) {
        return null;
      }
      try {
        final session = readSession();
        if (owner.firebaseUid != session?.uid) return null;
        return GeminiScope(
          ownerId: owner.id,
          firebaseUid: session?.uid,
          isAnonymous: session?.isAnonymous ?? true,
        );
      } on Object {
        return null;
      }
    }

    final geminiTutor = GeminiTutorUseCases(
      store: geminiStore,
      gateway:
          geminiGatewayFactory?.call() ??
          GeminiRestGateway(client: geminiHttpClient),
      loadProgress: progress.load,
      nowUtc: () => DateTime.now().toUtc(),
      readScope: () => scopeFor(geminiOwner),
      verifyScope: () async =>
          scopeFor(await geminiOwnerQuery.getSingleOrNull()),
    );
    final geminiOwnerSubscription = geminiOwnerQuery.watchSingleOrNull().listen(
      (owner) {
        final changed =
            owner?.id != geminiOwner?.id ||
            owner?.firebaseUid != geminiOwner?.firebaseUid;
        geminiOwner = owner;
        if (changed) geminiTutor.invalidateScope();
      },
      onError: (Object _) {
        geminiOwner = null;
        geminiTutor.invalidateScope();
      },
    );
    // Query snapshots can coalesce ABA transitions, so fence pending requests on writes.
    final geminiOwnerUpdatesSubscription = database
        .tableUpdates(TableUpdateQuery.onTable(database.localOwners))
        .listen(
          (_) {
            geminiTutor.invalidateScope();
            notifyProgress();
            if (reminders != null && !disposed) {
              reminders.invalidateScope();
              unawaited(reminders.reconcile().catchError((Object _) {}));
            }
          },
          onError: (Object _) {
            geminiOwner = null;
            geminiTutor.invalidateScope();
            reminders?.invalidateScope();
          },
        );
    StreamSubscription<AccountSession?>? geminiAuthSubscription;
    final watchSessions = watchGeminiSessions;
    if (firebase == RuntimeAvailability.ready && watchSessions != null) {
      AccountSession? observedSession;
      try {
        observedSession = readSession();
      } on Object {
        geminiAuthTrusted = false;
      }
      try {
        geminiAuthSubscription = watchSessions().listen(
          (session) {
            final changed =
                !geminiAuthTrusted ||
                session?.uid != observedSession?.uid ||
                session?.isAnonymous != observedSession?.isAnonymous;
            geminiAuthTrusted = true;
            observedSession = session;
            if (changed) geminiTutor.invalidateScope();
          },
          onError: (Object _) {
            geminiAuthTrusted = false;
            geminiTutor.invalidateScope();
          },
        );
      } on Object {
        geminiAuthTrusted = false;
        geminiTutor.invalidateScope();
      }
    }

    return AppDependencies(
      runtimeStatus: AppRuntimeStatus(
        localData: RuntimeAvailability.ready,
        firebase: firebase,
        supabase: supabase,
        backends: config == null
            ? RuntimeAvailability.unavailable
            : RuntimeAvailability.ready,
      ),
      config: config,
      cloudSyncEnabled: cloudSyncEnabled,
      guestSessionService: exposedGuestSession,
      buildInfo: const AppBuildInfo.fromEnvironment(),
      features: features,
      fieldFeatures: fieldFeatures,
      database: database,
      localOwners: localOwners,
      upgradeGuestOwner: upgradeGuestOwner,
      syncEngine: syncEngine,
      syncTrigger: syncTrigger,
      syncStatus: syncStore,
      learning: learning,
      streak: streak,
      progressUpdates: progressUpdates,
      associativeLearning: DriftAssociativeLearningAdapter(database),
      progress: progress,
      rewards: rewards,
      felineCare: FelineCareUseCases(
        repository: DriftFelineCareRepository(database),
        nowUtc: () => DateTime.now().toUtc(),
      ),
      exports: exports,
      saveAchievementCard: exportStore.saveAchievementCard,
      vocabulary: vocabulary,
      vocabularyImporter: vocabularyImporter,
      vocabularyImportFilePicker: FileSelectorVocabularyImportFilePicker().pick,
      sourcePracticeFilePicker: FileSelectorSourcePracticeFilePicker().pick,
      localContentReports: DriftLocalContentReportRepository(database),
      studyPreferences: DriftStudyPreferencesRepository(
        database,
        nowUtc: () => DateTime.now().toUtc(),
      ),
      focus: focus,
      studyReminders: reminders,
      deviceModels: deviceModels,
      account: account,
      accountDeletion: accountDeletion,
      researchConsent: researchConsent,
      geminiTutor: geminiTutor,
      objectScanner: objectScanner,
      devicePermissions: const PluginDevicePermissionAccess(),
      speechPractice: speechPractice,
      disposeResources: () async {
        disposed = true;
        reminders?.invalidateScope();
        progressUpdates.dispose();
        await geminiAuthSubscription?.cancel();
        await geminiOwnerUpdatesSubscription.cancel();
        await geminiOwnerSubscription.cancel();
        await geminiTutor.dispose();
        geminiHttpClient.close();
        await objectScanner.dispose();
        await speechPractice.dispose();
        await deviceModels.dispose();
        await focus.dispose();
        modelByteSource.close();
        await database.close();
      },
    );
  }

  Future<void> _recoverDeletedSession(
    AccountUseCases account,
    DriftLocalOwnerRepository owners,
    AccountDeletionJournal? journal,
    AccountDeletionUseCases? deletion,
  ) async {
    final entry = await journal?.load();
    if (entry == null) return;
    final receipt = entry.cloudReceipt;
    final owner = await owners.getOrCreateActiveOwner();
    final guestId = DriftLocalAccountDeletionGateway.replacementGuestOwnerId(
      receipt,
    );
    if (owner.id != receipt.ownerId &&
        owner.id != guestId &&
        account.currentSession?.uid != receipt.firebaseUid) {
      return;
    }

    // Older clients could bind the deleted UID to the replacement guest.
    await owners.clearActiveFirebaseBinding(
      ownerId: guestId,
      firebaseUid: receipt.firebaseUid,
    );
    if (deletion != null) {
      await deletion.resumePendingDeletion();
    } else {
      await account.clearDeletedSession(receipt.firebaseUid);
      if (entry.localReceipt == null) {
        throw const AccountDeletionException(
          AccountDeletionFailureCode.unavailable,
        );
      }
    }
  }

  Future<void> _checkRestoredDeletionGuest(
    AccountUseCases account,
    DriftLocalOwnerRepository owners,
  ) async {
    final session = account.currentSession;
    if (session == null) return;
    final owner = await owners.getOrCreateActiveOwner();
    if (!DriftLocalAccountDeletionGateway.isReplacementGuestOwnerId(owner.id) ||
        (owner.firebaseUid != null && owner.firebaseUid != session.uid)) {
      return;
    }

    // Completed journals were cleared by older builds even with a cached UID.
    try {
      await account.gateway.reload();
    } on AccountException catch (error) {
      if (error.code != AccountFailureCode.invalidCredential) rethrow;
      await account.clearDeletedSession(session.uid);
      await owners.clearActiveFirebaseBinding(
        ownerId: owner.id,
        firebaseUid: session.uid,
      );
    }
  }

  AccountDeletionUseCases? _configureAccountDeletion({
    required AppConfig? config,
    required AccountUseCases account,
    required AppDatabase database,
    required DriftLocalOwnerRepository owners,
    required FileSelectorExportStore exportStore,
    required GeminiSettingsStore geminiStore,
    required http.Client client,
    required AccountDeletionJournal? journal,
  }) {
    if (!accountDeletionEnabled ||
        config == null ||
        journal == null ||
        geminiStore is! SecureGeminiSettingsStore) {
      return null;
    }

    final FirebaseAuth auth;
    try {
      auth = runtimeFirebaseAuth;
    } on Object {
      return null;
    }
    final authentication = FirebaseAccountDeletionAuthentication(auth);
    DateTime nowUtc() => DateTime.now().toUtc();

    return AccountDeletionUseCases(
      enabled: true,
      owners: owners,
      currentSession: () => account.currentSession,
      clearSession: account.clearDeletedSession,
      exporter: DriftFullAccountExporter(
        owners: owners,
        snapshots: DriftAccountSnapshotBuilder(database, nowUtc: nowUtc),
        store: exportStore,
        nowUtc: nowUtc,
      ),
      reauthenticator: authentication,
      cloud: HttpPrivilegedAccountDeletionGateway(
        client: client,
        baseUri: config.aiApiBaseUri,
        idToken: authentication.readToken,
      ),
      local: DriftLocalAccountDeletionGateway(
        database,
        nowUtc: nowUtc,
        purgeOwnerSecret: ({required ownerId, required firebaseUid}) async {
          await geminiStore.delete(
            GeminiScope(
              ownerId: ownerId,
              firebaseUid: firebaseUid,
              isAnonymous: false,
            ),
          );
          await geminiStore.delete(
            GeminiScope(
              ownerId: ownerId,
              firebaseUid: firebaseUid,
              isAnonymous: true,
            ),
          );
          await geminiStore.delete(
            GeminiScope(ownerId: ownerId, firebaseUid: null, isAnonymous: true),
          );
        },
      ),
      journal: journal,
      nowUtc: nowUtc,
    );
  }

  Future<RuntimeAvailability> _availability(
    RuntimeInitializer initializer,
  ) async {
    try {
      await initializer();
      return RuntimeAvailability.ready;
    } catch (_) {
      return RuntimeAvailability.unavailable;
    }
  }

  AppConfig? _loadConfig() {
    try {
      return loadConfig();
    } catch (_) {
      return null;
    }
  }
}

AccountSession? _geminiAuthSession(User? user) => user == null
    ? null
    : AccountSession(
        uid: user.uid,
        email: null,
        isAnonymous: user.isAnonymous,
        emailVerified: false,
      );
