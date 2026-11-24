import 'dart:async';

import 'package:flutter/material.dart';

import '../config/m3_theme.dart';
import '../features/progress/domain/progress_models.dart';
import '../features/progress/domain/weakness_story.dart';
import '../runtime/app_dependencies.dart';
import '../features/learning/application/learning_use_cases.dart';
import '../runtime/field_feature.dart';
import '../runtime/field_feature_registry.dart';
import '../runtime/registries/feature_registry.dart';
import '../widgets/adaptive_content_pane.dart';
import 'mastery_dashboard_screen.dart';
import 'quiz_screen.dart';
import 'cefr_article_reader_screen.dart';
import 'srs_flashcards_screen.dart';
import '../navigation/app_routes.dart';

class WeaknessClinicScreen extends StatefulWidget {
  const WeaknessClinicScreen({
    super.key,
    this.loader,
    this.learning,
    this.featureRegistry,
    this.expectedOwnerId,
  });

  final ProgressLoader? loader;
  final LearningUseCases? learning;
  final FieldFeatureRegistry? featureRegistry;
  final String? expectedOwnerId;

  @override
  State<WeaknessClinicScreen> createState() => _WeaknessClinicScreenState();
}

class _WeaknessClinicScreenState extends State<WeaknessClinicScreen> {
  Future<ProgressSnapshot>? _load;
  AppDependencies? _dependencies;
  ProgressLoader? _resolvedLoader;
  LearningUseCases? _learning;
  StreamSubscription<void>? _ownerWrites;
  bool _hadScope = false;
  int _generation = 0;

  ProgressLoader? get _loader {
    final dependencies = AppDependenciesScope.maybeOf(context);
    return dependencies == null
        ? (_hadScope ? null : widget.loader)
        : dependencies.progress?.load;
  }

  LearningUseCases? get _currentLearning {
    final dependencies = AppDependenciesScope.maybeOf(context);
    return dependencies == null
        ? (_hadScope ? null : widget.learning)
        : dependencies.learning;
  }

  Future<ProgressSnapshot> _loadProgress() {
    final loader = _resolvedLoader;
    final next = loader == null
        ? Future<ProgressSnapshot>.error(
            StateError('progress dependency unavailable'),
          )
        : Future<ProgressSnapshot>.sync(loader);
    next.ignore();
    return next;
  }

  void _retry() {
    if (!mounted) return;
    final next = _loadProgress();
    setState(() {
      _generation++;
      _load = next;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindSources();
  }

  @override
  void didUpdateWidget(covariant WeaknessClinicScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bindSources();
  }

  void _bindSources() {
    final dependencies = AppDependenciesScope.maybeOf(context);
    if (dependencies != null) _hadScope = true;
    final loader = _loader;
    final learning = _currentLearning;
    if (_load != null &&
        identical(dependencies, _dependencies) &&
        loader == _resolvedLoader &&
        identical(learning, _learning)) {
      return;
    }
    _dependencies = dependencies;
    unawaited(_ownerWrites?.cancel());
    _ownerWrites = dependencies?.watchLocalOwnerWrites()?.listen(
      (_) => _retry(),
    );
    _resolvedLoader = loader;
    _learning = learning;
    _generation++;
    _load = _loadProgress();
  }

  @override
  void dispose() {
    unawaited(_ownerWrites?.cancel());
    super.dispose();
  }

  bool _current(int generation) =>
      mounted &&
      generation == _generation &&
      identical(AppDependenciesScope.maybeOf(context), _dependencies) &&
      _loader == _resolvedLoader &&
      identical(_currentLearning, _learning);

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) {
    final generation = _generation;
    final features =
        widget.featureRegistry ??
        AppDependenciesScope.maybeOf(context)?.fieldFeatures ??
        const BuildFieldFeatureRegistry.allEnabled();
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: M3Theme.appBarToolbarHeight(context),
        title: M3Theme.appBarTitle(context, 'ฝึกจุดอ่อน'),
      ),
      body: AdaptiveContentPane(
        child: FutureBuilder<ProgressSnapshot>(
          key: ValueKey(_generation),
          future: _load,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return _WeaknessMessage(
                'อ่านข้อมูลจุดอ่อนไม่สำเร็จ',
                liveRegion: true,
                onRetry: _retry,
              );
            }
            if (!snapshot.hasData) {
              return const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'กำลังวิเคราะห์คำที่ควรฝึก',
                ),
              );
            }
            final progress = snapshot.data!;
            if (widget.expectedOwnerId != null &&
                progress.ownerId != null &&
                widget.expectedOwnerId != progress.ownerId) {
              return const _WeaknessMessage(
                'บัญชีเปลี่ยนแล้ว กลับไปเปิดคลินิกใหม่',
              );
            }
            if (progress.sampleSize == 0) {
              return const _WeaknessMessage(
                'ยังไม่มีคำตอบสำหรับวิเคราะห์\nคำนวณจาก 0 คำตอบ',
              );
            }
            if (progress.weaknesses.isEmpty) {
              return _WeaknessMessage(
                'ยังไม่พบคำที่ตอบผิด\nคำนวณจาก ${progress.sampleSize} คำตอบ',
              );
            }
            return _WeaknessBody(
              progress,
              learning: _learning,
              features: features,
              expectedOwnerId: widget.expectedOwnerId ?? progress.ownerId,
              isCurrent: () => _current(generation),
              onReturn: () {
                if (!_current(generation)) return;
                _retry();
              },
            );
          },
        ),
      ),
    );
  }
}

