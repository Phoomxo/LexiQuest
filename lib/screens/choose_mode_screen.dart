import 'dart:async';

import 'package:flutter/material.dart';
import '../config/m3_theme.dart';
import '../features/feline/domain/feline_care.dart';
import '../features/learning/application/learning_use_cases.dart';
import '../features/learning/domain/learning_models.dart';
import '../features/progress/domain/progress_models.dart';
import '../features/vocabulary/domain/vocabulary_word.dart';
import '../runtime/app_dependencies.dart';
import '../runtime/field_feature.dart';
import '../runtime/field_feature_registry.dart';
import '../runtime/registries/feature_registry.dart';
import '../services/ai_reading_content_adapter.dart';
import '../widgets/adaptive_content_pane.dart';
import '../widgets/handwriting_scratchpad.dart';

import 'associative_reading_session_screen.dart';
import 'categories_page.dart';
import 'cefr_reading_menu_screen.dart';
import 'fill_in_the_blanks_screen.dart';
import 'focus_planner_panel.dart';
import 'listening_practice_menu_screen.dart';
import 'mastery_dashboard_screen.dart';
import 'object_scanner_screen.dart';
import 'quiz_screen.dart';
import 'sentence_scramble_screen.dart';
import 'select_category_for_quiz.dart';
import '../navigation/app_routes.dart';
import 'setting_screen.dart';
import 'shadowing_challenge_screen.dart';
import 'srs_flashcards_screen.dart';
import 'weakness_clinic_screen.dart';
import 'word_games_screen.dart';

class ChooseModeScreen extends StatefulWidget {
  const ChooseModeScreen({
    super.key,
    this.loader,
    this.learning,
    this.featureRegistry,
    this.onOpenMenu,
    this.onOpenLibrary,
    this.onOpenSanctuary,
    this.isActive = true,
  });

  final ProgressLoader? loader;
  final LearningUseCases? learning;
  final FieldFeatureRegistry? featureRegistry;
  final VoidCallback? onOpenMenu;
  final VoidCallback? onOpenLibrary;
  final VoidCallback? onOpenSanctuary;
  final bool isActive;

  @override
  State<ChooseModeScreen> createState() => _ChooseModeScreenState();
}

class _ChooseModeScreenState extends State<ChooseModeScreen> {
  Future<ProgressSnapshot>? _load;
  Future<FelineCareProgress?>? _felineStatus;
  ProgressLoader? _loader;
  AppDependencies? _scope;
  StreamSubscription<void>? _ownerWrites;
  bool _wasCurrent = false;
  bool _selectingCategory = false;

  ProgressLoader? get _currentLoader =>
      widget.loader ?? AppDependenciesScope.maybeOf(context)?.progress?.load;

  LearningUseCases? get _learning {
    final scope = AppDependenciesScope.maybeOf(context);
    return scope == null ? widget.learning : scope.learning;
  }

  FieldFeatureRegistry get _features =>
      widget.featureRegistry ??
      AppDependenciesScope.maybeOf(context)?.fieldFeatures ??
      const BuildFieldFeatureRegistry.allEnabled();

  bool get _wordPracticeVisible {
    final features = AppDependenciesScope.maybeOf(context)?.features;
    return _features.isVisible(FieldFeature.quiz) &&
        _features.isVisible(FieldFeature.vocabulary) &&
        (features?.isVisible(Feature.quiz) ?? true) &&
        (features?.isVisible(Feature.vocabulary) ?? true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isCurrent = ModalRoute.isCurrentOf(context) ?? true;
    final returned = widget.isActive && isCurrent && !_wasCurrent;
    _wasCurrent = isCurrent;
    final scope = AppDependenciesScope.maybeOf(context);
    final changedScope = !identical(scope, _scope);
    if (changedScope) {
      _scope = scope;
      unawaited(_ownerWrites?.cancel());
      _ownerWrites = scope?.watchLocalOwnerWrites()?.listen(
        (_) {
          if (identical(scope, _scope)) _refresh();
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!mounted || !identical(scope, _scope)) return;
          final failed = Future<ProgressSnapshot>.error(error, stackTrace);
          failed.ignore();
          setState(() => _load = failed);
        },
      );
    }
    if (returned ||
        changedScope ||
        _load == null ||
        _currentLoader != _loader) {
      _load = _loadProgress();
    }
  }

