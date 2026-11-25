import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../config/m3_theme.dart';
import '../features/learning/application/learning_use_cases.dart';
import '../features/learning/domain/learning_models.dart';
import '../features/learning/domain/scramble_prompt_policy.dart';
import '../features/learning/domain/srs_recall_snapshot.dart';
import '../runtime/app_dependencies.dart';
import '../runtime/field_feature.dart';
import '../runtime/field_feature_registry.dart';
import '../runtime/registries/feature_registry.dart';
import '../features/voice/application/voice_use_cases.dart';
import '../voice/voice_models.dart';
import '../navigation/app_routes.dart';
import '../services/object_vocabulary_database.dart';
import '../services/cefr_service.dart';
import 'score_screen.dart';

extension on RecallRating {
  String get label => switch (this) {
    RecallRating.again => 'Again',
    RecallRating.hard => 'Hard',
    RecallRating.good => 'Good',
    RecallRating.easy => 'Easy',
  };
  String get caption => switch (this) {
    RecallRating.again => 'ยังจำไม่ได้',
    RecallRating.hard => 'จำได้ยาก',
    RecallRating.good => 'จำได้แล้ว',
    RecallRating.easy => 'จำได้ง่าย',
  };
  String get intervalLabel => _reviewInterval(interval);
  Color get color => switch (this) {
    RecallRating.again => M3Theme.error,
    RecallRating.hard => M3Theme.momentumInk,
    RecallRating.good => M3Theme.mastery,
    RecallRating.easy => M3Theme.primary,
  };
}

String _reviewInterval(Duration interval) {
  if (interval < const Duration(days: 1)) return '${interval.inMinutes} นาที';
  final days = interval.inMinutes / Duration.minutesPerDay;
  return '${days.toStringAsFixed(days == days.round() ? 0 : 1)} วัน';
}

class SrsFlashcardsScreen extends StatefulWidget {
  const SrsFlashcardsScreen({
    super.key,
    this.wordList,
    this.sourceWordIds,
    this.voice,
    this.learning,
    this.expectedOwnerId,
  }) : assert(wordList == null || sourceWordIds == null);

  /// Compatibility-only fixture input. Production loads due words from Drift.
  final List<Map<String, String>>? wordList;
  final List<String>? sourceWordIds;
  final VoiceUseCases? voice;
  final LearningUseCases? learning;
  final String? expectedOwnerId;

  @override
  State<SrsFlashcardsScreen> createState() => _SrsFlashcardsScreenState();
}

