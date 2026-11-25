import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../config/m3_theme.dart';
import '../features/learning/application/learning_use_cases.dart';
import '../features/learning/application/vocabulary_assessment_use_cases.dart';
import '../features/learning/data/drift_vocabulary_assessment_repository.dart';
import '../features/learning/domain/vocabulary_assessment.dart';
import '../features/motivation/domain/streak_policy.dart';
import '../features/progress/domain/progress_models.dart';
import '../features/quest/domain/quest_models.dart';
import '../features/quest/domain/quest_progress_models.dart';
import '../navigation/app_routes.dart';
import '../runtime/app_dependencies.dart';
import '../runtime/field_feature.dart';
import '../runtime/registries/feature_registry.dart';
import '../widgets/adaptive_content_pane.dart';
import 'cefr_selection_screen.dart';
import 'review_desk_screen.dart';
import 'vocabulary_assessment_screen.dart';

class CampaignNode {
  const CampaignNode({
    required this.level,
    required this.title,
    required this.description,
    required this.icon,
  });

  final String level;
  final String title;
  final String description;
  final IconData icon;
}

typedef _JourneyProgress = ({
  String ownerId,
  int ownerEpoch,
  ProgressSnapshot? progress,
  ReviewDeskData? review,
  bool canStartRecall,
  VocabularyAssessmentUseCases? assessment,
  Set<AssessmentLevel>? earned,
});

class LearningWorldMapScreen extends StatefulWidget {
  const LearningWorldMapScreen({
    super.key,
    this.sampleDeck = false,
    this.onOpenMenu,
  });
  final VoidCallback? onOpenMenu;

  final bool sampleDeck;

  @override
  State<LearningWorldMapScreen> createState() => _LearningWorldMapScreenState();
}

class _LearningWorldMapScreenState extends State<LearningWorldMapScreen> {
  static const _chestPosition = 4;
  static const _trailAlignments = <double>[0, -.56, 0, .56, 0, -.56, 0];
  static const _nodes = [
    CampaignNode(
      level: 'A1',
      title: 'เกาะเริ่มต้น · ระดับ A1',
      description: 'คำศัพท์พื้นฐานชีวิตประจำวัน',
      icon: Icons.landscape,
    ),
    CampaignNode(
      level: 'A2',
      title: 'ป่าคำและวลี · ระดับ A2',
      description: 'ประโยคและการเดินทางทั่วไป',
      icon: Icons.forest,
    ),
    CampaignNode(
      level: 'B1',
      title: 'เมืองแห่งการสื่อสาร · ระดับ B1',
      description: 'การสื่อสารในงานและสังคม',
      icon: Icons.location_city,
    ),
    CampaignNode(
      level: 'B2',
      title: 'ศูนย์ความรู้ · ระดับ B2',
      description: 'คำศัพท์ระดับสูงและบทวิเคราะห์',
      icon: Icons.school,
    ),
    CampaignNode(
      level: 'C1',
      title: 'ปราสาทการออกเสียง · ระดับ C1',
      description: 'คำศัพท์เฉพาะทางและสำนวนลึกซึ้ง',
      icon: Icons.castle,
    ),
    CampaignNode(
      level: 'C2',
      title: 'หอคอยผู้เชี่ยวชาญ · ระดับ C2',
      description: 'ระดับความเชี่ยวชาญสูงสุด',
      icon: Icons.auto_awesome,
    ),
  ];

  AppDependencies? _scope;
  StreamSubscription<void>? _ownerWrites;
  Future<_JourneyProgress?>? _journey;
  Object? _activityRequest;
  bool get _openingActivity => _activityRequest != null;
  int _ownerEpoch = 0;
  ({Object token, String instanceId})? _claimRequest;
  bool _chestExpanded = false;

  void _clearOwnerRequests() {
    _ownerEpoch++;
    _claimRequest = null;
    _activityRequest = null;
    _chestExpanded = false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindScope();
  }