  @override
  void dispose() {
    unawaited(_ownerWrites?.cancel());
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ChooseModeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loader != widget.loader ||
        (widget.isActive && !oldWidget.isActive)) {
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
    next.ignore();
    final scope = _scope;
    final felineCare = scope?.felineCare;
    _felineStatus = widget.onOpenSanctuary == null || felineCare == null
        ? null
        : next.then((progress) async {
            final ownerId = progress.ownerId;
            if (!mounted || !identical(scope, _scope) || ownerId == null) {
              return null;
            }
            return felineCare.load(expectedOwnerId: ownerId);
          });
    _felineStatus?.ignore();
    return next;
  }

  void _refresh() {
    if (mounted) {
      final next = _loadProgress();
      setState(() {
        _load = next;
      });
    }
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) {
    final canMastery = _features.isVisible(FieldFeature.mastery);
    final dockNextAction =
        MediaQuery.sizeOf(context).width < 600 &&
        MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    return Scaffold(
      body: SafeArea(
        child: AdaptiveContentPane(
          maxWidth: 720,
          child: FutureBuilder<ProgressSnapshot>(
            future: _load,
            builder: (context, snapshot) {
              final progress = snapshot.connectionState == ConnectionState.done
                  ? snapshot.data
                  : null;
              final content = ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  _hero(context, progress, canMastery: canMastery),
                  const SizedBox(height: 12),
                  if (progress != null) ...[
                    _mileage(context, progress),
                    if (!dockNextAction) ...[
                      const SizedBox(height: 12),
                      _nextAction(context, progress),
                    ],
                  ] else if (snapshot.hasError) ...[
                    Semantics(
                      liveRegion: true,
                      child: const Text('โหลดคำแนะนำการฝึกไม่สำเร็จ'),
                    ),
                    TextButton.icon(
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh),
                      label: const Text('ลองอีกครั้ง'),
                    ),
                  ] else
                    const LinearProgressIndicator(
                      semanticsLabel: 'กำลังโหลดคำแนะนำการฝึก',
                    ),
                  const SizedBox(height: 12),
                  _quickActions(context),
                  const SizedBox(height: 16),
                  Text(
                    'ฝึกเพิ่มเติม',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  TextButton(
                    onPressed: () => _push(
                      context,
                      M3Theme.porcelainPage(
                        (context) => Scaffold(
                          appBar: AppBar(
                            toolbarHeight: M3Theme.appBarToolbarHeight(context),
                            title: M3Theme.appBarTitle(context, 'เลือกวิธีฝึก'),
                          ),
                          body: ListView(
                            padding: const EdgeInsets.all(16),
                            children: _activities(all: true),
                          ),
                        ),
                      ),
                    ),
                    child: const Text('ดูแบบฝึกทั้งหมด'),
                  ),
                  ..._activities(progress: progress),
                ],
              );
              if (!dockNextAction || progress == null) return content;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: content),
                  const Divider(height: 1, color: M3Theme.border),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: _nextAction(context, progress, labelOnly: true),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _hero(
    BuildContext context,
    ProgressSnapshot? progress, {
    required bool canMastery,
  }) {
    final scope = AppDependenciesScope.maybeOf(context);
    final title = Theme.of(context).textTheme.titleLarge;
    final body = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: const Color(0xFFE8EBFA));
    final stackHeroActions =
        MediaQuery.sizeOf(context).width < 360 &&
        MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    final brand = Text(
      'LEXIQUEST · DASHBOARD',
      style: body?.copyWith(fontWeight: FontWeight.w800, letterSpacing: .6),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: M3Theme.primary,
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [M3Theme.primary, Color(0xFF292D77)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flex(
              direction: stackHeroActions ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: stackHeroActions
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                if (stackHeroActions) brand else Expanded(child: brand),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (canMastery)
                      IconButton(
                        color: Colors.white,
                        tooltip: 'ภาพรวมการเรียน',
                        onPressed: () => _push(
                          context,
                          MasteryDashboardScreen(
                            loader: widget.loader,
                            featureRegistry: _features,
                          ),
                        ),
                        icon: const Icon(Icons.insights_outlined),
                      ),
                    IconButton(
                      color: Colors.white,
                      tooltip: 'ตั้งค่า',
                      onPressed: () => _push(context, const SettingScreen()),
                      icon: const Icon(Icons.settings_outlined),
                    ),
                    if (widget.onOpenMenu case final open?)
                      IconButton(
                        key: const ValueKey<String>('shell-drawer-button'),
                        color: Colors.white,
                        tooltip: 'เปิดเมนูเพิ่มเติม',
                        onPressed: open,
                        icon: const Icon(Icons.menu),
                      ),
                  ],
                ),
              ],
            ),
            Semantics(
              header: true,
              child: Text(
                progress == null
                    ? 'ฝึกภาษา'
                    : 'ฝึกภาษา · ระดับ ${progress.gameLevel}',
                style: title?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (progress != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _heroPill(
                    Icons.local_fire_department_outlined,
                    'สตรีค ${progress.streakDays} วันต่อเนื่อง',
                    const Color(0xFFFFDF91),
                  ),
                  _heroPill(
                    Icons.track_changes,
                    'ฝึกจบ ${progress.completedSessions} รอบ',
                    const Color(0xFFB9F5DF),
                  ),
                ],
              ),
            ],
            if (scope?.focus != null || widget.onOpenSanctuary != null) ...[
              const SizedBox(height: 10),
              Material(
                color: Colors.white.withValues(alpha: .13),
                borderRadius: BorderRadius.circular(16),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  horizontalTitleGap: 8,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  leading: const CircleAvatar(
                    backgroundColor: M3Theme.surface,
                    child: Icon(Icons.pets, color: M3Theme.primary),
                  ),
                  title: const Text(
                    'น้องขาวมณี',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: FutureBuilder<FelineCareProgress?>(
                    key: ObjectKey(_felineStatus),
                    future: _felineStatus,
                    builder: (context, snapshot) => Text(
                      switch (snapshot.data) {
                        final care? => 'ความผูกพันระดับ ${care.bondLevel}',
                        _ when scope?.focus != null => 'จับเวลาและบันทึกรอบฝึก',
                        _ => 'ดูแลน้องในสวนแมวมงคล',
                      },
                      style: body,
                    ),
                  ),
                  trailing: scope?.focus == null
                      ? const Icon(Icons.chevron_right, color: Colors.white)
                      : IconButton(
                          tooltip: 'จับเวลาฝึก',
                          color: Colors.white,
                          onPressed: () => showFocusPlanner(context),
                          icon: const Icon(Icons.timer_outlined),
                        ),
                  onTap:
                      widget.onOpenSanctuary ??
                      (scope?.focus == null
                          ? null
                          : () => showFocusPlanner(context)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _heroPill(IconData icon, String label, Color color) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .16),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _mileage(BuildContext context, ProgressSnapshot progress) {
    final total = progress.vocabularyWordCount;
    final learned = progress.masteredWordCount;
    final ratio = total == 0 ? 0.0 : (learned / total).clamp(0.0, 1.0);
    return Card(
      key: const ValueKey('word-mileage'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'วงแหวนก้าวคำศัพท์ (Word Mileage)',
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final ring = SizedBox.square(
                  dimension: 96,
                  child: Stack(
                    fit: StackFit.expand,
                    alignment: Alignment.center,
                    children: [
                      CircularProgressIndicator(
                        value: ratio,
                        strokeWidth: 9,
                        backgroundColor: M3Theme.border,
                        color: M3Theme.primary,
                        semanticsLabel:
                            'คำที่เรียนรู้แล้ว $learned จาก $total คำ',
                      ),
                      Center(
                        child: Text(
                          '${(ratio * 100).round()}%',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                );
                final metrics = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (color, label) in [
                      (M3Theme.primary, 'คำในคลัง $total คำ'),
                      (M3Theme.mastery, 'จำได้แล้ว $learned คำ'),
                      (
                        M3Theme.momentumInk,
                        'รอทบทวน ${progress.dueReviewCount} คำ',
                      ),
                      (M3Theme.muted, 'คะแนนสะสม ${progress.totalXp} XP'),
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          '• $label',
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                );
                if (constraints.maxWidth <
                    MediaQuery.textScalerOf(context).scale(215)) {
                  return Column(
                    children: [ring, const SizedBox(height: 12), metrics],
                  );
                }
                return Row(
                  children: [
                    ring,
                    const SizedBox(width: 16),
                    Expanded(child: metrics),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _nextAction(
    BuildContext context,
    ProgressSnapshot progress, {
    bool labelOnly = false,
  }) {
    final canReview = _features.isVisible(FieldFeature.srs);
    final hasDue = canReview && progress.dueReviewCount > 0;
    final canLibrary = _features.isVisible(FieldFeature.vocabulary);
    final nextWord = progress.nextDueSpelling;
    final actionLabel = hasDue
        ? (nextWord == null
              ? 'ทบทวน ${progress.dueReviewCount} คำ'
              : 'ทบทวนคำนี้')
        : 'เลือกชุดคำศัพท์';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasDue || canLibrary)
          FilledButton(
            key: const ValueKey('learning-next-action'),
            style: FilledButton.styleFrom(
              backgroundColor: M3Theme.mastery,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 60),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            onPressed: hasDue
                ? () => _push(
                    context,
                    SrsFlashcardsScreen(
                      learning: _learning,
                      expectedOwnerId: progress.ownerId,
                    ),
                  )
                : _openLibrary,
            child: labelOnly
                ? Text(actionLabel, textAlign: TextAlign.center)
                : Row(
                    children: [
                      const Icon(Icons.bolt_outlined),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              hasDue
                                  ? 'ถึงเวลาทบทวน ${progress.dueReviewCount} คำ'
                                  : progress.vocabularyWordCount == 0
                                  ? 'เพิ่มคำศัพท์เพื่อเริ่มฝึก'
                                  : canReview
                                  ? 'ทบทวนครบแล้ว'
                                  : 'ฝึกจากคลังคำศัพท์',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (hasDue && progress.nextDueCategoryName != null)
                              Text('จากชุด ${progress.nextDueCategoryName}'),
                            if (hasDue && nextWord != null) Text(nextWord),
                            Text(actionLabel),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.arrow_forward, size: 18),
                    ],
                  ),
          )
        else
          Text(
            _features.isVisible(FieldFeature.reading)
                ? 'เลือกกิจกรรมอ่านด้านล่าง'
                : 'ยังไม่มีกิจกรรมที่เปิดใช้งานในหน้านี้',
          ),
      ],
    );
  }

  Widget _quickActions(BuildContext context) {
    final actions = [
      if (_features.isVisible(FieldFeature.objectScanner))
        (
          Icons.photo_camera_outlined,
          'สแกนวัตถุ AI',
          const ObjectScannerScreen(),
        ),
      if (_features.isVisible(FieldFeature.speechPractice))
        (Icons.mic_none, 'ฝึกออกเสียง', const ShadowingChallengeScreen()),
    ];
    if (actions.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = actions.length == 1 || constraints.maxWidth < 250
            ? constraints.maxWidth
            : (constraints.maxWidth - 8) / 2;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (icon, label, destination) in actions)
              SizedBox(
                width: width,
                child: Card(
                  margin: EdgeInsets.zero,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _push(context, destination),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: M3Theme.primary.withValues(
                              alpha: .08,
                            ),
                            child: Icon(icon, color: M3Theme.primary, size: 18),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            label,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  List<Widget> _activities({bool all = false, ProgressSnapshot? progress}) {
    final canQuiz = _features.isVisible(FieldFeature.quiz);
    final canReview = _features.isVisible(FieldFeature.srs);
    final canWeakness = _features.isVisible(FieldFeature.weakness);
    final canReading = _features.isVisible(FieldFeature.reading);
    final canViewProgress = _features.isVisible(FieldFeature.mastery);
    return [
      if (!all &&
          canQuiz &&
          _features.isVisible(FieldFeature.vocabulary) &&
          (progress?.vocabularyWordCount ?? 0) > 0 &&
          (progress?.dueReviewCount ?? 0) > 0)
        _LearningTile(
          icon: Icons.menu_book_outlined,
          title: 'ฝึกจากชุดคำ',
          subtitle: 'เลือกชุดคำศัพท์ของคุณแล้วเริ่มฝึก',
          onTap: _openLibrary,
        ),
      if (all && canQuiz) ...[
        _LearningTile(
          icon: Icons.quiz_outlined,
          title: 'ฝึกคำศัพท์',
          subtitle: 'ฝึกคำแปล แล้วดูคำที่ควรทบทวน',
          onTap: () => _push(
            context,
            QuizScreen(learning: _learning, featureRegistry: _features),
          ),
        ),
        _LearningTile(
          icon: Icons.category_outlined,
          title: 'ฝึกตามหมวดหมู่',
          subtitle: 'เลือกจากหมวดหมู่ที่บันทึกในเครื่อง',
          onTap: () => _openCategoryQuiz(context),
        ),
      ],
      if (all && _wordPracticeVisible) ...[
        if (_learning?.supportsDurableQuiz == true)
          for (final (kind, title) in [
            (QuizPromptKind.clozeChoice, 'เติมคำในประโยคแบบเลือก'),
            (QuizPromptKind.clozeTyped, 'เติมคำในประโยคแบบพิมพ์'),
            (QuizPromptKind.sentenceScramble, 'เรียงประโยค'),
          ])
            _LearningTile(
              icon: Icons.edit_note_outlined,
              title: title,
              subtitle: 'ใช้คำจากชุดที่มีประโยคฝึก',
              onTap: () => _openCategoryQuiz(context, kind: kind),
            ),
        _LearningTile(
          icon: Icons.translate_outlined,
          title: 'เลือกคำอังกฤษจากความหมายไทย',
          subtitle: 'อ่านความหมาย แล้วเลือกคำจากชุดของคุณ',
          onTap: () =>
              _openCategoryQuiz(context, kind: QuizPromptKind.spellingChoice),
        ),
        _LearningTile(
          icon: Icons.description_outlined,
          title: 'อ่านนิยามแล้วหาคำ',
          subtitle: 'โจทย์นิยามภาษาอังกฤษสำหรับคำที่มีข้อมูลรองรับ',
          onTap: () =>
              _openCategoryQuiz(context, kind: QuizPromptKind.definitionChoice),
        ),
        _LearningTile(
          icon: Icons.draw_outlined,
          title: 'กระดานฝึกเขียน',
          subtitle: 'เลือกคำจากชุดของคุณ เขียนแล้วเทียบกับคำเฉลย',
          onTap: _openHandwriting,
        ),
      ],
      if (all && canReview)
        _LearningTile(
          icon: Icons.event_repeat_outlined,
          title: 'ทบทวนคำศัพท์ที่ถึงกำหนด',
          subtitle: 'ทบทวนคำที่ถึงเวลาแล้วตามประวัติการเรียน',
          onTap: () => _push(context, SrsFlashcardsScreen(learning: _learning)),
        ),
      if (all && ListeningPracticeMenuScreen.isAvailable(context, _features))
        _LearningTile(
          icon: Icons.hearing_outlined,
          title: 'ฟังและพูด',
          subtitle: 'ฟังคำศัพท์ เขียนตามเสียง หรือฝึกออกเสียง',
          onTap: () => _push(
            context,
            ListeningPracticeMenuScreen(fieldFeatures: _features),
          ),
        ),
      if (_wordPracticeVisible &&
          _learning?.supportsDurableQuiz == true &&
          AppDependenciesScope.maybeOf(context)?.vocabulary != null)
        _LearningTile(
          icon: Icons.extension_outlined,
          title: all ? 'เกมฝึกคำ' : 'เกมคำศัพท์',
          subtitle: 'เรียงตัวอักษรหรือเรียงคำจากชุดของคุณ',
          onTap: () {
            final practice = ModalRoute.of(context);
            final navigator = Navigator.of(context);
            _push(
              context,
              WordGamesScreen(
                featureRegistry: _features,
                onReturnPractice: () => navigator.popUntil(
                  (route) => identical(route, practice) || route.isFirst,
                ),
              ),
            );
          },
        ),
      if (canReading &&
          (AppDependenciesScope.maybeOf(
                context,
              )?.features.isVisible(Feature.reading) ??
              true))
        _LearningTile(
          icon: Icons.library_books_outlined,
          title: all ? 'อ่านและแต่งประโยค' : 'อ่านบทความ CEFR',
          subtitle: 'เลือกบัตรคำหรือบทอ่านตัวอย่างตามระดับ',
          onTap: () {
            final home = ModalRoute.of(context);
            final navigator = Navigator.of(context);
            _push(
              context,
              CefrReadingMenuScreen(
                fieldFeatures: _features,
                onReturnHome: () => navigator.popUntil(
                  (route) => identical(route, home) || route.isFirst,
                ),
              ),
            );
          },
        ),
      if (canReading)
        _LearningTile(
          icon: Icons.menu_book_outlined,
          title: 'อ่านเรื่องสั้นและจำคำศัพท์',
          subtitle: 'อ่าน ทบทวนจากความจำ และแต่งประโยคด้วยคำเป้าหมาย',
          onTap: () => _openReading(context),
        ),
      if (all && canViewProgress)
        _LearningTile(
          icon: Icons.analytics_outlined,
          title: 'ภาพรวมการเรียน',
          subtitle: 'ดูความก้าวหน้าจากคำตอบที่บันทึกไว้',
          onTap: () => _push(
            context,
            MasteryDashboardScreen(
              loader: widget.loader,
              featureRegistry: _features,
            ),
          ),
        ),
      if (canWeakness)
        _LearningTile(
          icon: Icons.healing_outlined,
          title: all || progress?.weaknesses.isNotEmpty == true
              ? 'ฝึกคำที่ตอบผิด'
              : 'คลินิกจุดอ่อน',
          subtitle: 'ฝึกคำที่เคยตอบผิดได้โดยไม่ต้องรอวันทบทวน',
          onTap: () => _push(
            context,
            WeaknessClinicScreen(
              loader: widget.loader,
              learning: _learning,
              featureRegistry: _features,
            ),
          ),
        ),
    ];
  }

  void _openLibrary() {
    if (widget.onOpenLibrary case final open?) {
      open();
    } else {
      _push(context, const CategoriesPage());
    }
  }

  Future<void> _openCategoryQuiz(
    BuildContext context, {
    QuizPromptKind kind = QuizPromptKind.meaningChoice,
  }) async {
    if (_selectingCategory) return;
    _selectingCategory = true;
    final scope = AppDependenciesScope.maybeOf(context);
    final learning = _learning;
    final vocabulary = scope?.vocabulary;
    try {
      if (learning == null ||
          (kind != QuizPromptKind.meaningChoice &&
              (vocabulary == null || !_wordPracticeVisible))) {
        throw StateError('word practice unavailable');
      }
      final owner = await learning.owners.getOrCreateActiveOwner();
      if (!context.mounted ||
          !identical(scope, AppDependenciesScope.maybeOf(context)) ||
          !identical(learning, _learning)) {
        return;
      }
      if ((kind == QuizPromptKind.meaningChoice ||
              kind.isCloze ||
              kind == QuizPromptKind.sentenceScramble) &&
          scope != null &&
          vocabulary != null &&
          learning.supportsDurableQuiz) {
        await AppNavigator.pushPage<void>(
          context,
          AppPage<void>(
            name: 'learning/category-selector',
            builder: (_) => SelectCategoryForQuiz(
              vocabulary: vocabulary,
              expectedOwnerId: owner.id,
              onSelect: (selectorContext, category) async {
                if (category.ownerId != owner.id) return;
                try {
                  final current = await learning.owners
                      .getOrCreateActiveOwner();
                  if (!selectorContext.mounted ||
                      current.id != owner.id ||
                      ModalRoute.of(selectorContext)?.isCurrent != true ||
                      !identical(
                        scope,
                        AppDependenciesScope.maybeOf(selectorContext),
                      ) ||
                      !_features.isVisible(FieldFeature.quiz)) {
                    return;
                  }
                  if (kind != QuizPromptKind.meaningChoice &&
                      !_wordPracticeVisible) {
                    return;
                  }
                  await _push(
                    selectorContext,
                    kind == QuizPromptKind.sentenceScramble
                        ? SentenceScrambleScreen.fromCategory(
                            categoryId: category.id,
                            categoryName: category.name,
                            expectedOwnerId: owner.id,
                            learning: learning,
                            featureRegistry: _features,
                            returnLabel: 'กลับไปเลือกชุดคำ',
                          )
                        : kind.isCloze
                        ? FillInTheBlanksScreen(
                            kind: kind,
                            categoryId: category.id,
                            categoryName: category.name,
                            expectedOwnerId: owner.id,
                            onComplete: () => AppNavigator.resetTo<void>(
                              selectorContext,
                              AppRoute.home,
                            ),
                          )
                        : QuizScreen(
                            categoryId: category.id,
                            categoryName: category.name,
                            returnLabel: 'กลับไปเลือกชุดคำ',
                            learning: learning,
                            featureRegistry: _features,
                            expectedOwnerId: owner.id,
                            configureRound: true,
                          ),
                  );
                } on Object {
                  if (!selectorContext.mounted) return;
                  ScaffoldMessenger.of(selectorContext).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'ยังเปิดแบบฝึกจากชุดคำนี้ไม่ได้ กรุณาลองอีกครั้ง',
                      ),
                    ),
                  );
                }
              },
            ),
          ),
        );
        return;
      }
      final categoryId = await AppNavigator.pushPage<String>(
        context,
        AppPage<String>(
          name: 'learning/category-selector',
          builder: (_) => kind != QuizPromptKind.meaningChoice && scope != null
              ? _HandwritingOwner(
                  scope: scope,
                  ownerId: owner.id,
                  child: SelectCategoryForQuiz(vocabulary: vocabulary),
                )
              : SelectCategoryForQuiz(vocabulary: vocabulary),
        ),
      );
      if (categoryId == null ||
          !context.mounted ||
          !identical(scope, AppDependenciesScope.maybeOf(context)) ||
          !identical(learning, _learning)) {
        return;
      }
      final currentOwner = await learning.owners.getOrCreateActiveOwner();
      if (!context.mounted ||
          currentOwner.id != owner.id ||
          !identical(scope, AppDependenciesScope.maybeOf(context)) ||
          !identical(learning, _learning) ||
          (kind != QuizPromptKind.meaningChoice && !_wordPracticeVisible)) {
        return;
      }
      await _push(
        context,
        QuizScreen(
          categoryId: categoryId,
          learning: _learning,
          featureRegistry: _features,
          promptKind: kind,
          expectedOwnerId: owner.id,
        ),
      );
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ยังเปิดแบบฝึกจากชุดคำนี้ไม่ได้ กรุณาลองอีกครั้ง'),
          ),
        );
      }
    } finally {
      _selectingCategory = false;
    }
  }

  Future<void> _openHandwriting() async {
    final scope = AppDependenciesScope.maybeOf(context);
    final vocabulary = scope?.vocabulary;
    if (scope == null || vocabulary == null || !_wordPracticeVisible) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ยังเปิดกระดานฝึกเขียนไม่ได้')),
      );
      return;
    }
    try {
      final owner = await vocabulary.owners.getOrCreateActiveOwner();
      if (!mounted ||
          !identical(scope, AppDependenciesScope.maybeOf(context)) ||
          !_wordPracticeVisible) {
        return;
      }
      final categoryId = await AppNavigator.pushPage<String>(
        context,
        AppPage(
          name: 'learning/category-selector',
          builder: (_) => _HandwritingOwner(
            scope: scope,
            ownerId: owner.id,
            child: SelectCategoryForQuiz(vocabulary: vocabulary),
          ),
        ),
      );
      if (categoryId == null ||
          !mounted ||
          !identical(scope, AppDependenciesScope.maybeOf(context)) ||
          !_wordPracticeVisible) {
        return;
      }
      final current = await vocabulary.owners.getOrCreateActiveOwner();
      if (!mounted ||
          current.id != owner.id ||
          !identical(scope, AppDependenciesScope.maybeOf(context)) ||
          !_wordPracticeVisible) {
        return;
      }
      await _push(
        context,
        _HandwritingOwner(
          scope: scope,
          ownerId: owner.id,
          child: _HandwritingWords(
            categoryId: categoryId,
            ownerId: owner.id,
            scope: scope,
          ),
        ),
      );
    } on Object {
      if (mounted && identical(scope, AppDependenciesScope.maybeOf(context))) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ยังเปิดกระดานฝึกเขียนไม่ได้')),
        );
      }
    }
  }

  Future<void> _openReading(BuildContext context) async {
    final dependencies = AppDependenciesScope.maybeOf(context);
    final learning = _learning;
    if (learning == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ยังเปิดกิจกรรมอ่านไม่ได้ในขณะนี้')),
      );
      return;
    }
    final words = await learning.prepareReading();
    if (!context.mounted) return;
    if (words.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('เพิ่มคำศัพท์อย่างน้อย 1 คำก่อนเริ่มอ่าน'),
        ),
      );
      return;
    }
    final targetWords = words
        .map((word) => word.spelling)
        .toList(growable: false);
    final passage = await AiReadingContentAdapter().generatePassage(
      cefrLevel: 'B1',
      targetWords: targetWords,
      forceOffline: true,
    );
    if (!context.mounted) return;
    final owner = await learning.owners.getOrCreateActiveOwner();
    if (!context.mounted) return;
    await _push(
      context,
      AssociativeReadingSessionScreen(
        cefrLevel: passage.cefrLevel,
        targetWords: passage.targetWords,
        passageText: passage.passageText,
        documentId:
            '${passage.contentId}:${DateTime.now().microsecondsSinceEpoch}',
        learning: learning,
        associativeLearning: dependencies?.associativeLearning,
        targetWordIds: {for (final word in words) word.spelling: word.id},
        ownerId: owner.id,
      ),
    );
  }

