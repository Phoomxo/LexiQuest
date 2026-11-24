import 'dart:async';

import 'package:flutter/material.dart';

import '../config/m3_theme.dart';
import '../features/learning/application/vocabulary_assessment_use_cases.dart';
import '../features/learning/domain/vocabulary_assessment.dart';
import '../widgets/adaptive_content_pane.dart';

class VocabularyAssessmentScreen extends StatefulWidget {
  const VocabularyAssessmentScreen({
    super.key,
    required this.assessment,
    this.ownerChanges,
    this.expectedOwnerId,
  });

  final VocabularyAssessmentUseCases assessment;
  final Stream<void>? ownerChanges;
  final String? expectedOwnerId;

  @override
  State<VocabularyAssessmentScreen> createState() =>
      _VocabularyAssessmentScreenState();
}

class _VocabularyAssessmentScreenState
    extends State<VocabularyAssessmentScreen> {
  final _questionFocus = FocusNode(debugLabel: 'Assessment item');
  final _scroll = ScrollController(keepScrollOffset: false);
  StreamSubscription<void>? _ownerChanges;
  VocabularyAssessmentHistory? _history;
  VocabularyAssessmentRun? _run;
  var _generation = 0;
  var _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ownerChanges = widget.ownerChanges?.listen(
      (_) => unawaited(_load()),
      onError: (Object _) {
        if (!mounted) return;
        _generation++;
        setState(() {
          _history = null;
          _run = null;
          _busy = false;
          _error = 'เปิดแบบทดสอบไม่สำเร็จ';
        });
      },
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_ownerChanges?.cancel());
    _questionFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_generation;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _history = null;
      _run = null;
      _error = null;
      _busy = true;
    });
    try {
      final history = await widget.assessment.load(
        expectedOwnerId: widget.expectedOwnerId,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _history = history;
        _busy = false;
      });
    } on Exception {
      _loadError(generation);
    } on StateError {
      _loadError(generation);
    }
  }

  void _loadError(int generation) {
    if (!mounted || generation != _generation) return;
    setState(() {
      _busy = false;
      _error = 'เปิดแบบทดสอบไม่สำเร็จ';
    });
  }

  Future<void> _start(
    VocabularyAssessmentHistory history,
    int generation,
  ) async {
    if (!mounted || generation != _generation || _busy) return;
    await _write(() => widget.assessment.start(history.ownerId));
    if (mounted && generation == _generation && _scroll.hasClients) {
      _scroll.jumpTo(0);
    }
  }

  Future<void> _change(VocabularyAssessmentAction action) async {
    final history = _history;
    final run = _run;
    if (history == null || run == null || run.finishedAt != null || _busy) {
      return;
    }
    final generation = _generation;
    await _write(() => widget.assessment.change(history.ownerId, run, action));
    if (action is JumpToAssessmentItem && mounted && _error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation == _generation && _run != null) {
          if (_scroll.hasClients) _scroll.jumpTo(0);
          _questionFocus.requestFocus();
        }
      });
    }
  }

  Future<void> _write(
    Future<VocabularyAssessmentRun> Function() operation,
  ) async {
    final generation = _generation;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final run = await operation();
      if (!mounted || generation != _generation) return;
      setState(() {
        _run = run;
        _busy = false;
      });
    } on Exception {
      _writeError(generation);
    } on StateError {
      _writeError(generation);
    }
  }

  void _writeError(int generation) {
    if (!mounted || generation != _generation) return;
    setState(() {
      _busy = false;
      _error = 'บันทึกไม่สำเร็จ ลองอีกครั้งหรือเปิดสถานะที่บันทึกล่าสุด';
    });
  }

  Future<void> _confirmSubmit(VocabularyAssessmentRun run) async {
    final unanswered = run.items.length - run.answeredCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ส่งคำตอบและดูผล'),
        content: Text(
          unanswered == 0
              ? 'ตอบครบแล้ว หลังส่งจะกลับมาแก้คำตอบไม่ได้'
              : 'ยังไม่ตอบ $unanswered ข้อ ข้อที่เว้นจะไม่ได้คะแนน',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('กลับไปทำต่อ'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ยืนยันส่งคำตอบ'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || !identical(_run, run)) return;
    await _change(const SubmitVocabularyAssessment());
    if (mounted && _run?.finishedAt != null && _scroll.hasClients) {
      _scroll.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final run = _run;
    final history = _history;
    final generation = _generation;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: M3Theme.appBarToolbarHeight(context),
        title: M3Theme.appBarTitle(
          context,
          'แบบทดสอบวัดระดับคำศัพท์ภาษาอังกฤษ',
        ),
      ),
      bottomNavigationBar: run != null || history == null
          ? null
          : SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Align(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AdaptiveContentPane.formMaxWidth,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const ValueKey('assessment-start'),
                      onPressed: _busy
                          ? null
                          : () => _start(history, generation),
                      child: Text(
                        history.active == null
                            ? 'เริ่มแบบทดสอบ'
                            : 'ทำแบบทดสอบต่อ',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ),
            ),
      body: SafeArea(
        child: AdaptiveContentPane(
          key: ValueKey((run?.id, run?.finishedAt != null)),
          maxWidth: AdaptiveContentPane.formMaxWidth,
          child: ListView(
            key: const ValueKey('assessment-content'),
            controller: _scroll,
            padding: const EdgeInsets.all(20),
            children: [
              if (_error case final error?) ...[
                Semantics(liveRegion: true, child: Text(error)),
                TextButton(
                  onPressed: _busy ? null : _load,
                  child: const Text('เปิดสถานะที่บันทึกล่าสุด'),
                ),
                const SizedBox(height: 12),
              ],
              if (run != null && run.finishedAt != null)
                ..._report(context, run)
              else if (run != null)
                ..._questions(context, run)
              else if (history != null)
                ..._startAndHistory(context, history, generation),
              if (_busy) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _startAndHistory(
    BuildContext context,
    VocabularyAssessmentHistory history,
    int generation,
  ) => [
    Text('สำรวจคำศัพท์ 30 ข้อ', style: Theme.of(context).textTheme.titleLarge),
    const SizedBox(height: 8),
    const Text(
      'เลือกคำแปลจาก 4 ตัวเลือก ข้ามข้อและกลับมาแก้ได้ก่อนส่ง '
      'บันทึกคำตอบในเครื่อง',
    ),
    const SizedBox(height: 8),
    const Text('จับเวลาตั้งแต่เริ่มรอบ ผลใช้แนะนำการฝึกต่อ'),
    if (history.active case final active?)
      Text('บันทึกแล้ว ${active.answeredCount} จาก ${active.items.length} ข้อ'),
    if (history.completed.isNotEmpty) ...[
      const SizedBox(height: 24),
      Text('ประวัติล่าสุด', style: Theme.of(context).textTheme.titleLarge),
      for (final report in history.completed)
        ListTile(
          title: Text(
            MaterialLocalizations.of(
              context,
            ).formatShortDate(report.finishedAt!.toLocal()),
          ),
          subtitle: Text(
            '${report.result.weightedScore} จาก ${report.result.maxWeightedScore} คะแนน',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: _busy
              ? null
              : () {
                  if (!mounted || _busy || generation != _generation) {
                    return;
                  }
                  setState(() => _run = report);
                  if (_scroll.hasClients) _scroll.jumpTo(0);
                },
        ),
    ],
  ];

  List<Widget> _questions(BuildContext context, VocabularyAssessmentRun run) {
    final item = run.items[run.currentIndex];
    final selected = run.answers[run.currentIndex];
    final colors = Theme.of(context).colorScheme;
    return [
      _AssessmentClock(run: run, now: widget.assessment.now),
      const SizedBox(height: 8),
      Text('ตอบแล้ว ${run.answeredCount} จาก ${run.items.length} ข้อ'),
      const SizedBox(height: 4),
      ExcludeSemantics(
        child: LinearProgressIndicator(
          value: run.answeredCount / run.items.length,
        ),
      ),
      const SizedBox(height: 8),
      ExpansionTile(
        key: ValueKey(run.currentIndex),
        title: const Text('เลือกหมายเลขข้อ'),
        tilePadding: EdgeInsets.zero,
        children: [
          Wrap(
            children: [
              for (final (index, answer) in run.answers.indexed)
                Semantics(
                  selected: index == run.currentIndex,
                  label:
                      'ข้อ ${index + 1} ${answer == null ? 'ยังไม่ตอบ' : 'ตอบแล้ว'}',
                  child: TextButton(
                    key: ValueKey('assessment-jump-$index'),
                    onPressed: _busy
                        ? null
                        : () => _change(JumpToAssessmentItem(index)),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      backgroundColor: index == run.currentIndex
                          ? colors.primaryContainer
                          : answer == null
                          ? null
                          : colors.surfaceContainerHigh,
                      side: index == run.currentIndex
                          ? BorderSide(color: colors.primary)
                          : null,
                    ),
                    child: ExcludeSemantics(child: Text('${index + 1}')),
                  ),
                ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 16),
      Focus(
        focusNode: _questionFocus,
        child: Semantics(
          header: true,
          child: Text(
            'ข้อ ${run.currentIndex + 1} จาก ${run.items.length}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ),
      const SizedBox(height: 8),
      const Text('เลือกคำแปลที่ตรงความหมาย'),
      Text(
        item.word,
        key: const ValueKey('assessment-question-word'),
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      const SizedBox(height: 8),
      for (final (index, option) in item.options.indexed)
        ListTile(
          key: ValueKey('assessment-option-$index'),
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: Icon(
            index == selected
                ? Icons.radio_button_checked
                : Icons.radio_button_unchecked,
          ),
          selected: index == selected,
          title: Text('${'ABCD'[index]}. $option'),
          onTap: _busy
              ? null
              : () => _change(ChooseAssessmentAnswer(run.currentIndex, index)),
        ),
      const SizedBox(height: 16),
      OverflowBar(
        spacing: 8,
        overflowSpacing: 8,
        children: [
          OutlinedButton(
            onPressed: _busy || run.currentIndex == 0
                ? null
                : () => _change(JumpToAssessmentItem(run.currentIndex - 1)),
            child: const Text('ข้อก่อนหน้า'),
          ),
          FilledButton.tonal(
            onPressed: _busy || run.currentIndex == run.items.length - 1
                ? null
                : () => _change(JumpToAssessmentItem(run.currentIndex + 1)),
            child: const Text('ข้อถัดไป'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      FilledButton(
        key: const ValueKey('assessment-submit'),
        onPressed: _busy ? null : () => _confirmSubmit(run),
        child: const Text('ส่งคำตอบ'),
      ),
    ];
  }

  List<Widget> _report(BuildContext context, VocabularyAssessmentRun run) {
    final result = run.result;
    final review = result.suggestedReview;
    return [
      Text('ผลแบบทดสอบ', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      Text(
        'คะแนนถ่วงน้ำหนัก ${result.weightedScore} จาก ${result.maxWeightedScore} คะแนน',
      ),
      Text('ตอบถูก ${result.correct} จาก ${run.items.length} ข้อ'),
      Text('เว้น ${result.unanswered} ข้อ'),
      Text(
        'เวลาที่ใช้ ${_displayElapsed(run.elapsedAt(widget.assessment.now()))}',
      ),
      const SizedBox(height: 16),
      Text(
        review == null
            ? 'ลองใช้คำที่รู้ในบทอ่านหรือบทสนทนา'
            : 'แนะนำให้เริ่มทบทวนคำศัพท์กลุ่ม ${review.name.toUpperCase()}',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      for (final level in AssessmentLevel.values)
        Text(
          '${level.name.toUpperCase()} ตอบถูก ${result.correctByLevel[level]} จาก 5 ข้อ',
        ),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: _load,
        child: const Text('กลับไปที่ประวัติแบบทดสอบ'),
      ),
    ];
  }
}

class _AssessmentClock extends StatefulWidget {
  const _AssessmentClock({required this.run, required this.now});

  final VocabularyAssessmentRun run;
  final DateTime Function() now;

  @override
  State<_AssessmentClock> createState() => _AssessmentClockState();
}

class _AssessmentClockState extends State<_AssessmentClock> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = widget.run.elapsedAt(widget.now());
    return Text('เวลาที่ใช้ ${_displayElapsed(elapsed)}');
  }
}

String _displayElapsed(Duration elapsed) {
  final minutes = elapsed.inMinutes.toString().padLeft(2, '0');
  final seconds = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}