  @override
  void didUpdateWidget(covariant LearningWorldMapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sampleDeck != widget.sampleDeck) _bindScope();
  }

  void _bindScope() {
    final next = widget.sampleDeck
        ? null
        : AppDependenciesScope.maybeOf(context);
    if (identical(_scope, next)) return;
    unawaited(_ownerWrites?.cancel());
    _scope?.progressUpdates?.removeListener(_refreshJourney);
    _scope = next;
    _clearOwnerRequests();
    next?.progressUpdates?.addListener(_refreshJourney);
    _ownerWrites = next?.watchLocalOwnerWrites()?.listen(
      (_) {
        _clearOwnerRequests();
        _refreshJourney();
      },
      onError: (Object _, StackTrace _) {
        _clearOwnerRequests();
        if (mounted) setState(() => _journey = null);
      },
    );
    _journey = _loadJourney();
  }

  @override
  void dispose() {
    unawaited(_ownerWrites?.cancel());
    _scope?.progressUpdates?.removeListener(_refreshJourney);
    super.dispose();
  }

  void _refreshJourney() {
    if (!mounted) return;
    setState(() {
      _journey = _loadJourney();
    });
  }

  Future<_JourneyProgress?>? _loadJourney() {
    final scope = _scope;
    if (scope == null || scope.database == null) return null;
    final learning = scope.learning;
    final canReview =
        ReviewDeskScreen.available(scope) &&
        learning != null &&
        learning.supportsReviewLadder &&
        scope.fieldFeatures.isVisible(FieldFeature.srs) &&
        scope.features.isVisible(Feature.srs);
    final result = _readJourney(
      scope,
      canReview ? learning : null,
      _ownerEpoch,
    );
    result.ignore();
    return result;
  }

  Future<_JourneyProgress?> _readJourney(
    AppDependencies scope,
    LearningUseCases? reviewLearning,
    int epoch,
  ) async {
    final ownerId = await scope.readActiveOwnerId();
    if (ownerId == null) return null;

    final review = await reviewLearning?.loadReviewDesk(
      expectedOwnerId: ownerId,
    );
    final progress = await scope.progress?.load();
    final database = scope.database;
    final assessment =
        database == null ||
            !scope.fieldFeatures.isVisible(FieldFeature.reading) ||
            !scope.fieldFeatures.isVisible(FieldFeature.vocabulary) ||
            !scope.features.isVisible(Feature.reading) ||
            !scope.features.isVisible(Feature.vocabulary)
        ? null
        : VocabularyAssessmentUseCases(
            repository: DriftVocabularyAssessmentRepository(
              database,
              scope.buildInfo,
            ),
            now: DateTime.now,
            createId: () => const Uuid().v4(),
          );
    Set<AssessmentLevel>? earned;
    try {
      earned = await assessment?.loadEarnedLevels(ownerId);
    } on Object {
      // Keep review and the manual CEFR deck available after an assessment read error.
    }
    if ((progress != null && progress.ownerId != ownerId) ||
        await scope.readActiveOwnerId() != ownerId) {
      return null;
    }
    return (
      ownerId: ownerId,
      ownerEpoch: epoch,
      progress: progress,
      review: review,
      canStartRecall:
          reviewLearning != null &&
          scope.fieldFeatures.isVisible(FieldFeature.quiz) &&
          scope.features.isVisible(Feature.quiz),
      assessment: assessment,
      earned: earned,
    );
  }

  Future<void> _openJourneyActivity(
    _JourneyProgress journey,
    AppPage<void> page,
  ) async {
    final scope = _scope;
    if (_openingActivity ||
        scope == null ||
        journey.ownerEpoch != _ownerEpoch) {
      return;
    }
    final loaded = _journey;
    final epoch = _ownerEpoch;
    final token = Object();
    setState(() => _activityRequest = token);
    try {
      final ownerId = await scope.readActiveOwnerId();
      if (!mounted ||
          ownerId != journey.ownerId ||
          epoch != _ownerEpoch ||
          !identical(scope, _scope) ||
          !identical(loaded, _journey) ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      await AppNavigator.pushPage<void>(context, page);
    } on Object {
      if (mounted &&
          epoch == _ownerEpoch &&
          ModalRoute.isCurrentOf(context) == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('เปิดกิจกรรมไม่สำเร็จ ลองอีกครั้ง')),
        );
      }
    } finally {
      if (mounted && identical(_activityRequest, token)) {
        setState(() {
          _activityRequest = null;
          _journey = _loadJourney();
        });
      }
    }
  }

  void _openReview(_JourneyProgress journey) {
    final learning = _scope?.learning;
    if (learning == null) return;
    unawaited(
      _openJourneyActivity(
        journey,
        AppPage<void>(
          name: 'learning/world-map/review',
          builder: (_) => ReviewDeskScreen(
            learning: learning,
            expectedOwnerId: journey.ownerId,
          ),
        ),
      ),
    );
  }

  void _openAssessment(_JourneyProgress journey) {
    final scope = _scope;
    final assessment = journey.assessment;
    if (scope == null || assessment == null) return;
    unawaited(
      _openJourneyActivity(
        journey,
        AppPage<void>(
          name: 'learning/world-map/assessment',
          builder: (_) => VocabularyAssessmentScreen(
            assessment: assessment,
            expectedOwnerId: journey.ownerId,
            ownerChanges: scope.watchLocalOwnerWrites(),
          ),
        ),
      ),
    );
  }

  Future<void> _claimMilestone(
    _JourneyProgress journey,
    QuestProgressCard card,
  ) async {
    final scope = _scope;
    final rewards = scope?.rewards;
    if (scope == null ||
        rewards == null ||
        _claimRequest != null ||
        journey.ownerEpoch != _ownerEpoch ||
        card.state != QuestProgressState.completedUnclaimed) {
      return;
    }
    final epoch = _ownerEpoch;
    final loaded = _journey;
    final token = Object();
    setState(() => _claimRequest = (instanceId: card.instanceId, token: token));
    bool current() =>
        identical(_claimRequest?.token, token) &&
        identical(scope, _scope) &&
        epoch == _ownerEpoch;
    try {
      final ownerId = await scope.readActiveOwnerId();
      if (!mounted ||
          !current() ||
          ownerId != journey.ownerId ||
          !identical(loaded, _journey) ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      await rewards.claimQuest(
        expectedOwnerId: journey.ownerId,
        instanceId: card.instanceId,
      );
    } on Object {
      if (mounted && current() && ModalRoute.isCurrentOf(context) == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('เปิดหีบไม่สำเร็จ ลองอีกครั้ง')),
        );
      }
    } finally {
      if (mounted && identical(_claimRequest?.token, token)) {
        setState(() {
          _claimRequest = null;
          _journey = _loadJourney();
        });
      }
    }
  }

  void _openLevel(CampaignNode node) {
    if (ModalRoute.isCurrentOf(context) != true) return;
    AppNavigator.pushPage<void>(
      context,
      AppPage<void>(
        name: 'learning/cefr',
        builder: (_) => CefrSelectionScreen(
          initialLevel: node.level,
          sampleDeck: widget.sampleDeck,
        ),
      ),
    );
  }

  void _browseSampleDeck() {
    if (ModalRoute.isCurrentOf(context) != true) return;
    AppNavigator.pushPage<void>(
      context,
      const AppPage<void>(
        name: 'learning/world-map/sample',
        builder: _sampleDeck,
      ),
    );
  }

  static Widget _sampleDeck(BuildContext _) =>
      const LearningWorldMapScreen(sampleDeck: true);

  int? _clearedStages(_JourneyProgress? journey) {
    final earned = journey?.earned;
    if (earned == null) return null;
    return AssessmentLevel.values.takeWhile(earned.contains).length;
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: M3Theme.appBarToolbarHeight(context),
        title: M3Theme.appBarTitle(
          context,
          widget.sampleDeck ? 'เลือกคำตามระดับ' : 'แผนที่หลักสูตร CEFR',
        ),
        centerTitle: true,
        actions: [
          if (widget.onOpenMenu case final open?) M3Theme.shellMenuButton(open),
        ],
      ),
      body: AdaptiveContentPane(
        child: SafeArea(
          child: FutureBuilder<_JourneyProgress?>(
            future: _journey,
            builder: (context, snapshot) {
              final loaded = snapshot.connectionState == ConnectionState.done;
              final data = snapshot.data;
              final journey = data?.ownerEpoch == _ownerEpoch ? data : null;
              final cleared = _clearedStages(journey);
              return ListView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                children: [
                  if (widget.sampleDeck) ...[
                    for (final node in _nodes) _sampleLevelCard(context, node),
                    OutlinedButton(
                      onPressed: () => Navigator.maybePop(context),
                      child: const Text('กลับไปเลือกบทเรียน'),
                    ),
                  ] else ...[
                    ExpansionTile(
                      key: const ValueKey('world-map-activities'),
                      leading: cleared == null
                          ? const Icon(Icons.map_outlined)
                          : Chip(
                              label: Text(
                                _nodes[cleared.clamp(0, _nodes.length - 1)]
                                    .level,
                              ),
                              backgroundColor: Theme.of(
                                context,
                              ).colorScheme.primaryContainer,
                              side: BorderSide.none,
                            ),
                      title: const Text('กิจกรรมถัดไป'),
                      subtitle: cleared == null
                          ? null
                          : Text('ผ่าน $cleared จาก ${_nodes.length} ด่าน'),
                      children: [
                        _nextStep(
                          context,
                          journey,
                          loading:
                              snapshot.connectionState ==
                              ConnectionState.waiting,
                          hasError: loaded && snapshot.hasError,
                        ),
                        TextButton(
                          onPressed: _browseSampleDeck,
                          child: const Text('เลือกคำตัวอย่างทุกระดับ'),
                        ),
                      ],
                    ),
                    for (var index = 0; index < _nodes.length; index++) ...[
                      if (index == _chestPosition)
                        _chestStop(context, journey, cleared),
                      _stageStop(context, index, journey, cleared),
                    ],
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _nextStep(
    BuildContext context,
    _JourneyProgress? journey, {
    required bool loading,
    required bool hasError,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final review = journey?.review;
    final dueCount = journey?.progress?.dueReviewCount;
    final cleared = _clearedStages(journey);
    final next = cleared ?? 0;
    final recommended = next < _nodes.length ? _nodes[next] : _nodes.last;
    final progress = journey?.progress;
    final pair = journey?.canStartRecall == true ? review?.pair : null;
    final latest = review?.latest;
    final highlightReview =
        review != null &&
        (pair != null || latest != null || (dueCount ?? 0) > 0);
    final primaryAssessment =
        !highlightReview &&
        journey?.assessment != null &&
        journey?.earned != null &&
        next < _nodes.length;
    final summary = switch ((pair, latest, highlightReview)) {
      (final ready?, _, _) =>
        'พร้อมฝึกนึกคำ ${ready.target.spelling} จากชุด ${ready.categoryName}',
      (_, final finished?, _) =>
        'จบรอบฝึกนึกคำล่าสุด: ${finished.pair.target.spelling}',
      (_, _, true) => 'มีคำที่พร้อมให้ทบทวน',
      _ => 'เลือกระดับที่ต้องการ หรือเริ่มจากคำในชีวิตประจำวัน',
    };
    return Card(
      color: colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: colors.onSurface),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'เส้นทางฝึกคำศัพท์',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (cleared != null) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (progress?.learningDays?.status ==
                        StreakFoldStatus.ready)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          child: Text(
                            'เรียนต่อเนื่อง ${progress!.streakDays} วัน',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: cleared / _nodes.length,
                  semanticsLabel: 'ด่านที่ผ่าน',
                  borderRadius: BorderRadius.circular(4),
                  minHeight: 5,
                ),
                const SizedBox(height: 4),
                Text(
                  'ตอบถูก 4 จาก 5 ข้อเพื่อผ่านด่าน · สะสมผลได้หลายรอบ',
                  style: theme.textTheme.bodySmall,
                ),
              ] else if (journey?.assessment != null)
                const Text('ยังอ่านผลเส้นทางไม่ได้ เลือกคำตัวอย่างได้ตามปกติ'),
              const SizedBox(height: 10),
              if (loading)
                const LinearProgressIndicator(
                  semanticsLabel: 'กำลังอ่านผลการฝึก',
                )
              else if (hasError) ...[
                Semantics(
                  liveRegion: true,
                  child: const Text(
                    'อ่านผลการฝึกไม่สำเร็จ ยังเลือกคำตามระดับได้',
                  ),
                ),
                TextButton(
                  onPressed: _refreshJourney,
                  child: const Text('ลองอ่านอีกครั้ง'),
                ),
              ] else ...[
                Text(summary),
                if (progress != null && review != null) ...[
                  const SizedBox(height: 4),
                  Text('คำที่ถึงกำหนด ${progress.dueReviewCount} คำ'),
                ],
              ],
              const SizedBox(height: 12),
              FilledButton(
                key: primaryAssessment
                    ? const ValueKey('world-map-assessment')
                    : null,
                onPressed: _openingActivity || loading
                    ? null
                    : highlightReview
                    ? () => _openReview(journey!)
                    : primaryAssessment
                    ? () => _openAssessment(journey!)
                    : () => _openLevel(recommended),
                child: Text(
                  highlightReview
                      ? 'เปิดศูนย์ทบทวน'
                      : primaryAssessment
                      ? 'ทำแบบทดสอบ 30 ข้อ'
                      : 'เริ่มที่ระดับ ${recommended.level}',
                ),
              ),
              if (!primaryAssessment &&
                  journey != null &&
                  journey.assessment != null)
                OutlinedButton(
                  key: const ValueKey('world-map-assessment'),
                  onPressed: _openingActivity
                      ? null
                      : () => _openAssessment(journey),
                  child: const Text('ทำแบบทดสอบ 30 ข้อ'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sampleLevelCard(BuildContext context, CampaignNode node) {
    final colors = Theme.of(context).colorScheme;
    final sample = CefrSelectionScreen.samples[node.level];
    return Card(
      color: colors.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: colors.secondaryContainer,
          child: Icon(node.icon, color: colors.onSecondaryContainer),
        ),
        title: Text(
          sample == null ? node.title : '${node.level} · ${sample.topic}',
        ),
        subtitle: Text(
          sample == null ? node.description : '${sample.word} · บัตรคำตัวอย่าง',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _openLevel(node),
      ),
    );
  }

  Widget _stageStop(
    BuildContext context,
    int index,
    _JourneyProgress? journey,
    int? cleared,
  ) {
    final node = _nodes[index];
    final colors = Theme.of(context).colorScheme;
    final locked = cleared != null && index > cleared;
    final completed = cleared != null && index < cleared;
    final active = cleared != null && index == cleared;
    final unverified = _scope?.database != null && cleared == null;
    final status = locked
        ? 'ล็อกอยู่ · ผ่านด่านก่อนหน้าก่อน'
        : completed
        ? 'ผ่านด่านนี้แล้ว'
        : active
        ? 'ด่านถัดไป · ทำแบบทดสอบ'
        : unverified
        ? 'ยังตรวจสอบสถานะด่านไม่ได้'
        : node.description;
    final (face, ink) = switch ((active, completed, locked || unverified)) {
      (true, _, _) => (colors.primary, colors.onPrimary),
      (_, true, _) => (colors.primary, colors.onPrimary),
      (_, _, true) => (colors.surfaceContainerHighest, colors.onSurfaceVariant),
      _ => (colors.secondaryContainer, colors.onSecondaryContainer),
    };
    final routeIndex = _routeIndex(index);
    return _trailStop(
      context,
      routeIndex,
      cleared,
      target: _TrailTarget(
        key: ValueKey('world-map-stage:${node.level}'),
        faceKey: ValueKey('world-map-face:${node.level}'),
        alignment: _trailAlignments[routeIndex],
        title: '${node.level} ${node.title.split(' · ').first}',
        status: status,
        face: face,
        ink: ink,
        spotlight: active,
        showStars: completed,
        showChevron: !locked && !unverified,
        onTap: unverified
            ? null
            : locked
            ? () => ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('ผ่านด่านก่อนหน้าเพื่อปลดล็อกด่านนี้'),
                ),
              )
            : active && journey != null
            ? () => _openAssessment(journey)
            : () => _openLevel(node),
        marker: SizedBox.square(
          dimension: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(
                '${index + 1}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (locked)
                PositionedDirectional(
                  top: 0,
                  end: 0,
                  child: Icon(Icons.lock_outline, size: 12, color: ink),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<QuestProgressCard>? _milestoneCards(_JourneyProgress? journey) {
    final scope = _scope;
    final enabled =
        scope != null &&
        scope.rewards != null &&
        scope.fieldFeatures.isVisible(FieldFeature.mastery) &&
        scope.features.isVisible(Feature.mastery) &&
        scope.features.isVisible(Feature.questV2);
    return enabled ? journey?.progress?.quests?.current : null;
  }

  Widget _chestStop(
    BuildContext context,
    _JourneyProgress? journey,
    int? cleared,
  ) {
    final cards = _milestoneCards(journey);
    final canClaim =
        cards?.any(
          (card) => card.state == QuestProgressState.completedUnclaimed,
        ) ??
        false;
    final hasClaimed =
        cards?.any((card) => card.state == QuestProgressState.claimed) ?? false;
    final colors = Theme.of(context).colorScheme;
    final (face, ink) = canClaim
        ? (colors.tertiary, colors.onTertiary)
        : (colors.tertiaryContainer, colors.onTertiaryContainer);
    return _trailStop(
      context,
      _chestPosition,
      cleared,
      target: _TrailTarget(
        key: const ValueKey('world-map-chest-node'),
        faceKey: const ValueKey('world-map-face:chest'),
        alignment: _trailAlignments[_chestPosition],
        chest: true,
        title: 'หีบรางวัลภารกิจ',
        status: canClaim
            ? 'มีรางวัลพร้อมรับ'
            : hasClaimed
            ? 'มีภารกิจที่รับรางวัลแล้ว'
            : 'ดูภารกิจและเงื่อนไขรับรางวัล',
        face: face,
        ink: ink,
        spotlight: canClaim,
        marker: Icon(
          hasClaimed && !canClaim ? Icons.redeem : Icons.card_giftcard,
          color: ink,
          size: 28,
        ),
        expanded: _chestExpanded,
        onTap: () => setState(() => _chestExpanded = !_chestExpanded),
      ),
      details: _chestExpanded ? _milestoneChest(context, journey, cards) : null,
    );
  }

  int _routeIndex(int stageIndex) =>
      stageIndex < _chestPosition ? stageIndex : stageIndex + 1;

  Widget _trailStop(
    BuildContext context,
    int routeIndex,
    int? cleared, {
    required Widget target,
    Widget? details,
  }) {
    final colors = Theme.of(context).colorScheme;
    final activePosition = cleared == null ? -1 : _routeIndex(cleared);
    return CustomPaint(
      key: ValueKey('world-map-segment:$routeIndex'),
      painter: _TrailPainter(
        alignment: _trailAlignments[routeIndex],
        previous: routeIndex > 0 ? _trailAlignments[routeIndex - 1] : null,
        next: routeIndex < _trailAlignments.length - 1
            ? _trailAlignments[routeIndex + 1]
            : null,
        incoming: routeIndex <= activePosition
            ? colors.primary
            : colors.outlineVariant,
        outgoing: routeIndex < activePosition
            ? colors.primary
            : colors.outlineVariant,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [target, ?details],
      ),
    );
  }

  Widget _milestoneChest(
    BuildContext context,
    _JourneyProgress? journey,
    List<QuestProgressCard>? cards,
  ) {
    return Card(
      key: const ValueKey('world-map-milestone'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ExcludeSemantics(
              child: Icon(Icons.inventory_2_outlined, size: 32),
            ),
            Semantics(
              header: true,
              child: Text(
                'หีบรางวัลภารกิจ',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (cards == null || cards.isEmpty) ...[
              const SizedBox(height: 8),
              const Text('ยังเปิดหีบไม่ได้ เพราะไม่มีภารกิจที่ยืนยันได้'),
            ] else
              for (final card in cards) ...[
                const SizedBox(height: 12),
                Text(switch (card.cadence) {
                  QuestType.daily => 'ภารกิจรายวัน',
                  QuestType.weekly => 'ภารกิจรายสัปดาห์',
                  _ => card.title,
                }, style: Theme.of(context).textTheme.titleSmall),
                if (card.civilLabel case final label?) Text(label),
                if (card.correctCount != null && card.targetCount != null)
                  Text(
                    'ตอบถูก ${card.correctCount} จาก ${card.targetCount} ข้อ',
                  ),
                if (card.state == QuestProgressState.completedUnclaimed &&
                    journey != null &&
                    card.xpAmount != null)
                  FilledButton(
                    key: ValueKey('world-map-claim:${card.instanceId}'),
                    onPressed: _claimRequest != null
                        ? null
                        : () => _claimMilestone(journey, card),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    child: Text(
                      _claimRequest?.instanceId == card.instanceId
                          ? 'กำลังเปิดหีบ'
                          : 'เปิดหีบ · รับ ${card.xpAmount} XP',
                    ),
                  )
                else
                  Text(
                    switch (card.state) {
                      QuestProgressState.claimed =>
                        'เปิดหีบแล้ว · ได้รับ ${card.xpAmount} XP',
                      QuestProgressState.active => 'ทำภารกิจให้ครบเพื่อเปิดหีบ',
                      QuestProgressState.expired => 'ภารกิจสิ้นสุดแล้ว',
                      _ => 'ยังยืนยันสิทธิ์เปิดหีบไม่ได้',
                    },
                    key: ValueKey('world-map-reward-state:${card.instanceId}'),
                  ),
              ],
          ],
        ),
      ),
    );
  }
}

const _trailTop = 6.0;
const _trailTargetSize = 48.0;
const _trailDepth = 5.0;
const _trailFaceRadius = (_trailTargetSize - _trailDepth) / 2;

class _TrailTarget extends StatefulWidget {
  const _TrailTarget({
    super.key,
    required this.faceKey,
    required this.alignment,
    required this.title,
    required this.status,
    required this.face,
    required this.ink,
    required this.marker,
    required this.onTap,
    this.spotlight = false,
    this.showChevron = false,
    this.showStars = false,
    this.chest = false,
    this.expanded,
  });

  final Key faceKey;
  final double alignment;
  final String title;
  final String status;
  final Color face;
  final Color ink;
  final Widget marker;
  final VoidCallback? onTap;
  final bool spotlight;
  final bool showChevron;
  final bool showStars;
  final bool chest;
  final bool? expanded;

  @override
  State<_TrailTarget> createState() => _TrailTargetState();
}

class _TrailTargetState extends State<_TrailTarget> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 90);
    final labelColor = widget.spotlight ? widget.ink : colors.onSurface;
    final labelBg = widget.spotlight ? widget.face : colors.surfaceContainerLow;
    return Semantics(
      container: true,
      button: true,
      enabled: widget.onTap != null,
      expanded: widget.expanded,
      label: '${widget.title} · ${widget.status}',
      onTap: widget.onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(20),
          onHighlightChanged: (value) => setState(() => _pressed = value),
          child: Padding(
            padding: const EdgeInsets.only(top: _trailTop, bottom: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment(widget.alignment, 0),
                  child: SizedBox(
                    key: widget.faceKey,
                    width: widget.chest
                        ? _trailTargetSize * 1.4
                        : _trailTargetSize,
                    height: _trailTargetSize,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          top: _trailDepth,
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: widget.chest
                                  ? BoxShape.rectangle
                                  : BoxShape.circle,
                              borderRadius: widget.chest
                                  ? BorderRadius.circular(16)
                                  : null,
                              color: Color.lerp(
                                widget.face,
                                colors.shadow,
                                .28,
                              ),
                            ),
                          ),
                        ),
                        AnimatedPositioned(
                          duration: duration,
                          top: _pressed ? _trailDepth : 0,
                          bottom: _pressed ? 0 : _trailDepth,
                          left: 0,
                          right: 0,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: widget.chest
                                  ? BoxShape.rectangle
                                  : BoxShape.circle,
                              borderRadius: widget.chest
                                  ? BorderRadius.circular(16)
                                  : null,
                              color: widget.face,
                            ),
                            child: Center(child: widget.marker),
                          ),
                        ),
                        if (widget.showStars)
                          const Positioned(
                            top: -8,
                            left: 0,
                            right: 0,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.star,
                                  size: 12,
                                  color: M3Theme.momentum,
                                ),
                                Icon(
                                  Icons.star,
                                  size: 14,
                                  color: M3Theme.momentum,
                                ),
                                Icon(
                                  Icons.star,
                                  size: 12,
                                  color: M3Theme.momentum,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Align(
                    alignment: Alignment(widget.alignment, 0),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 290),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: labelBg,
                          borderRadius: BorderRadius.circular(
                            widget.spotlight ? 14 : 10,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 1,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      widget.title,
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.labelLarge
                                          ?.copyWith(color: labelColor),
                                    ),
                                  ),
                                  if (widget.showChevron)
                                    Icon(
                                      Icons.chevron_right,
                                      size: 16,
                                      color: labelColor,
                                    ),
                                  if (widget.expanded case final expanded?)
                                    Icon(
                                      expanded
                                          ? Icons.expand_less
                                          : Icons.expand_more,
                                      size: 20,
                                      color: labelColor,
                                    ),
                                ],
                              ),
                              if (widget.chest && widget.expanded == true)
                                Text(
                                  widget.status,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: labelColor,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TrailPainter extends CustomPainter {
  const _TrailPainter({
    required this.alignment,
    required this.previous,
    required this.next,
    required this.incoming,
    required this.outgoing,
  });

  final double alignment;
  final double? previous;
  final double? next;
  final Color incoming;
  final Color outgoing;

  double _centerX(double width, double alignment) =>
      _trailTargetSize / 2 + (width - _trailTargetSize) * (alignment + 1) / 2;

  @override
  void paint(Canvas canvas, Size size) {
    const centerY = _trailTop + _trailFaceRadius;
    final centerX = _centerX(size.width, alignment);
    final paint = Paint()
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    if (previous case final factor?) {
      final edge = (centerX + _centerX(size.width, factor)) / 2;
      final path = Path()
        ..moveTo(edge, 0)
        ..cubicTo(
          edge,
          centerY * .54,
          centerX,
          centerY * .36,
          centerX,
          centerY,
        );
      canvas.drawPath(path, paint..color = incoming);
    }
    if (next case final factor?) {
      final edge = (centerX + _centerX(size.width, factor)) / 2;
      final remaining = size.height - centerY;
      final path = Path()
        ..moveTo(centerX, centerY)
        ..cubicTo(
          centerX,
          centerY + remaining * .45,
          edge,
          size.height - remaining * .30,
          edge,
          size.height,
        );
      canvas.drawPath(path, paint..color = outgoing);
    }
  }

  @override
  bool shouldRepaint(_TrailPainter oldDelegate) =>
      oldDelegate.alignment != alignment ||
      oldDelegate.previous != previous ||
      oldDelegate.next != next ||
      oldDelegate.incoming != incoming ||
      oldDelegate.outgoing != outgoing;
}
