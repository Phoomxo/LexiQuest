import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'focus_planner_panel.dart';

import '../config/m3_theme.dart';
import '../widgets/backend_status_card.dart';
import '../features/motivation/domain/focus_models.dart';
import '../features/progress/domain/progress_models.dart';
import '../features/progress/application/progress_use_cases.dart';
import '../features/motivation/domain/streak_policy.dart';
import '../features/quest/domain/quest_models.dart';
import '../features/quest/domain/quest_progress_models.dart';
import '../features/rewards/domain/reward_models.dart';
import '../features/sync/application/sync_engine.dart';
import '../features/sync/application/sync_status.dart';
import '../features/sync/application/sync_trigger.dart';
import '../navigation/app_routes.dart';
import '../runtime/app_dependencies.dart';
import '../runtime/field_feature.dart';
import '../runtime/field_feature_registry.dart';
import '../runtime/registries/feature_registry.dart';
import '../widgets/adaptive_content_pane.dart';
import 'achievements_screen.dart';
import 'export_center_screen.dart';
import 'review_desk_screen.dart';
import 'shop_page.dart';
import 'weakness_clinic_screen.dart';
import 'quiz_screen.dart';
import 'score_screen.dart';
import 'setting_screen.dart';
import 'thesis_chart_screen.dart';

typedef ProgressLoader = Future<ProgressSnapshot> Function();

class MasteryDashboardScreen extends StatefulWidget {
  const MasteryDashboardScreen({
    super.key,
    this.loader,
    this.featureRegistry,
    this.onOpenMenu,
    this.isActive = true,
  });

  final ProgressLoader? loader;
  final FieldFeatureRegistry? featureRegistry;
  final VoidCallback? onOpenMenu;
  final bool isActive;

  @override
  State<MasteryDashboardScreen> createState() => _MasteryDashboardScreenState();
}

class _MasteryDashboardScreenState extends State<MasteryDashboardScreen> {
  Future<ProgressSnapshot>? _load;
  ProgressLoader? _loader;
  String? _openingSessionId;
  bool _openingHistoryActivity = false;
  AppDependencies? _historyScope;
  StreamSubscription<void>? _historyOwnerWrites;
  int _historyOwnerEpoch = 0;
  ValueListenable<int>? _progressUpdates;
  ({Object token, String instanceId, AppDependencies scope})? _claimRequest;
  ({Object token, AppDependencies scope})? _recoveryRequest;
  String? get _claimingInstanceId => _claimRequest?.instanceId;
  bool get _recoveringDays => _recoveryRequest != null;

  ProgressLoader? get _currentLoader =>
      widget.loader ?? AppDependenciesScope.maybeOf(context)?.progress?.load;