class _SrsFlashcardsScreenState extends State<SrsFlashcardsScreen>
    with SingleTickerProviderStateMixin {
  late final VoiceUseCases _voiceProvider;
  late final bool _ownsVoiceProvider;
  late final AnimationController _controller;
  late final Animation<double> _animation;
  LearningUseCases? _learning;
  Future<QuizSession>? _load;
  QuizSession? _session;
  int _currentIndex = 0;
  bool _isFlipped = false;
  bool _saving = false;
  DateTime? _questionStartedAt;
  String? _attemptId;
  DateTime? _submittedAtUtc;
  int? _responseTimeMs;
  RecallRating? _submittedRating;
  SrsSnapshot? _scheduledReview;
  bool _saved = false;
  bool _saveFailureShown = false;
  int _correctCount = 0;
  final Set<String> _mistakeWordIds = {};
  bool _resultContextValid = true;
  LearningUseCases? _scopedLearning;
  StreamSubscription<String?>? _ownerChanges;
  List<String>? _loadedWordIds;
  String? _ownerId;
  int _generation = 0;
  bool _contextUnavailable = false;
  bool _companionVisible = false;
  bool _companionSkipped = false;
  bool _companionBusy = false;

  bool get _isCompatibilityDeck => widget.wordList != null;
  bool get _isSourcePractice => widget.sourceWordIds != null;

  @override
  void initState() {
    super.initState();
    _voiceProvider = widget.voice ?? VoiceUseCases.createDefault();
    _ownsVoiceProvider = widget.voice == null;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _animation = Tween<double>(begin: 0, end: 1).animate(_controller);
  }

  @override
  void didUpdateWidget(covariant SrsFlashcardsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.learning, widget.learning) ||
        !listEquals(oldWidget.sourceWordIds, widget.sourceWordIds) ||
        oldWidget.expectedOwnerId != widget.expectedOwnerId) {
      _invalidateContext(rebuild: false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dependencies = AppDependenciesScope.maybeOf(context);
    if (_load != null) {
      if (!identical(_scopedLearning, dependencies?.learning) ||
          !identical(_learning, widget.learning ?? dependencies?.learning) ||
          !_srsAvailable()) {
        _invalidateContext(rebuild: false);
      }
      return;
    }
    _scopedLearning = dependencies?.learning;
    _loadedWordIds = widget.sourceWordIds == null
        ? null
        : List.unmodifiable(widget.sourceWordIds!);
    if (!_srsAvailable()) {
      _invalidateContext(rebuild: false);
      return;
    }
    final generation = _generation;
    if (_isCompatibilityDeck) {
      _load = Future.value(_compatibilitySession(widget.wordList!));
    } else {
      _ownerChanges = dependencies?.watchActiveOwnerId()?.listen((active) {
        final expected = _ownerId ?? widget.expectedOwnerId;
        if (expected != null && active != expected) _invalidateContext();
      }, onError: (Object _) => _invalidateContext());
      _learning =
          widget.learning ?? AppDependenciesScope.maybeOf(context)?.learning;
      final learning = _learning;
      _load = learning == null
          ? Future<QuizSession>.error(
              StateError('local learning dependency unavailable'),
            )
          : _startReview(learning, generation);
    }
    _load!.then((session) {
      if (!mounted ||
          generation != _generation ||
          _contextUnavailable ||
          session.isEmpty) {
        return;
      }
      _session = session;
      _questionStartedAt = DateTime.now();
      _playAudio();
    }, onError: (_) {});
  }

  bool _srsAvailable() {
    final dependencies = AppDependenciesScope.maybeOf(context);
    return (dependencies?.features ??
                const BuildFeatureRegistry.fieldDefaults())
            .isVisible(Feature.srs) &&
        (dependencies?.fieldFeatures ??
                const BuildFieldFeatureRegistry.fieldDefaults())
            .isVisible(FieldFeature.srs);
  }

  bool _sourcesCurrent(LearningUseCases learning, int generation) {
    if (!mounted ||
        _contextUnavailable ||
        !_resultContextValid ||
        generation != _generation) {
      return false;
    }
    final dependencies = AppDependenciesScope.maybeOf(context);
    return identical(_learning, learning) &&
        identical(widget.learning ?? dependencies?.learning, learning) &&
        identical(_scopedLearning, dependencies?.learning) &&
        listEquals(_loadedWordIds, widget.sourceWordIds) &&
        _srsAvailable();
  }

  void _invalidateContext({bool rebuild = true}) {
    if (!mounted || _contextUnavailable) return;
    void invalidate() {
      _generation++;
      _contextUnavailable = true;
      _resultContextValid = false;
      _companionVisible = false;
      _companionBusy = false;
      _saving = false;
    }

    if (rebuild) {
      setState(invalidate);
    } else {
      invalidate();
    }
    unawaited(_voiceProvider.stop().catchError((Object _) {}));
  }

  Future<bool> _validateContext(
    LearningUseCases learning,
    int generation,
  ) async {
    if (!_sourcesCurrent(learning, generation)) {
      _invalidateContext();
      return false;
    }
    final owner = await learning.owners.getOrCreateActiveOwner();
    if (!_sourcesCurrent(learning, generation) || owner.id != _ownerId) {
      _invalidateContext();
      return false;
    }
    return true;
  }

  Future<QuizSession> _startReview(
    LearningUseCases learning,
    int generation,
  ) async {
    final owner = await learning.owners.getOrCreateActiveOwner();
    if (!_sourcesCurrent(learning, generation) ||
        (widget.expectedOwnerId != null &&
            widget.expectedOwnerId != owner.id)) {
      _invalidateContext();
      return const QuizSession(id: '', questions: [], startedAtUtc: null);
    }
    _ownerId = owner.id;
    final requested = _loadedWordIds;
    try {
      final session = requested == null
          ? await learning.startDueReview(expectedOwnerId: owner.id)
          : await learning.startSourcePracticeForWords(
              wordIds: requested,
              expectedOwnerId: owner.id,
            );
      if (!await _validateContext(learning, generation)) {
        return const QuizSession(id: '', questions: [], startedAtUtc: null);
      }
      if (requested?.length == 1 &&
          !session.isEmpty &&
          (session.questions.length != 1 ||
              session.questions.single.word.id != requested!.single)) {
        _invalidateContext();
        return const QuizSession(id: '', questions: [], startedAtUtc: null);
      }
      return session;
    } catch (_) {
      await _validateContext(learning, generation);
      rethrow;
    }
  }

  QuizSession _compatibilitySession(List<Map<String, String>> rows) {
    return QuizSession(
      id: 'compatibility',
      startedAtUtc: DateTime.now().toUtc(),
      questions: rows
          .asMap()
          .entries
          .map(
            (entry) => QuizQuestion(
              word: QuizWord(
                id: 'compatibility:${entry.key}',
                categoryId: 'compatibility',
                spelling: entry.value['word'] ?? '',
                meaning: entry.value['translation'] ?? '',
                partOfSpeech: entry.value['partOfSpeech'] ?? '',
              ),
              options: const [],
            ),
          )
          .toList(growable: false),
    );
  }

  QuizQuestion get _currentQuestion => _session!.questions[_currentIndex];

  Future<void> _playAudio() async {
    if (_contextUnavailable || _session == null) return;
    final word = _currentQuestion.word.spelling;
    if (word.isEmpty) return;
    try {
      await _voiceProvider.speak(
        VoiceRequest.create(
          text: word,
          language: 'en',
          voiceId: 'teacher_female',
          speed: 1,
          mode: VoiceMode.practice,
          contentId: _currentQuestion.word.id,
          contentType: 'srs_flashcard',
        ),
      );
    } catch (_) {
      // Audio is optional; review evidence remains available without it.
    }
  }

  void _flipCard() {
    if (_contextUnavailable ||
        _saving ||
        _companionBusy ||
        _saved ||
        _attemptId != null) {
      return;
    }
    if (_isFlipped) {
      _controller.reverse();
    } else {
      _controller.forward();
    }
    setState(() => _isFlipped = !_isFlipped);
  }

  Future<void> _rateItem(RecallRating rating) async {
    if (_contextUnavailable ||
        _companionBusy ||
        _saving ||
        _saved ||
        (_submittedRating != null && _submittedRating != rating)) {
      return;
    }
    setState(() => _saving = true);
    final generation = _generation;
    final learning = _learning;
    _submittedRating ??= rating;
    try {
      if (_isCompatibilityDeck) {
        // Legacy compatibility deck — SrsService removed (Phase 0 Week 14-15).
        // SharedPreferences-backed SRS recording is deprecated; no-op here.
        // SRS state for real words is tracked via LearningUseCases + Drift.
      } else {
        if (learning == null || !await _validateContext(learning, generation)) {
          return;
        }
        _submittedAtUtc ??= DateTime.now().toUtc();
        _responseTimeMs ??= DateTime.now()
            .difference(_questionStartedAt ?? DateTime.now())
            .inMilliseconds;
        _attemptId ??= 'attempt:srs:${_session!.id}:$_currentIndex';
        final card = _currentQuestion.word;
        final hasSnapshot =
            card.spelling.trim().isNotEmpty && card.meaning.trim().isNotEmpty;
        final result = await learning.recordAnswer(
          sessionId: _session!.id,
          wordId: card.id,
          promptMode: 'srsRecall',
          isCorrect: rating.isCorrect,
          recallRating: rating,
          responseTimeMs: _responseTimeMs,
          attemptNumber: _currentIndex + 1,
          attemptId: _attemptId,
          occurredAtUtc: _submittedAtUtc,
          expectedOwnerId: _ownerId,
          srsRecallSnapshot: hasSnapshot
              ? (
                  spelling: card.spelling,
                  meaning: card.meaning,
                  partOfSpeech: card.partOfSpeech,
                )
              : null,
        );
        if (!await _validateContext(learning, generation)) return;
        _scheduledReview = result.srs;
      }
      if (!mounted) return;
      if (_saveFailureShown) {
        ScaffoldMessenger.of(context).clearSnackBars();
        _saveFailureShown = false;
      }
      setState(() {
        if (rating.isCorrect) {
          _correctCount++;
        } else {
          _mistakeWordIds.add(_currentQuestion.word.id);
        }
        _saved = true;
        _saving = false;
      });
    } catch (_) {
      if (!mounted || _contextUnavailable || generation != _generation) return;
      setState(() => _saving = false);
      _saveFailureShown = true;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('บันทึกผลทบทวนไม่สำเร็จ กรุณาลองอีกครั้ง'),
        ),
      );
    }
  }

  Future<void> _nextCard() async {
    if (_contextUnavailable || !_saved || _saving || _companionBusy) return;
    setState(() => _saving = true);
    final generation = _generation;
    final learning = _learning;
    if (!_isCompatibilityDeck) {
      try {
        if (learning == null || !await _validateContext(learning, generation)) {
          return;
        }
      } catch (_) {
        _invalidateContext();
        return;
      }
    }
    if (_currentIndex < _session!.questions.length - 1) {
      if (_isFlipped) _controller.reverse();
      setState(() {
        _isFlipped = false;
        _currentIndex++;
        _saving = false;
        _questionStartedAt = DateTime.now();
        _attemptId = null;
        _submittedAtUtc = null;
        _responseTimeMs = null;
        _submittedRating = null;
        _scheduledReview = null;
        _saved = false;
        _companionVisible = false;
        _companionSkipped = false;
      });
      await _playAudio();
      return;
    }
    LearningSessionSummary? summary;
    try {
      if (!_isCompatibilityDeck) {
        final source = learning!;
        summary = await source.finishSession(
          _session!.id,
          expectedOwnerId: _ownerId,
        );
        if (!await _validateContext(source, generation)) return;
        if (!_isValidSummary(summary)) {
          throw StateError('invalid flashcards summary');
        }
      }
    } catch (_) {
      if (!mounted || _contextUnavailable || generation != _generation) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ปิดการทบทวนไม่สำเร็จ กรุณาลองอีกครั้ง')),
      );
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    final completedSummary = summary;
    final reviewedOwnerId = _ownerId;
    if (!_isSourcePractice && completedSummary != null) {
      await AppNavigator.pushPage<void>(
        context,
        AppPage<void>(
          name: 'learning/review-score',
          builder: (_) => ScoreScreen(
            correctAnswers: completedSummary.correctCount,
            wrongAnswers: completedSummary.wrongCount,
            score: completedSummary.score,
            sessionId: completedSummary.id,
            expectedOwnerId: reviewedOwnerId,
          ),
        ),
      );
      if (mounted) Navigator.of(context).pop();
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isSourcePractice
              ? 'ฝึกบัตรคำจากเนื้อหานี้ครบแล้ว'
              : 'ทบทวนคำศัพท์ที่ถึงกำหนดครบแล้ว',
        ),
      ),
    );
    Navigator.of(context).pop(
      _isSourcePractice && summary != null && _resultContextValid
          ? LearningSessionResult(
              summary: summary,
              mistakeWordIds: _mistakeWordIds,
            )
          : null,
    );
  }

  bool _isValidSummary(LearningSessionSummary summary) {
    final session = _session;
    if (!_resultContextValid || session == null) return false;
    final total = session.questions.length;
    final wrong = total - _correctCount;
    final score = total == 0 ? 0 : ((_correctCount * 100) / total).round();
    return summary.id == session.id &&
        summary.state == 'completed' &&
        summary.correctCount == _correctCount &&
        summary.wrongCount == wrong &&
        summary.score == score &&
        _mistakeWordIds.length == wrong;
  }

  bool get _canUseCompanion =>
      !_isCompatibilityDeck &&
      !_contextUnavailable &&
      _resultContextValid &&
      _ownerId != null &&
      _saved &&
      _submittedRating == RecallRating.again;

  Future<void> _showCompanion() async {
    final learning = _learning;
    if (!_canUseCompanion || _companionBusy || _saving || learning == null) {
      return;
    }
    final generation = _generation;
    setState(() => _companionBusy = true);
    try {
      if (!await _validateContext(learning, generation)) return;
      setState(() => _companionVisible = true);
    } catch (_) {
      if (!mounted || generation != _generation || _contextUnavailable) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('เปิดคำใบ้ไม่ได้ โปรดลองอีกครั้ง')),
      );
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _companionBusy = false);
      }
    }
  }

  Future<void> _retryCompanionRecall() async {
    final learning = _learning;
    final ownerId = _ownerId;
    if (!_canUseCompanion ||
        !_companionVisible ||
        _companionBusy ||
        _saving ||
        learning == null ||
        ownerId == null) {
      return;
    }
    final generation = _generation;
    final wordId = _currentQuestion.word.id;
    setState(() => _companionBusy = true);
    try {
      if (!await _validateContext(learning, generation)) return;
      if (!mounted) return;
      await AppNavigator.pushPage<LearningSessionResult>(
        context,
        AppPage<LearningSessionResult>(
          name: 'learning/companion-recall',
          builder: (_) => SrsFlashcardsScreen(
            sourceWordIds: [wordId],
            expectedOwnerId: ownerId,
            learning: learning,
            voice: _voiceProvider,
          ),
        ),
      );
      if (!await _validateContext(learning, generation)) return;
      setState(() {
        _companionVisible = false;
        _companionSkipped = true;
      });
    } catch (_) {
      if (!mounted || generation != _generation || _contextUnavailable) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('เปิดรอบทบทวนคำเดิมไม่ได้ โปรดลองอีกครั้ง'),
        ),
      );
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _companionBusy = false);
      }
    }
  }

  Widget _companion(BuildContext context, QuizWord word) {
    if (!_companionVisible) {
      return OutlinedButton.icon(
        key: const ValueKey<String>('srs-companion-offer'),
        onPressed: _companionBusy || _saving ? null : _showCompanion,
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        icon: const Icon(Icons.lightbulb_outline),
        label: const Text('ดูคำใบ้จากเพื่อนฝึก'),
      );
    }
    return Container(
      key: const ValueKey<String>('srs-companion-hint'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('เพื่อนฝึก', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text('ลองทบทวนคำว่า ${word.spelling}'),
          if (word.partOfSpeech.isNotEmpty)
            Text('ชนิดคำ: ${word.partOfSpeech}'),
          Text('ความหมายที่เพิ่งทบทวน: ${word.meaning}'),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey<String>('srs-companion-retry'),
            onPressed: _companionBusy || _saving ? null : _retryCompanionRecall,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            icon: const Icon(Icons.replay),
            label: const Text('ลองทบทวนคำนี้อีกครั้ง'),
          ),
          const SizedBox(height: 8),
          TextButton(
            key: const ValueKey<String>('srs-companion-skip'),
            onPressed: _companionBusy || _saving
                ? null
                : () => setState(() {
                    _companionVisible = false;
                    _companionSkipped = true;
                  }),
            style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: const Text('ข้ามคำใบ้'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _generation++;
    unawaited(_ownerChanges?.cancel());
    _controller.dispose();
    _voiceProvider.stop();
    _voiceProvider.disposeIfOwned(_ownsVoiceProvider);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) {
    if (_contextUnavailable) {
      return Scaffold(
        appBar: AppBar(title: const Text('ทบทวนคำศัพท์')),
        body: const _SrsMessage(
          'ผู้เรียนหรือข้อมูลการฝึกเปลี่ยนแล้ว โปรดกลับไปเริ่มรอบใหม่',
          key: ValueKey<String>('srs-context-unavailable'),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isSourcePractice ? 'บัตรคำจากเนื้อหานี้' : 'ทบทวนคำที่ถึงกำหนด',
        ),
      ),
      body: FutureBuilder<QuizSession>(
        future: _load,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const _SrsMessage('เปิดข้อมูลทบทวนในเครื่องไม่สำเร็จ');
          }
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'กำลังเตรียมคำศัพท์สำหรับทบทวน',
              ),
            );
          }
          if (snapshot.data!.isEmpty) {
            return _SrsMessage(
              _isSourcePractice
                  ? 'ไม่พบคำศัพท์จากแหล่งเรียนสำหรับฝึก'
                  : 'ยังไม่มีคำศัพท์ที่ถึงกำหนดทบทวน',
            );
          }
          _session ??= snapshot.data;
          return _buildCard(context);
        },
      ),
    );
  }

  Widget _buildCard(BuildContext context) {
    final word = _currentQuestion.word;
    final typography = Theme.of(context).textTheme;
    final cardHeight = (MediaQuery.sizeOf(context).height * 0.44)
        .clamp(180.0, 400.0)
        .toDouble();
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: M3Theme.surface,
                border: Border.all(color: M3Theme.border),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _isSourcePractice ? 'ชุดคำจากเนื้อหา' : 'คิวทบทวน FSRS',
                        style: typography.titleSmall,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_currentIndex + 1}/${_session!.questions.length}',
                      style: typography.labelLarge?.copyWith(
                        color: M3Theme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: _saving || _saved || _attemptId != null ? null : _flipCard,
              child: AnimatedBuilder(
                animation: _animation,
                builder: (context, child) {
                  final angle = _animation.value * pi;
                  final front = angle < pi / 2;
                  return Transform(
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 0.001)
                      ..rotateY(angle),
                    alignment: Alignment.center,
                    child: Card(
                      margin: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                        side: const BorderSide(color: M3Theme.border),
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: cardHeight),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: front
                              ? _front(context, word)
                              : Transform(
                                  transform: Matrix4.identity()..rotateY(pi),
                                  alignment: Alignment.center,
                                  child: _back(context, word),
                                ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 20),
            if (_saving)
              const LinearProgressIndicator(
                semanticsLabel: 'กำลังบันทึกผลทบทวน',
              ),
            if (_saved) ...[
              Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _isCompatibilityDeck
                          ? 'ชุดตัวอย่างนี้ไม่บันทึกผล'
                          : 'บันทึกแล้ว',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      'ผลที่คุณเลือก: ${_submittedRating == RecallRating.again ? 'จำไม่ได้' : _submittedRating!.caption}',
                    ),
                    if (_scheduledReview case SrsSnapshot(
                      lastReviewAtUtc: final reviewed?,
                      dueAtUtc: final due?,
                      :final stability,
                    ))
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            'รอบถัดไปใน ${_reviewInterval(due.difference(reviewed))} · ความคงทน ${stability.toStringAsFixed(2)} วัน',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving || _companionBusy ? null : _nextCard,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                child: Text(
                  _currentIndex == _session!.questions.length - 1
                      ? _isSourcePractice
                            ? 'จบการฝึก'
                            : 'จบการทบทวน'
                      : 'คำถัดไป',
                ),
              ),
              if (_canUseCompanion && !_companionSkipped) ...[
                const SizedBox(height: 12),
                _companion(context, word),
              ],
            ] else if (!_saving && _isFlipped) ...[
              Text('ประเมินระดับความจำ', style: typography.titleSmall),
              const SizedBox(height: 8),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    for (final rating in RecallRating.values)
                      Expanded(
                        child: OutlinedButton(
                          key: ValueKey('recall-rating-${rating.name}'),
                          onPressed:
                              _submittedRating != null &&
                                  rating != _submittedRating
                              ? null
                              : () => _rateItem(rating),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: rating.color,
                            minimumSize: const Size(48, 64),
                            side: BorderSide(
                              color: rating.color.withValues(alpha: 0.65),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            backgroundColor: rating.color.withValues(
                              alpha: 0.10,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 2,
                              vertical: 6,
                            ),
                          ),
                          child: Column(
                            children: [
                              Text(
                                rating.label,
                                textAlign: TextAlign.center,
                                style: typography.labelSmall?.copyWith(
                                  color: rating.color,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                rating.caption,
                                textAlign: TextAlign.center,
                                style: typography.labelSmall?.copyWith(
                                  color: rating.color,
                                ),
                              ),
                              Text(
                                rating.intervalLabel,
                                textAlign: TextAlign.center,
                                style: typography.labelMedium?.copyWith(
                                  color: rating.color,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ] else if (!_saving)
              TextButton(
                onPressed: _flipCard,
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                child: const Text('ดูคำแปล'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _front(BuildContext context, QuizWord word) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _audioButton(),
        const SizedBox(height: 12),
        Text(
          word.spelling,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
      ],
    );
  }

  Widget _audioButton() => IconButton.filledTonal(
    onPressed: _playAudio,
    icon: const Icon(Icons.volume_up_outlined),
    tooltip: 'ฟังเสียง',
    style: IconButton.styleFrom(
      foregroundColor: M3Theme.primary,
      backgroundColor: M3Theme.primary.withValues(alpha: .08),
      minimumSize: const Size.square(48),
    ),
  );

  Widget _back(BuildContext context, QuizWord word) {
    final metadata = const ObjectVocabularyDatabase()
        .lookupBySpellingAndMeaning(word.spelling, word.meaning);
    final cefrWord = CefrService.defaultCefrDatabase
        .where(
          (entry) =>
              entry.word.toLowerCase() == word.spelling.toLowerCase() &&
              entry.meaning == word.meaning,
        )
        .firstOrNull;
    final partOfSpeech = word.partOfSpeech.isEmpty
        ? cefrWord?.partOfSpeech ?? ''
        : word.partOfSpeech;
    final example = _isCompatibilityDeck
        ? widget.wordList![_currentIndex]['example']
        : ScramblePromptPolicy.sentenceFor(word)?.sentence ??
              cefrWord?.exampleSentence ??
              metadata?.exampleSentence;
    final pronunciation = [
      if (metadata != null && metadata.phonetic.isNotEmpty) metadata.phonetic,
      if (partOfSpeech.isNotEmpty) partOfSpeech,
    ].join(' · ');
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _audioButton(),
        const SizedBox(height: 12),
        Text(
          word.spelling,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        if (pronunciation.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            pronunciation,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: M3Theme.muted),
          ),
        ],
        if (word.meaning.isNotEmpty) ...[
          const Divider(height: 24),
          Text(
            word.meaning,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: M3Theme.primary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
        if (example != null && example.isNotEmpty)
          Card(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('ประโยคตัวอย่าง\n$example'),
            ),
          ),
      ],
    );
  }
}

class _SrsMessage extends StatelessWidget {
  const _SrsMessage(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Semantics(
          liveRegion: true,
          child: Text(message, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}
