import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/m3_theme.dart';
import '../features/learning/application/learning_use_cases.dart';
import '../features/learning/domain/learning_models.dart';
import '../runtime/app_dependencies.dart';
import '../widgets/adaptive_content_pane.dart';
import '../widgets/astra_feedback_sheet.dart';

class DueMatchingScreen extends StatefulWidget {
  const DueMatchingScreen({super.key, required this.learning});

  final LearningUseCases learning;

  @override
  State<DueMatchingScreen> createState() => _DueMatchingScreenState();
}

class _DueMatchingScreenState extends State<DueMatchingScreen> {
  static const _initialHearts = 3;
  final _matched = <String>{};
  final _attempts = <String, int>{};
  final _responseClock = Stopwatch();
  AppDependencies? _scope;
  StreamSubscription<void>? _ownerWrites;
  bool _bound = false;
  bool _invalidated = false;
  String? _ownerId;
  ({String sessionId, List<QuizWord> words})? _round;
  QuizWord? _left;
  QuizWord? _right;
  ({String id, DateTime atUtc, int elapsedMs})? _pending;
  LearningSessionSummary? _summary;
  int _hearts = _initialHearts;
  int _committed = 0;
  bool _busy = true;
  String? _feedback;
  ({QuizWord target, QuizWord selected})? _miss;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppDependenciesScope.maybeOf(context);
    if (_bound) {
      if (!identical(_scope, scope)) _invalidate();
      return;
    }
    _bound = true;
    _scope = scope;
    _ownerWrites = scope?.watchLocalOwnerWrites()?.listen(
      (_) => _invalidate(),
      onError: (Object _) => _invalidate(),
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    _responseClock.stop();
    unawaited(_ownerWrites?.cancel());
    super.dispose();
  }

  void _invalidate() {
    if (!mounted || _invalidated) return;
    _responseClock.stop();
    setState(() {
      _invalidated = true;
      _round = null;
      _left = null;
      _right = null;
      _pending = null;
      _summary = null;
      _feedback = null;
      _miss = null;
      _busy = false;
      _error = 'บัญชีเปลี่ยนแล้ว กรุณาเปิดรอบใหม่';
    });
  }

  Future<void> _load() async {
    final learning = widget.learning;
    try {
      final owner = await learning.owners.getOrCreateActiveOwner();
      if (!mounted || _invalidated) return;
      final round = await learning.startDueMatching(expectedOwnerId: owner.id);
      if (_scope?.database != null &&
          await _scope?.readActiveOwnerId() != owner.id) {
        _invalidate();
        return;
      }
      if (!mounted || _invalidated) return;
      setState(() {
        _ownerId = owner.id;
        _round = round;
        _busy = false;
      });
      if (round != null) _responseClock.start();
    } on Object {
      if (mounted && !_invalidated) {
        setState(() {
          _error = 'เปิดรอบจับคู่ไม่สำเร็จ';
          _busy = false;
        });
      }
    }
  }