  FieldFeatureRegistry get _features =>
      widget.featureRegistry ??
      AppDependenciesScope.maybeOf(context)?.fieldFeatures ??
      const BuildFieldFeatureRegistry.allEnabled();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dependencies = AppDependenciesScope.maybeOf(context);
    if (!identical(_historyScope, dependencies)) {
      _historyScope = dependencies;
      _historyOwnerEpoch++;
      unawaited(_historyOwnerWrites?.cancel());
      _historyOwnerWrites = dependencies?.watchLocalOwnerWrites()?.listen(
        (_) => _onOwnerWrite(),
        onError: (Object _) => _onOwnerWrite(),
      );
    }
    if (_claimRequest != null &&
        !identical(_claimRequest!.scope, dependencies)) {
      _claimRequest = null;
    }
    if (_recoveryRequest != null &&
        !identical(_recoveryRequest!.scope, dependencies)) {
      _recoveryRequest = null;
    }
    final updates = dependencies?.progressUpdates;
    final changed = !identical(updates, _progressUpdates);
    if (changed) {
      _progressUpdates?.removeListener(_refresh);
      _progressUpdates = updates;
      updates?.addListener(_refresh);
    }
    if (_load == null || _currentLoader != _loader || changed) {
      _load = _loadProgress();
    }
  }

  @override
  void didUpdateWidget(MasteryDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loader != widget.loader ||
        (!oldWidget.isActive && widget.isActive)) {
      _load = _loadProgress();
    }
  }

  Future<ProgressSnapshot> _loadProgress() {
    final loader = _loader = _currentLoader;
    final next = loader == null
        ? Future<ProgressSnapshot>.error(
            StateError('progress dependency unavailable'),
          )
        : Future<ProgressSnapshot>.sync(loader);
    // Route teardown can delay FutureBuilder's subscription until the next frame.
    next.ignore();
    return next;
  }

  void _refresh() {
    if (!mounted) return;
    final next = _loadProgress();
    setState(() {
      _load = next;
    });
  }

  void _onOwnerWrite() {
    _historyOwnerEpoch++;
    _refresh();
  }

  @override
  void dispose() {
    unawaited(_historyOwnerWrites?.cancel());
    _progressUpdates?.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _claimQuest(
    ProgressSnapshot view,
    QuestProgressCard card,
  ) async {
    final scope = AppDependenciesScope.maybeOf(context);
    final rewards = scope?.rewards;
    final owner = view.ownerId;
    if (_claimRequest != null ||
        scope == null ||
        rewards == null ||
        owner == null) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final token = Object();
    setState(
      () => _claimRequest = (
        token: token,
        instanceId: card.instanceId,
        scope: scope,
      ),
    );
    bool current() =>
        mounted &&
        identical(_claimRequest?.token, token) &&
        identical(scope, AppDependenciesScope.maybeOf(context));
    try {
      await rewards.claimQuest(
        expectedOwnerId: owner,
        instanceId: card.instanceId,
      );
      if (!current()) return;
      _refresh();
    } catch (error) {
      if (!current()) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            error is RewardException &&
                    error.code == RewardFailureCode.ownerChanged
                ? 'เจ้าของข้อมูลเปลี่ยน กรุณาอ่านภารกิจของบัญชีปัจจุบันอีกครั้ง'
                : 'รับรางวัลยังไม่สำเร็จ กรุณาลองอีกครั้ง',
          ),
        ),
      );
      _refresh();
    } finally {
      if (current()) setState(() => _claimRequest = null);
    }
  }

  Future<void> _recoverDays(ProgressSnapshot view) async {
    final scope = AppDependenciesScope.maybeOf(context);
    final streak = scope?.streak;
    if (_recoveringDays ||
        scope == null ||
        streak == null ||
        view.ownerId == null) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final token = Object();
    setState(() => _recoveryRequest = (token: token, scope: scope));
    bool current() =>
        mounted &&
        identical(_recoveryRequest?.token, token) &&
        identical(scope, AppDependenciesScope.maybeOf(context));
    try {
      await streak.settle(expectedOwnerId: view.ownerId!);
      if (current()) _refresh();
    } catch (_) {
      if (current()) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('ยังยืนยันวันเรียนไม่ได้ กรุณาลองอีกครั้ง'),
          ),
        );
        _refresh();
      }
    } finally {
      if (current()) setState(() => _recoveryRequest = null);
    }
  }

  Future<void> _openSession(SessionHistoryEntry selected) async {
    if (_openingSessionId != null) return;
    final scope = AppDependenciesScope.maybeOf(context);
    final ownerEpoch = _historyOwnerEpoch;
    final progress = scope?.progress;
    final sessionId = selected.summary.id;
    setState(() => _openingSessionId = sessionId);
    try {
      if (progress == null) throw StateError('progress unavailable');
      final entry = await progress.loadSession(
        sessionId,
        expectedOwnerId: selected.ownerId,
      );
      if (!mounted ||
          ownerEpoch != _historyOwnerEpoch ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      if (entry == null ||
          !identical(scope, AppDependenciesScope.maybeOf(context))) {
        throw StateError('saved session unavailable');
      }
      final learning = scope?.learning;
      final features = _features;
      final canRepair =
          features.isVisible(FieldFeature.weakness) &&
          features.isVisible(FieldFeature.quiz);
      await AppNavigator.pushPage<void>(
        context,
        AppPage<void>(
          name: 'progress/session/$sessionId',
          builder: _historyBuilder(
            scope,
            ownerEpoch,
            (scoreContext) => ScoreScreen(
              correctAnswers: entry.summary.correctCount,
              wrongAnswers: entry.summary.wrongCount,
              score: entry.summary.score,
              sessionId: entry.summary.id,
              expectedOwnerId: entry.ownerId,
              categoryName: entry.categoryName,
              returnLabel: 'กลับไปดูประวัติ',
              showOriginalHistory: true,
              originalAnswers: entry.originalAnswers,
              originalRecallAnswers: entry.originalRecallAnswers,
              mistakes: entry.mistakes,
              onOpenReviewDesk: ReviewDeskScreen.available(scope)
                  ? (from) => _openHistoryDesk(from, scope!, entry, ownerEpoch)
                  : null,
              onPracticeMistakes:
                  !canRepair || learning == null || entry.mistakes.isEmpty
                  ? null
                  : () => _practiceHistoryMistakes(
                      scoreContext,
                      scope!,
                      entry,
                      ownerEpoch,
                    ),
            ),
          ),
        ),
      );
      if (mounted) _refresh();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('เปิดผลรอบเดิมไม่สำเร็จ กรุณาลองอีกครั้ง'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _openingSessionId = null);
    }
  }

  Future<void> _openHistoryDesk(
    BuildContext from,
    AppDependencies scope,
    SessionHistoryEntry entry,
    int ownerEpoch,
  ) async {
    if (_openingHistoryActivity || ownerEpoch != _historyOwnerEpoch) return;
    _openingHistoryActivity = true;
    try {
      final ownerId = await scope.readActiveOwnerId();
      if (!from.mounted ||
          ownerEpoch != _historyOwnerEpoch ||
          !identical(AppDependenciesScope.maybeOf(from), scope) ||
          ModalRoute.isCurrentOf(from) != true) {
        return;
      }
      if (ownerId != entry.ownerId) throw StateError('learning owner changed');
      await AppNavigator.pushPage<void>(
        from,
        AppPage<void>(
          name: 'progress/session/${entry.summary.id}/review',
          builder: _historyBuilder(
            scope,
            ownerEpoch,
            (_) => ReviewDeskScreen(
              learning: scope.learning!,
              expectedOwnerId: entry.ownerId,
              historyEntry: entry,
            ),
          ),
        ),
      );
    } catch (_) {
      if (from.mounted && ModalRoute.isCurrentOf(from) == true) {
        ScaffoldMessenger.of(from).showSnackBar(
          const SnackBar(content: Text('เปิดศูนย์ทบทวนจากผลเดิมไม่สำเร็จ')),
        );
      }
    } finally {
      _openingHistoryActivity = false;
    }
  }

  Future<void> _practiceHistoryMistakes(
    BuildContext scoreContext,
    AppDependencies scope,
    SessionHistoryEntry entry,
    int ownerEpoch,
  ) async {
    if (_openingHistoryActivity || ownerEpoch != _historyOwnerEpoch) return;
    _openingHistoryActivity = true;
    try {
      final features = _features;
      if (!features.isVisible(FieldFeature.weakness) ||
          !features.isVisible(FieldFeature.quiz)) {
        throw StateError('history repair unavailable');
      }
      final learning = scope.learning;
      if (learning == null) throw StateError('learning unavailable');
      final owner = await learning.owners.getOrCreateActiveOwner();
      if (!scoreContext.mounted ||
          ownerEpoch != _historyOwnerEpoch ||
          !identical(AppDependenciesScope.maybeOf(scoreContext), scope) ||
          ModalRoute.isCurrentOf(scoreContext) != true) {
        return;
      }
      if (owner.id != entry.ownerId) throw StateError('learning owner changed');
      await AppNavigator.pushPage<void>(
        scoreContext,
        AppPage<void>(
          name: 'progress/session/${entry.summary.id}/practice',
          builder: _historyBuilder(
            scope,
            ownerEpoch,
            (_) => QuizScreen(
              wordIds: entry.mistakes.map((word) => word.id).toList(),
              originParentId: entry.summary.id,
              expectedOwnerId: entry.ownerId,
              categoryName: entry.categoryName,
              returnLabel: 'กลับไปที่ผลการฝึก',
              learning: learning,
              featureRegistry: features,
            ),
          ),
        ),
      );
    } catch (_) {
      if (scoreContext.mounted) {
        ScaffoldMessenger.of(scoreContext).showSnackBar(
          const SnackBar(
            content: Text('เริ่มฝึกคำที่ผิดไม่สำเร็จ กรุณาลองอีกครั้ง'),
          ),
        );
      }
    } finally {
      _openingHistoryActivity = false;
    }
  }

  WidgetBuilder _historyBuilder(
    AppDependencies? scope,
    int ownerEpoch,
    WidgetBuilder buildPage,
  ) {
    bool? admitted;
    return (context) {
      // Mounted pages invalidate their own data and any activities they opened.
      admitted ??=
          mounted &&
          ownerEpoch == _historyOwnerEpoch &&
          identical(AppDependenciesScope.maybeOf(context), scope);
      if (admitted == true) return buildPage(context);
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('กรุณากลับไปเปิดผลการฝึกอีกครั้ง')),
      );
    };
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) {
    final features = _features;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: M3Theme.appBarToolbarHeight(context),
        title: M3Theme.appBarTitle(context, 'ภาพรวมการเรียน'),
        actions: widget.onOpenMenu == null
            ? null
            : [
                IconButton(
                  key: const ValueKey<String>('shell-drawer-button'),
                  tooltip: 'เปิดเมนูเพิ่มเติม',
                  onPressed: widget.onOpenMenu,
                  icon: const Icon(Icons.menu),
                ),
              ],
      ),
      body: SafeArea(
        top: false,
        child: AdaptiveContentPane(
          child: Column(
            children: [
              _ProgressActions(
                loader: widget.loader,
                features: features,
                onWeaknessReturn: _refresh,
              ),
              Expanded(
                child: FutureBuilder<ProgressSnapshot>(
                  future: _load,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: 'กำลังอ่านประวัติการเรียน',
                        ),
                      );
                    }
                    if (snapshot.hasError) {
                      return _DashboardMessage(
                        'ไม่สามารถอ่านประวัติการเรียนในเครื่องได้',
                        onRetry: _refresh,
                      );
                    }
                    if (!snapshot.hasData) {
                      return const Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: 'กำลังอ่านประวัติการเรียน',
                        ),
                      );
                    }
                    final progress = snapshot.data!;
                    if (progress.sampleSize == 0 &&
                        progress.recentSessions.isEmpty &&
                        progress.learningDays == null &&
                        progress.quests == null) {
                      return _DashboardMessage(
                        'ยังไม่มีคำตอบที่บันทึกไว้\nคำนวณจาก 0 คำตอบ',
                        extra: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _sampleChartButton(context),
                            if (AppDependenciesScope.maybeOf(context)?.progress
                                case final source?) ...[
                              _DatabaseHealthCard(
                                key: ValueKey((source, progress.ownerId)),
                                source: source,
                                ownerId: progress.ownerId,
                                vocabularyWordCount:
                                    progress.vocabularyWordCount,
                              ),
                              const SizedBox(height: 8),
                              const _PrivacySettingsButton(),
                              const BackendStatusCard(),
                            ],
                          ],
                        ),
                      );
                    }
                    return _DashboardBody(
                      progress,
                      onOpenSession: _openSession,
                      openingSessionId: _openingSessionId,
                      showMotivation:
                          features.isVisible(FieldFeature.mastery) &&
                          (AppDependenciesScope.maybeOf(
                                context,
                              )?.features.isVisible(Feature.mastery) ??
                              true),
                      showQuests:
                          AppDependenciesScope.maybeOf(
                            context,
                          )?.features.isVisible(Feature.questV2) ??
                          true,
                      onClaim:
                          AppDependenciesScope.maybeOf(context)?.rewards == null
                          ? null
                          : (card) => _claimQuest(progress, card),
                      claimingInstanceId: _claimingInstanceId,
                      onRecover:
                          AppDependenciesScope.maybeOf(context)?.streak == null
                          ? null
                          : () => _recoverDays(progress),
                      recoveringDays: _recoveringDays,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgressActions extends StatelessWidget {
  const _ProgressActions({
    required this.loader,
    required this.features,
    required this.onWeaknessReturn,
  });

  final ProgressLoader? loader;
  final FieldFeatureRegistry features;
  final VoidCallback onWeaknessReturn;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (features.isVisible(FieldFeature.weakness))
            OutlinedButton.icon(
              onPressed: () async {
                await _push(
                  context,
                  'progress/weakness',
                  WeaknessClinicScreen(
                    loader: loader,
                    featureRegistry: features,
                  ),
                );
                onWeaknessReturn();
              },
              icon: const Icon(Icons.healing_outlined),
              label: const Text('คำที่ควรฝึกเพิ่ม'),
            ),
          if (features.isVisible(FieldFeature.achievements))
            OutlinedButton.icon(
              onPressed: () => _push(
                context,
                'progress/achievements',
                AchievementsScreen(loader: loader),
              ),
              icon: const Icon(Icons.emoji_events_outlined),
              label: const Text('ความสำเร็จ'),
            ),
          if (features.isVisible(FieldFeature.mastery) &&
              AppDependenciesScope.maybeOf(context)?.focus != null)
            OutlinedButton.icon(
              onPressed: () => showFocusPlanner(context),
              icon: const Icon(Icons.timer_outlined),
              label: const Text('วางแผนการฝึก'),
            ),
          if (features.isVisible(FieldFeature.shop))
            OutlinedButton.icon(
              onPressed: () =>
                  _push(context, 'progress/theme-store', const ShopPage()),
              icon: const Icon(Icons.palette_outlined),
              label: const Text('ร้านค้ารางวัล'),
            ),
        ],
      ),
    );
  }

  Future<void> _push(
    BuildContext context,
    String name,
    Widget destination,
  ) async {
    await AppNavigator.pushPage<void>(
      context,
      AppPage<void>(name: name, builder: (_) => destination),
    );
  }
}