  Future<void> _push(BuildContext context, Widget screen) async {
    await AppNavigator.pushPage<void>(
      context,
      AppPage<void>(name: 'learning/activity', builder: (_) => screen),
    );
  }
}

class _HandwritingOwner extends StatefulWidget {
  const _HandwritingOwner({
    required this.scope,
    required this.ownerId,
    required this.child,
  });
  final AppDependencies scope;
  final String ownerId;
  final Widget child;

  @override
  State<_HandwritingOwner> createState() => _HandwritingOwnerState();
}

class _HandwritingOwnerState extends State<_HandwritingOwner> {
  int _request = 0;
  bool _checking = true;
  bool _admitted = false;

  @override
  void initState() {
    super.initState();
    widget.scope.progressUpdates?.addListener(_recheck);
    _recheck();
  }

  Future<void> _recheck() async {
    final request = ++_request;
    final expectedOwner = widget.ownerId;
    if (!_checking) {
      setState(() => _checking = true);
    }
    bool admitted;
    try {
      final owner = await widget.scope.vocabulary!.owners
          .getOrCreateActiveOwner();
      admitted = owner.id == expectedOwner;
    } on Object {
      admitted = false;
    }
    if (mounted && request == _request) {
      setState(() {
        _checking = false;
        _admitted = admitted;
      });
    }
  }