  void _select(QuizWord word, {required bool isSpelling}) {
    if (_busy || _pending != null || _matched.contains(word.id)) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _miss = null;
      if (isSpelling) {
        _left = _left == word ? null : word;
      } else {
        _right = _right == word ? null : word;
      }
    });
    if (_left != null && _right != null) unawaited(_submit());
  }

  Future<void> _submit() async {
    final round = _round;
    final left = _left;
    final right = _right;
    if (_busy || round == null || left == null || right == null) return;
    final correct = left.id == right.id;
    final number = (_attempts[left.id] ?? 0) + 1;
    final pending = _pending ??= (
      id: 'attempt:${round.sessionId}:pair:${_committed + 1}',
      atUtc: widget.learning.nowUtc().toUtc(),
      elapsedMs: _responseClock.elapsedMilliseconds,
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    final AnswerRecordResult result;
    try {
      result = await widget.learning.recordAnswer(
        sessionId: round.sessionId,
        wordId: left.id,
        promptMode: 'meaningChoice',
        isCorrect: correct,
        responseTimeMs: pending.elapsedMs,
        attemptNumber: number,
        attemptId: pending.id,
        occurredAtUtc: pending.atUtc,
        expectedOwnerId: _ownerId,
      );
    } on Object {
      if (mounted && !_invalidated) {
        setState(() {
          _error = 'บันทึกคู่นี้ไม่สำเร็จ กรุณาลองอีกครั้ง';
          _busy = false;
        });
      }
      return;
    }
    if (!mounted || _invalidated) return;
    if (correct) {
      unawaited(SystemSound.play(SystemSoundType.click));
      if (result.inserted &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android) {
        HapticFeedback.lightImpact().ignore();
      }
    } else {
      unawaited(HapticFeedback.mediumImpact());
    }
    setState(() {
      _attempts[left.id] = number;
      _committed++;
      if (correct) {
        _matched.add(left.id);
        _feedback = '${left.spelling} จับคู่กับ ${left.meaning} ถูกต้อง';
      } else {
        _hearts--;
        _miss = (target: left, selected: right);
        _feedback = 'คู่นี้ยังไม่ตรงกัน เหลือ $_hearts หัวใจ';
      }
      _left = null;
      _right = null;
      _pending = null;
      _busy = false;
      _responseClock.reset();
    });
    if (_roundOver) await _finish();
  }

  bool get _roundOver =>
      _hearts == 0 || _matched.length == _round?.words.length;

  Future<void> _finish() async {
    final round = _round;
    if (_busy || round == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _responseClock.stop();
    });
    try {
      final summary = await widget.learning.finishSession(
        round.sessionId,
        expectedOwnerId: _ownerId,
      );
      if (mounted && !_invalidated) setState(() => _summary = summary);
    } on Object {
      if (mounted && !_invalidated) {
        setState(() => _error = 'บันทึกผลรอบนี้ไม่สำเร็จ');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _column(List<QuizWord> words, {required bool isSpelling}) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(isSpelling ? 'คำอังกฤษ' : 'ความหมายไทย'),
          for (final word in words)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _card(word, isSpelling: isSpelling),
            ),
        ],
      ),
    );
  }

  Widget _card(QuizWord word, {required bool isSpelling}) {
    final selected = (isSpelling ? _left : _right) == word;
    final matched = _matched.contains(word.id);
    final wrong = (isSpelling ? _miss?.target : _miss?.selected)?.id == word.id;
    final label = isSpelling ? word.spelling : word.meaning;
    return Semantics(
      selected: selected || matched,
      value: matched
          ? 'จับคู่ถูก'
          : wrong
          ? 'จับคู่ผิด'
          : null,
      child: OutlinedButton(
        key: ValueKey('match:${isSpelling ? 'word' : 'meaning'}:${word.id}'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 52),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          elevation: matched ? 0 : 3,
          shadowColor: M3Theme.ink,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          side: BorderSide(
            color: matched
                ? M3Theme.mastery
                : wrong
                ? M3Theme.error
                : selected
                ? M3Theme.primary
                : M3Theme.border,
            width: selected ? 2 : 1,
          ),
          foregroundColor: wrong
              ? M3Theme.error
              : selected
              ? M3Theme.primary
              : M3Theme.ink,
          disabledForegroundColor: matched ? M3Theme.mastery : null,
          disabledBackgroundColor: matched ? const Color(0xFFE5F4EF) : null,
          backgroundColor: wrong
              ? M3Theme.error.withValues(alpha: .09)
              : selected
              ? M3Theme.porcelainTheme.colorScheme.primaryContainer
              : Colors.white,
        ),
        onPressed: _busy || _pending != null || matched || _roundOver
            ? null
            : () => _select(word, isSpelling: isSpelling),
        child: Text(matched ? '$label ✓' : label, textAlign: TextAlign.center),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _roundProgress(int total) => Card(
    margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Expanded(
            child: LinearProgressIndicator(
              value: _matched.length / total,
              semanticsLabel: 'จับคู่สำเร็จ ${_matched.length} จาก $total คู่',
              color: M3Theme.mastery,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const SizedBox(width: 8),
          ExcludeSemantics(child: Text('${_matched.length}/$total')),
          const SizedBox(width: 8),
          Semantics(
            label: 'เหลือ $_hearts หัวใจ',
            child: ExcludeSemantics(
              child: Row(
                children: [
                  for (var index = 0; index < _initialHearts; index++)
                    Icon(
                      index < _hearts ? Icons.favorite : Icons.favorite_border,
                      color: index < _hearts ? M3Theme.error : M3Theme.muted,
                      size: 20,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildPage(BuildContext context) {
    final words = _round?.words;
    final summary = _summary;
    final hint =
        _left ??
        words?.where((word) => !_matched.contains(word.id)).firstOrNull;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: M3Theme.appBarToolbarHeight(context),
          title: M3Theme.appBarTitle(context, 'จับคู่คำที่ถึงเวลาทบทวน'),
        ),
        body: SafeArea(
          child: AdaptiveContentPane(
            maxWidth: AdaptiveContentPane.formMaxWidth,
            child: Column(
              children: [
                if (words != null) _roundProgress(words.length),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_busy) const LinearProgressIndicator(),
                      if (words == null && !_busy && _error == null)
                        const Text(
                          'ต้องมีคำที่ถึงเวลาทบทวนต่างกันอย่างน้อย 4 คำ',
                        ),
                      if (words != null) ...[
                        if (summary == null) ...[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _column(words, isSpelling: true),
                              const SizedBox(width: 12),
                              _column([
                                ...words.skip(1),
                                words.first,
                              ], isSpelling: false),
                            ],
                          ),
                        ] else
                          const Text('บันทึกผลรอบจับคู่แล้ว'),
                      ],
                      if (_feedback case final feedback?)
                        Semantics(liveRegion: true, child: Text(feedback)),
                      if (summary == null && _miss == null && hint != null)
                        Card(
                          color: Theme.of(context).colorScheme.primaryContainer,
                          margin: const EdgeInsets.only(top: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              'ลองจับคู่ ${hint.spelling}${hint.partOfSpeech.isEmpty ? '' : ' · ${hint.partOfSpeech}'} กับความหมายที่ตรงกัน',
                            ),
                          ),
                        ),
                      if (_miss case (:final target, :final selected))
                        AstraFeedbackSheet.diagnosis(
                          targetWord: target.spelling,
                          explanation:
                              'ความหมายที่แตะเป็นของคำว่า ${selected.spelling}',
                          collocations: [
                            AstraCollocationPill(
                              phrase: '${target.spelling} (${target.meaning})',
                              note: 'คู่ที่ตรงกัน',
                            ),
                            AstraCollocationPill(
                              phrase:
                                  '${selected.spelling} (${selected.meaning})',
                              note: 'คู่คำที่สับสน',
                              isCorrect: false,
                            ),
                          ],
                        ),
                      if (_error case final error?) ...[
                        Semantics(liveRegion: true, child: Text(error)),
                        if (_pending != null)
                          FilledButton(
                            onPressed: _submit,
                            child: const Text('ลองบันทึกอีกครั้ง'),
                          )
                        else if (_roundOver && words != null)
                          FilledButton(
                            onPressed: _finish,
                            child: const Text('ลองบันทึกผลอีกครั้ง'),
                          ),
                      ],
                      const SizedBox(height: 16),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => Navigator.maybePop(context),
                        child: const Text('กลับไปเลือกเกม'),
                      ),
                    ],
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