class _DashboardBody extends StatelessWidget {
  const _DashboardBody(
    this.progress, {
    required this.onOpenSession,
    required this.openingSessionId,
    required this.showMotivation,
    required this.showQuests,
    required this.onClaim,
    required this.claimingInstanceId,
    required this.onRecover,
    required this.recoveringDays,
  });

  final ProgressSnapshot progress;
  final ValueChanged<SessionHistoryEntry> onOpenSession;
  final String? openingSessionId;
  final bool showMotivation, showQuests, recoveringDays;
  final ValueChanged<QuestProgressCard>? onClaim;
  final String? claimingInstanceId;
  final VoidCallback? onRecover;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (AppDependenciesScope.maybeOf(context)?.progress
            case final source?) ...[
          if (progress.ownerId case final ownerId?)
            _RetentionCard(
              key: ObjectKey(progress),
              source: source,
              ownerId: ownerId,
            ),
          _DatabaseHealthCard(
            key: ValueKey((source, progress.ownerId)),
            source: source,
            ownerId: progress.ownerId,
            vocabularyWordCount: progress.vocabularyWordCount,
          ),
          const SizedBox(height: 8),
          const _PrivacySettingsButton(),
          const BackendStatusCard(),
        ],
        if (showMotivation && progress.learningDays != null)
          _LearningWeek(
            progress.learningDays!,
            onRecover: onRecover,
            recovering: recoveringDays,
          ),
        if (showMotivation && showQuests && progress.quests != null)
          _QuestBoard(
            progress.quests!,
            onClaim: onClaim,
            claimingInstanceId: claimingInstanceId,
          ),
        if (progress.sampleSize == 0)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('ยังไม่มีคำตอบที่บันทึกไว้\nคำนวณจาก 0 คำตอบ'),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _MetricCard(
              label: 'ความแม่นยำ',
              value: progress.accuracy == null
                  ? 'ยังไม่มีคำตอบ'
                  : '${(progress.accuracy! * 100).toStringAsFixed(0)}%',
            ),
            if (showMotivation)
              _MetricCard(
                label: 'เรียนต่อเนื่อง',
                value:
                    progress.learningDays != null &&
                        progress.learningDays!.status != StreakFoldStatus.ready
                    ? 'รอตรวจวันเรียน'
                    : '${progress.streakDays} วัน',
              ),
            _MetricCard(label: 'คะแนนประสบการณ์', value: '${progress.totalXp}'),
            _MetricCard(
              label: 'รอบที่เรียนจบ',
              value: '${progress.completedSessions}',
            ),
            _MetricCard(
              label: 'ถึงกำหนดทบทวน',
              value: '${progress.dueReviewCount}',
            ),
            _MetricCard(
              label: 'ระดับจากคะแนนประสบการณ์',
              value: '${progress.gameLevel}',
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          'ทักษะจากคำตอบที่บันทึกไว้',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        ...progress.skills.map((skill) => _SkillRow(skill)),
        const SizedBox(height: 12),
        Text(
          'คำนวณจาก ${progress.sampleSize} คำตอบที่บันทึกไว้',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 24),
        Text('ประวัติการฝึก', style: Theme.of(context).textTheme.titleLarge),
        if (progress.recentSessions.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('ยังไม่มีรอบฝึกที่จบแล้ว'),
          ),
        for (final entry in progress.recentSessions)
          ListTile(
            key: ValueKey('history-session:${entry.summary.id}'),
            title: Text(switch (entry.activityType) {
              'quiz' => 'เลือกความหมาย',
              'srsReview' => 'ทบทวนด้วยบัตรคำ',
              'dueMatching' => 'จับคู่คำที่ถึงเวลาทบทวน',
              'weaknessPractice' => 'ฝึกคำที่ผิด',
              'sourcePractice' => 'ฝึกจากเนื้อหา',
              'associativeReading' => 'อ่านและนึกคำ',
              'wordScramble' => 'เรียงตัวอักษร',
              'sentenceScramble' => 'เรียงประโยค',
              _ => 'รอบฝึก',
            }),
            subtitle: Text(
              '${entry.categoryName == null ? '' : '${entry.categoryName} · '}'
              'ถูก ${entry.summary.correctCount} จาก ${entry.summary.correctCount + entry.summary.wrongCount} ข้อ · '
              '${MaterialLocalizations.of(context).formatShortDate(entry.completedAtUtc.toLocal())} '
              '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(entry.completedAtUtc.toLocal()))}',
            ),
            trailing: openingSessionId == entry.summary.id
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(
                      semanticsLabel: 'กำลังเปิดผลรอบเดิม',
                    ),
                  )
                : Text('${entry.summary.score}%'),
            onTap: openingSessionId == null ? () => onOpenSession(entry) : null,
          ),
        if (showMotivation) _ActivityRings(progress: progress),
        _sampleChartButton(context),
      ],
    );
  }
}