  @override
  void dispose() {
    widget.scope.progressUpdates?.removeListener(_recheck);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppDependenciesScope.maybeOf(context);
    if (!identical(scope, widget.scope) || (!_checking && !_admitted)) {
      return Scaffold(
        appBar: AppBar(),
        body: const SafeArea(child: Center(child: Text('เปลี่ยนผู้ใช้แล้ว'))),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_admitted)
          Offstage(
            offstage: _checking,
            child: ExcludeFocus(excluding: _checking, child: widget.child),
          ),
        if (_checking)
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      ],
    );
  }
}

class _HandwritingWords extends StatefulWidget {
  const _HandwritingWords({
    required this.categoryId,
    required this.ownerId,
    required this.scope,
  });
  final String categoryId, ownerId;
  final AppDependencies scope;
  @override
  State<_HandwritingWords> createState() => _HandwritingWordsState();
}

class _HandwritingWordsState extends State<_HandwritingWords> {
  late final _words = widget.scope.vocabulary!.watchWords(widget.categoryId);
  late final _categories = widget.scope.vocabulary!.watchCategories();
  String? _wordId;

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _categories,
    builder: (context, categorySnapshot) {
      final category = categorySnapshot.data
          ?.where(
            (c) => c.id == widget.categoryId && c.ownerId == widget.ownerId,
          )
          .firstOrNull;
      if (category == null) {
        return Scaffold(
          appBar: AppBar(title: const Text('กระดานฝึกเขียน')),
          body: Center(
            child: categorySnapshot.connectionState == ConnectionState.waiting
                ? const CircularProgressIndicator()
                : const Text('ชุดคำนี้ไม่พร้อมใช้งาน'),
          ),
        );
      }
      return StreamBuilder<List<VocabularyWord>>(
        stream: _words,
        builder: (context, wordsSnapshot) {
          final words = (wordsSnapshot.data ?? const <VocabularyWord>[]).where(
            (word) =>
                word.ownerId == widget.ownerId &&
                word.categoryId == category.id &&
                !word.isDeleted,
          );
          final selected = words
              .where((word) => word.id == _wordId)
              .firstOrNull;
          return PopScope<void>(
            canPop: selected == null,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && selected != null) {
                setState(() => _wordId = null);
              }
            },
            child: Scaffold(
              appBar: AppBar(title: Text(category.name)),
              body: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (selected != null)
                      HandwritingScratchpad(
                        key: ValueKey((
                          selected.ownerId,
                          selected.id,
                          selected.localRevision,
                          selected.spelling,
                          selected.meaning,
                          selected.partOfSpeech,
                        )),
                        spelling: selected.spelling,
                        meaning: selected.meaning,
                        onDone: () => setState(() => _wordId = null),
                      )
                    else if (wordsSnapshot.hasError)
                      const Text('โหลดคำศัพท์ไม่สำเร็จ')
                    else if (wordsSnapshot.connectionState ==
                        ConnectionState.waiting)
                      const Center(child: CircularProgressIndicator())
                    else if (words.isEmpty)
                      const Text('ยังไม่มีคำในชุดนี้')
                    else ...[
                      Text(
                        'เลือกคำที่ต้องการฝึกเขียน',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      for (final word in words)
                        ListTile(
                          title: Text(word.spelling),
                          subtitle: Text(word.meaning),
                          onTap: () => setState(() => _wordId = word.id),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

class _LearningTile extends StatelessWidget {
  const _LearningTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          minVerticalPadding: 16,
          leading: Icon(icon),
          title: Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontSize: 15),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
        const Divider(height: 1),
      ],
    );
  }
}