class _WeaknessBody extends StatelessWidget {
  const _WeaknessBody(
    this.progress, {
    this.learning,
    required this.features,
    this.expectedOwnerId,
    required this.isCurrent,
    required this.onReturn,
  });

  final ProgressSnapshot progress;
  final LearningUseCases? learning;
  final FieldFeatureRegistry features;
  final String? expectedOwnerId;
  final bool Function() isCurrent;
  final VoidCallback onReturn;

  Future<void> _practice(
    BuildContext context,
    Iterable<WeaknessEvidence> words,
  ) async {
    if (!isCurrent()) return;
    await AppNavigator.pushPage<void>(
      context,
      AppPage<void>(
        name: 'learning/weakness-practice',
        builder: (_) => QuizScreen(
          wordIds: words.map((item) => item.wordId).toList(growable: false),
          learning: learning,
          featureRegistry: features,
          expectedOwnerId: expectedOwnerId,
        ),
      ),
    );
    onReturn();
  }

  @override
  Widget build(BuildContext context) {
    final practiceWords = progress.weaknesses.take(20).toList(growable: false);
    final canShorten = practiceWords.length > 5;
    final capabilities =
        AppDependenciesScope.maybeOf(context)?.features ??
        const BuildFeatureRegistry.fieldDefaults();
    final canQuiz =
        features.isVisible(FieldFeature.quiz) &&
        features.isVisible(FieldFeature.vocabulary) &&
        capabilities.isVisible(Feature.quiz) &&
        capabilities.isVisible(Feature.vocabulary);
    final canReview =
        features.isVisible(FieldFeature.srs) &&
        capabilities.isVisible(Feature.srs);
    final canRead =
        features.isVisible(FieldFeature.reading) &&
        capabilities.isVisible(Feature.reading);
    final story = canRead ? WeaknessStory.fromEvidence(practiceWords) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            children: [
              Card(
                color: const Color(0xFFFFF7DF),
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'วิเคราะห์จากประวัติคำตอบผิด',
                        style: TextStyle(
                          color: M3Theme.momentumInk,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'จัดอันดับจากสัดส่วนคำตอบผิด จาก '
                        '${progress.sampleSize} คำตอบที่บันทึกไว้ เมื่อสัดส่วนเท่ากันจะแสดงคำที่ตอบผิดซ้ำมากกว่าก่อน',
                      ),
                    ],
                  ),
                ),
              ),
              if (progress.sharedMistake case final pair?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(
                    'เคยตอบ ${pair.firstSpelling} และ ${pair.secondSpelling} ผิดในรอบเดียวกัน '
                    '${pair.sharedSessions} จาก ${pair.examinedSessions} รอบล่าสุด',
                  ),
                ),
              for (final item in progress.weaknesses)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            backgroundColor: M3Theme.error.withValues(
                              alpha: .09,
                            ),
                            foregroundColor: M3Theme.error,
                            child: const Icon(Icons.priority_high),
                          ),
                          title: Text(
                            item.spelling,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(item.meaning),
                        ),
                        Text(
                          'ตอบผิด ${item.incorrectCount}/${item.sampleSize} ครั้ง '
                          '(${(item.errorRate * 100).toStringAsFixed(0)}%)',
                          style: const TextStyle(
                            color: M3Theme.error,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (canQuiz)
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: Tooltip(
                              message: 'ฝึกคำว่า ${item.spelling}',
                              child: FilledButton.icon(
                                key: ValueKey(
                                  'weakness-practice:${item.wordId}',
                                ),
                                onPressed: () => _practice(context, [item]),
                                iconAlignment: IconAlignment.end,
                                icon: const Icon(Icons.arrow_forward, size: 16),
                                label: const Text('ซ่อมทันที'),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              if (story != null)
                TextButton.icon(
                  onPressed: () {
                    if (!isCurrent()) return;
                    AppNavigator.pushPage<void>(
                      context,
                      AppPage<void>(
                        name: 'learning/weakness/reading',
                        builder: (_) => CefrArticleReaderScreen(
                          title: 'เรื่องสั้นที่สถานี',
                          content: story,
                          cefrLevel: 'A2',
                          returnLabel: 'กลับไปฝึกจุดอ่อน',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.menu_book_outlined),
                  label: const Text('อ่านเรื่องสั้นจากคำที่ตอบผิด'),
                ),
              SafeArea(
                minimum: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (canQuiz && canShorten)
                      OutlinedButton.icon(
                        onPressed: () =>
                            _practice(context, practiceWords.take(5)),
                        icon: const Icon(Icons.healing_outlined),
                        label: const Text('ฝึกด่วน (5 ข้อ)'),
                      ),
                    if (canQuiz && canReview) const SizedBox(height: 8),
                    if (canReview)
                      OutlinedButton.icon(
                        onPressed: progress.dueReviewCount == 0
                            ? null
                            : () async {
                                if (!isCurrent()) return;
                                await AppNavigator.pushPage<void>(
                                  context,
                                  AppPage<void>(
                                    name: 'learning/weakness-srs',
                                    builder: (_) => SrsFlashcardsScreen(
                                      learning: learning,
                                      expectedOwnerId: expectedOwnerId,
                                    ),
                                  ),
                                );
                                onReturn();
                              },
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                        icon: const Icon(Icons.event_repeat),
                        label: Text(
                          progress.dueReviewCount == 0
                              ? 'ยังไม่มีคำที่ถึงกำหนดทบทวน'
                              : 'ทบทวนคำที่ถึงกำหนด (${progress.dueReviewCount})',
                        ),
                      ),
                    if (!canQuiz && !canReview)
                      const Text(
                        'เปิดแบบฝึกที่รองรับจากหน้าเรียน',
                        textAlign: TextAlign.center,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (canQuiz)
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: FilledButton(
              key: const ValueKey('weakness-practice-all'),
              style: FilledButton.styleFrom(backgroundColor: M3Theme.mastery),
              onPressed: () => _practice(context, practiceWords),
              child: Text(
                'เริ่มคอร์สบำบัดจุดอ่อนรวม (${practiceWords.length})',
              ),
            ),
          ),
      ],
    );
  }
}

class _WeaknessMessage extends StatelessWidget {
  const _WeaknessMessage(this.message, {this.liveRegion = false, this.onRetry});

  final String message;
  final bool liveRegion;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              liveRegion: liveRegion,
              child: Text(message, textAlign: TextAlign.center),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 8),
              OutlinedButton(onPressed: onRetry, child: const Text('ลองใหม่')),
            ],
          ],
        ),
      ),
    );
  }
}