class _ActivityRings extends StatefulWidget {
  const _ActivityRings({required this.progress});

  final ProgressSnapshot progress;

  @override
  State<_ActivityRings> createState() => _ActivityRingsState();
}

class _ActivityRingsState extends State<_ActivityRings> {
  AppDependencies? _scope;
  ProgressSnapshot? _loadedProgress;
  Future<FocusWeek>? _focusWeek;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reload();
  }

  @override
  void didUpdateWidget(covariant _ActivityRings oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reload();
  }

  void _reload() {
    final scope = AppDependenciesScope.maybeOf(context);
    final progress = widget.progress;
    if (identical(_scope, scope) && identical(_loadedProgress, progress)) {
      return;
    }
    _scope = scope;
    _loadedProgress = progress;
    _focusWeek = null;
    final ownerId = progress.ownerId;
    final monday = progress.learningDays?.days.firstOrNull?.day;
    final focus = scope?.focus;
    if (ownerId != null && monday != null && focus != null) {
      _focusWeek = focus.week(expectedOwnerId: ownerId, civilMonday: monday);
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.progress;
    final colors = Theme.of(context).colorScheme;
    final week = progress.learningDays;
    final streak = week?.status == StreakFoldStatus.ready
        ? week!.currentStreakDays
        : null;
    final accuracy = progress.accuracy;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<FocusWeek>(
          key: ObjectKey(_focusWeek),
          future: _focusWeek,
          builder: (context, snapshot) {
            final focus = snapshot.data;
            final focusTarget = focus?.sessions
                .where((session) => session.state == FocusState.completed)
                .fold(0, (target, session) => target + session.targetMs);
            final metrics = [
              (
                label: 'สัดส่วนคำตอบถูก',
                detail: accuracy == null
                    ? 'ยังไม่มีคำตอบ'
                    : '${progress.correctCount} จาก ${progress.sampleSize} คำตอบ',
                ratio: accuracy ?? 0.0,
                color: colors.primary,
              ),
              (
                label: 'เวลาโฟกัสในสัปดาห์นี้',
                detail: focus == null
                    ? (snapshot.connectionState == ConnectionState.waiting
                          ? 'กำลังอ่านเวลาเรียน'
                          : 'ไม่มีข้อมูลเวลาโฟกัส')
                    : '${focus.completedActiveMs ~/ 60000} จาก ${(focusTarget ?? 0) ~/ 60000} นาทีตามรอบที่จบ',
                ratio: focus == null || focusTarget == null || focusTarget == 0
                    ? 0.0
                    : focus.completedActiveMs / focusTarget,
                color: colors.secondary,
              ),
              (
                label: 'สถิติวันต่อเนื่อง',
                detail: streak == null
                    ? 'ยังไม่มีข้อมูลวันเรียน'
                    : '$streak วันต่อเนื่อง',
                ratio: (streak ?? 0) / DateTime.daysPerWeek,
                color: colors.tertiary,
              ),
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'กิจกรรมการเรียน',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 16),
                Center(
                  child: ExcludeSemantics(
                    child: SizedBox.square(
                      dimension: 128,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          for (final (index, metric) in metrics.indexed)
                            SizedBox.square(
                              dimension: 128.0 - index * 26,
                              child: CircularProgressIndicator(
                                value: metric.ratio.clamp(0.0, 1.0).toDouble(),
                                strokeWidth: 8,
                                strokeCap: StrokeCap.round,
                                color: metric.color,
                                backgroundColor: colors.surfaceContainerHighest,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                for (final metric in metrics)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('${metric.label} ${metric.detail}'),
                  ),
                if (progress.vocabularyByCefr.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text('จำนวนคำในคลังตามระดับ CEFR'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      for (final level in const [
                        'A1',
                        'A2',
                        'B1',
                        'B2',
                        'C1',
                        'C2',
                      ])
                        if (progress.vocabularyByCefr[level] case final count?)
                          Text('$level $count คำ'),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LearningWeek extends StatelessWidget {
  const _LearningWeek(
    this.view, {
    required this.onRecover,
    required this.recovering,
  });
  final StreakFoldResult view;
  final VoidCallback? onRecover;
  final bool recovering;

  @override
  Widget build(BuildContext context) {
    final ready = view.status == StreakFoldStatus.ready;
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'วันเรียนของสัปดาห์นี้',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          if (view.status != StreakFoldStatus.unavailable)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final day in view.days)
                  Semantics(
                    key: ValueKey(
                      'learning-day:${day.day.toIso8601String().substring(0, 10)}',
                    ),
                    label:
                        '${day.day.toIso8601String().substring(0, 10)} '
                        '${day.studied ? 'เรียนแล้ว' : 'ยังไม่ได้เรียน'}'
                        '${day.protected ? ' และใช้สิทธิ์รักษาวันเรียนแล้ว' : ''}',
                    excludeSemantics: true,
                    child: SizedBox(
                      width: MediaQuery.textScalerOf(
                        context,
                      ).scale(64).clamp(72, 144).toDouble(),
                      child: Card(
                        margin: EdgeInsets.zero,
                        color: day.studied
                            ? colors.primaryContainer
                            : day.protected
                            ? colors.secondaryContainer
                            : colors.surfaceContainerLow,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            children: [
                              Text(
                                const [
                                  'จ.',
                                  'อ.',
                                  'พ.',
                                  'พฤ.',
                                  'ศ.',
                                  'ส.',
                                  'อา.',
                                ][day.day.weekday - 1],
                              ),
                              Text('${day.day.day}/${day.day.month}'),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 4,
                                children: [
                                  Icon(
                                    day.studied
                                        ? Icons.check_circle_outline
                                        : Icons.radio_button_unchecked,
                                  ),
                                  if (day.protected)
                                    const Icon(Icons.shield_outlined),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          Text(
            ready
                ? 'สิทธิ์รักษาวันเรียนคงเหลือ ${view.state.freezeCount} ครั้ง'
                : view.status == StreakFoldStatus.pending
                ? 'วันเรียนยังประมวลผลไม่ครบ คำตอบของคุณบันทึกไว้แล้ว'
                : 'ยังยืนยันวันเรียนบางส่วนไม่ได้ คำตอบของคุณบันทึกไว้แล้ว',
          ),
          if (view.uncertainHistory)
            const Text('ประวัติบางส่วนมีเพียงวันที่ UTC หรือมาจากการรวมบัญชี'),
          if (!ready && onRecover != null)
            TextButton.icon(
              onPressed: recovering ? null : onRecover,
              icon: const Icon(Icons.refresh),
              label: Text(
                recovering ? 'กำลังกู้วันเรียน' : 'ลองกู้วันเรียนอีกครั้ง',
              ),
            ),
        ],
      ),
    );
  }
}

class _QuestBoard extends StatelessWidget {
  const _QuestBoard(
    this.summary, {
    required this.onClaim,
    required this.claimingInstanceId,
  });
  final QuestSummary summary;
  final ValueChanged<QuestProgressCard>? onClaim;
  final String? claimingInstanceId;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final card in summary.current)
          _QuestCard(
            card,
            onClaim: onClaim,
            claimingInstanceId: claimingInstanceId,
          ),
        for (final issue in summary.issues)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(switch (issue) {
              QuestProgressIssue.unavailableCatalog =>
                'ยังยืนยันเงื่อนไขภารกิจบางช่วงไม่ได้',
              QuestProgressIssue.unavailableCalendar =>
                'ยังอ่านปฏิทินภารกิจไม่ได้',
              QuestProgressIssue.pendingCalendar =>
                'ภารกิจบางช่วงกำลังรอข้อมูลปฏิทินเดิม',
              QuestProgressIssue.unavailableEvidence =>
                'คำตอบบางรายการยังใช้ยืนยันภารกิจไม่ได้',
            }),
          ),
        if (summary.history.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('ประวัติภารกิจ'),
            initiallyExpanded: summary.history.any(
              (card) => card.state == QuestProgressState.completedUnclaimed,
            ),
            children: [
              for (final card in summary.history)
                _QuestCard(
                  card,
                  onClaim: onClaim,
                  claimingInstanceId: claimingInstanceId,
                ),
            ],
          ),
        const Text('ประวัติรับรางวัลภารกิจเก็บในเครื่องนี้'),
      ],
    ),
  );
}

class _QuestCard extends StatelessWidget {
  const _QuestCard(
    this.card, {
    required this.onClaim,
    required this.claimingInstanceId,
  });
  final QuestProgressCard card;
  final ValueChanged<QuestProgressCard>? onClaim;
  final String? claimingInstanceId;

  @override
  Widget build(BuildContext context) {
    final claiming = claimingInstanceId == card.instanceId;
    final title = switch (card.cadence) {
      QuestType.daily => 'ภารกิจรายวัน',
      QuestType.weekly => 'ภารกิจรายสัปดาห์',
      _ => 'ภารกิจเดิม',
    };
    final status = switch (card.state) {
      QuestProgressState.active => 'กำลังทำภารกิจ',
      QuestProgressState.completedUnclaimed => 'ทำครบแล้ว พร้อมรับรางวัล',
      QuestProgressState.claimed => 'รับแล้ว',
      QuestProgressState.expired => 'จบช่วงภารกิจแล้ว',
      QuestProgressState.unavailable => 'ยังยืนยันภารกิจนี้ไม่ได้',
      QuestProgressState.conflict => 'ข้อมูลภารกิจช่วงนี้ไม่ตรงกัน',
      QuestProgressState.legacy =>
        'ประวัติจากข้อมูลเดิม ยังใช้รับรางวัลใหม่ไม่ได้',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            if (card.civilLabel != null) Text(card.civilLabel!),
            if (card.correctCount != null && card.targetCount != null) ...[
              Text('ตอบถูก ${card.correctCount} / ${card.targetCount} ข้อ'),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: (card.correctCount! / card.targetCount!)
                    .clamp(0, 1)
                    .toDouble(),
                semanticsLabel:
                    '$title ตอบถูก ${card.correctCount} จากเป้าหมาย ${card.targetCount} ข้อ',
              ),
            ],
            const SizedBox(height: 12),
            Text(status),
            if (card.xpAmount != null) Text('รางวัล ${card.xpAmount} XP'),
            if (card.state == QuestProgressState.completedUnclaimed)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: FilledButton(
                  key: ValueKey('quest-claim:${card.instanceId}'),
                  onPressed: onClaim == null || claimingInstanceId != null
                      ? null
                      : () => onClaim!(card),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  child: Text(
                    claiming ? 'กำลังรับรางวัล' : 'รับ ${card.xpAmount} XP',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Text(value, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(label, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

class _SkillRow extends StatelessWidget {
  const _SkillRow(this.skill);

  final SkillEvidence skill;

  @override
  Widget build(BuildContext context) {
    final accuracy = skill.accuracy;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(skill.label)),
                const SizedBox(width: 8),
                if (accuracy == null)
                  const Flexible(
                    child: Text('ยังไม่มีข้อมูล', textAlign: TextAlign.end),
                  )
                else
                  Text('${(accuracy * 100).toStringAsFixed(0)}%'),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: accuracy ?? 0,
              semanticsLabel: accuracy == null
                  ? '${skill.label} ยังไม่มีข้อมูลความแม่นยำ'
                  : '${skill.label} แม่นยำ ${(accuracy * 100).toStringAsFixed(0)} เปอร์เซ็นต์',
            ),
            const SizedBox(height: 6),
            Text('คำนวณจาก ${skill.sampleSize} คำตอบ'),
          ],
        ),
      ),
    );
  }
}

Widget _sampleChartButton(BuildContext context) => TextButton(
  onPressed: () => AppNavigator.pushPage<void>(
    context,
    AppPage<void>(
      name: 'research/sample-chart',
      builder: (_) =>
          const ThesisChartScreen(returnLabel: 'กลับไปที่ประวัติการฝึก'),
    ),
  ),
  child: const Text('ดูตัวอย่างกราฟ'),
);

class _RetentionCard extends StatefulWidget {
  const _RetentionCard({
    super.key,
    required this.source,
    required this.ownerId,
  });
  final ProgressUseCases source;
  final String ownerId;

  @override
  State<_RetentionCard> createState() => _RetentionCardState();
}

class _RetentionCardState extends State<_RetentionCard> {
  late final _curve = widget.source.loadRetentionProjection(widget.ownerId);

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: FutureBuilder<RetentionProjection>(
        future: _curve,
        builder: (context, snapshot) {
          final curve = snapshot.data;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'เส้นโค้งความจำจำลอง',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              if (curve == null || curve.wordCount == 0)
                Text(
                  snapshot.hasError
                      ? 'อ่านกำหนดทบทวนไม่สำเร็จ'
                      : curve == null
                      ? 'กำลังอ่านกำหนดทบทวน'
                      : 'ยังไม่มีคำที่ทบทวนสำหรับจำลอง',
                )
              else ...[
                Text(
                  'แบบจำลองจากช่วงทบทวนของ ${curve.wordCount} คำ หากไม่มีการทบทวนเพิ่ม',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Semantics(
                  label:
                      'แบบจำลอง วันนี้ ${(curve.samples.first * 100).round()} เปอร์เซ็นต์ ใน 30 วัน ${(curve.samples.last * 100).round()} เปอร์เซ็นต์',
                  child: SizedBox(
                    height: 68,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _RetentionPainter(curve.samples),
                    ),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text('วันนี้ ${(curve.samples.first * 100).round()}%'),
                      Text('30 วัน ${(curve.samples.last * 100).round()}%'),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    ),
  );
}

class _RetentionPainter extends CustomPainter {
  const _RetentionPainter(this.samples);
  final List<double> samples;

  @override
  void paint(Canvas canvas, Size size) {
    final baseline = size.height - 2;
    final line = Path();
    for (var i = 0; i < samples.length; i++) {
      final x = 2 + i * (size.width - 4) / (samples.length - 1);
      final y = baseline - samples[i] * (baseline - 2);
      if (i == 0) {
        line.moveTo(x, y);
      } else {
        line.lineTo(x, y);
      }
    }
    final fill = Path.from(line)
      ..lineTo(size.width - 2, baseline)
      ..lineTo(2, baseline)
      ..close();
    canvas.drawPath(
      fill,
      Paint()..color = M3Theme.mastery.withValues(alpha: .1),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = M3Theme.mastery
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_RetentionPainter oldDelegate) =>
      samples != oldDelegate.samples;
}

class _DatabaseHealthCard extends StatefulWidget {
  const _DatabaseHealthCard({
    super.key,
    required this.source,
    required this.ownerId,
    required this.vocabularyWordCount,
  });
  final ProgressUseCases source;
  final String? ownerId;
  final int vocabularyWordCount;

  @override
  State<_DatabaseHealthCard> createState() => _DatabaseHealthCardState();
}

class _PrivacySettingsButton extends StatelessWidget {
  const _PrivacySettingsButton();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton.icon(
      onPressed: () => AppNavigator.pushPage<void>(
        context,
        AppPage<void>(name: 'settings', builder: (_) => const SettingScreen()),
      ),
      icon: const Icon(Icons.settings_outlined),
      label: const Text('ไปยังหน้าตั้งค่าและความเป็นส่วนตัว'),
    ),
  );
}

class _DatabaseHealthCardState extends State<_DatabaseHealthCard> {
  late Future<LocalDatabaseHealth> _check = widget.source.readDatabaseHealth();
  AppDependencies? _scope;
  Stream<SyncStatusSnapshot?>? _status;
  bool _refreshing = false;
  String? _syncResult;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppDependenciesScope.maybeOf(context);
    if (identical(scope, _scope)) return;
    _scope = scope;
    _status = scope?.syncStatus?.watchCurrentOwnerSyncStatus();
    _syncResult = null;
    _refreshing = false;
  }

  Future<void> _refresh() async {
    final scope = _scope;
    final trigger = scope?.syncTrigger;
    setState(() {
      _refreshing = true;
      _syncResult = null;
    });
    String? message;
    if (trigger != null) {
      try {
        final result = await trigger.request(SyncTriggerReason.manualRetry);
        message = switch (result.status) {
          SyncRunStatus.completed =>
            'ซิงก์แล้ว · ส่ง ${result.pushed} รับ ${result.pulled} รายการ',
          SyncRunStatus.partialFailure =>
            'ซิงก์สำเร็จบางส่วน · พบ ${result.failures} ข้อผิดพลาด',
          SyncRunStatus.skippedCloudDisabled => 'ปิดการซิงก์ออนไลน์',
          SyncRunStatus.skippedUnauthenticated =>
            'เชื่อมบัญชีเพื่อซิงก์ออนไลน์',
          SyncRunStatus.alreadyRunning => 'กำลังซิงก์ออนไลน์',
        };
      } on Object {
        message = 'ซิงก์ออนไลน์ไม่สำเร็จ';
      }
    }
    if (!mounted || !identical(scope, _scope)) return;
    setState(() {
      _check = widget.source.readDatabaseHealth();
      _syncResult = message;
      _refreshing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final canExport =
        _scope?.fieldFeatures.isVisible(FieldFeature.export) == true;
    return FutureBuilder<LocalDatabaseHealth>(
      future: _check,
      builder: (context, snapshot) {
        final complete = snapshot.connectionState == ConnectionState.done;
        final health = complete ? snapshot.data : null;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'สุขภาพฐานข้อมูลในเครื่อง',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  !complete
                      ? 'กำลังตรวจสอบฐานข้อมูล'
                      : health == null
                      ? 'ตรวจสอบฐานข้อมูลไม่สำเร็จ'
                      : health.integrityOk
                      ? 'Integrity Check ผ่าน 100%'
                      : 'พบข้อผิดพลาดด้านความสมบูรณ์ของข้อมูล',
                ),
                if (health != null) ...[
                  Text(
                    'SQLite v${health.version} · ${health.tableCount} ตาราง',
                  ),
                  Text('ขนาดฐานข้อมูล · ${_databaseSize(health.sizeBytes)}'),
                ],
                Text('คำศัพท์ในเครื่อง ${widget.vocabularyWordCount} คำ'),
                const SizedBox(height: 8),
                StreamBuilder<SyncStatusSnapshot?>(
                  key: ObjectKey(_status),
                  stream: _status,
                  builder: (context, snapshot) {
                    final status = snapshot.data;
                    final label = switch (status) {
                      final status? when status.ownerId == widget.ownerId =>
                        'รอส่ง ${status.pending} · รอลองใหม่ ${status.retryWaiting} · '
                            'กำลังซิงก์ ${status.inFlight} · รอเชื่อมบัญชี ${status.blockedAuth} · '
                            'ต้องตรวจสอบ ${status.permanentFailure} รายการ',
                      _
                          when snapshot.connectionState ==
                              ConnectionState.waiting =>
                        'กำลังอ่านคิวซิงก์',
                      _ => 'ยังไม่มีสถานะคิวสำหรับบัญชีนี้',
                    };
                    return Text(
                      'Cloud Sync · $label',
                      key: const ValueKey('mastery-sync-queue'),
                    );
                  },
                ),
                if (_syncResult case final result?)
                  Semantics(liveRegion: true, child: Text(result)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (canExport)
                      OutlinedButton.icon(
                        onPressed: () => AppNavigator.pushPage<void>(
                          context,
                          AppPage<void>(
                            name: 'export/center',
                            builder: (_) => const ExportCenterScreen(),
                          ),
                        ),
                        icon: const Icon(Icons.file_download_outlined),
                        label: const Text('ส่งออก CSV'),
                      ),
                    FilledButton.icon(
                      key: const ValueKey('mastery-refresh-health'),
                      style: FilledButton.styleFrom(
                        backgroundColor: M3Theme.mastery,
                      ),
                      onPressed: complete && !_refreshing ? _refresh : null,
                      icon: const Icon(Icons.sync),
                      label: Text(
                        _refreshing ? 'กำลังซิงก์' : 'ซิงก์/ตรวจสุขภาพ',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _databaseSize(int bytes) => bytes >= 1024 * 1024
      ? '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB'
      : '${(bytes / 1024).toStringAsFixed(1)} KB';
}

class _DashboardMessage extends StatelessWidget {
  const _DashboardMessage(this.message, {this.onRetry, this.extra});

  final String message;
  final VoidCallback? onRetry;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(message, textAlign: TextAlign.center),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 8),
              OutlinedButton(onPressed: onRetry, child: const Text('ลองใหม่')),
            ],
            ?extra,
          ],
        ),
      ),
    );
  }
}
