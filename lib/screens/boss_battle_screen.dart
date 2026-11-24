import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../config/m3_theme.dart';
import '../features/learning/domain/arcade_result.dart';
import '../features/vocabulary/application/vocabulary_use_cases.dart';
import '../navigation/app_routes.dart';
import '../runtime/app_dependencies.dart';
import '../runtime/field_feature.dart';
import '../runtime/registries/feature_registry.dart';
import '../widgets/adaptive_content_pane.dart';
import '../widgets/khao_manee_portrait.dart';
import 'result_screen.dart';

/// One native editable for IME, selection and accessibility, backed by cells
/// spaced at the same advance as its monospace letters.
class _SpellEntry extends StatelessWidget {
  const _SpellEntry({
    required this.controller,
    required this.length,
    required this.onSubmit,
    required this.onChange,
  });
  final TextEditingController controller;
  final int length;
  final VoidCallback onSubmit;
  final ValueChanged<String> onChange;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final scaler = MediaQuery.textScalerOf(context);
      const style = TextStyle(
        fontFamily: 'monospace',
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: M3Theme.primary,
      );
      final measure = TextPainter(
        text: const TextSpan(text: 'M', style: style),
        textScaler: scaler,
        textDirection: TextDirection.ltr,
      )..layout();
      final glyph = measure.width;
      measure.dispose();
      final cellWidth = bounds.maxWidth / length;
      return ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          final showCells =
              cellWidth >= glyph + 4 && value.text.length <= length;
          return Semantics(
            label: 'สะกดคำตอบ $length ตัวอักษร',
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (showCells)
                  Positioned.fill(
                    child: ExcludeSemantics(
                      child: Row(
                        children: [
                          for (var i = 0; i < length; i++)
                            Expanded(
                              child: Container(
                                key: ValueKey('boss-letter-$i'),
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: i < value.text.length
                                      ? const Color(0xFFEEF2FF)
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: i == value.selection.extentOffset
                                        ? M3Theme.primary
                                        : M3Theme.border,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                TextField(
                  controller: controller,
                  textDirection: TextDirection.ltr,
                  style: style.copyWith(
                    letterSpacing: showCells ? cellWidth - glyph : 0,
                  ),
                  maxLength: maxSpellingLength,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => onSubmit(),
                  onChanged: onChange,
                  decoration: InputDecoration(
                    filled: !showCells,
                    counterText: '',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    border: showCells
                        ? InputBorder.none
                        : const OutlineInputBorder(),
                    enabledBorder: showCells ? InputBorder.none : null,
                    focusedBorder: showCells ? InputBorder.none : null,
                    constraints: const BoxConstraints(minHeight: 48),
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

const _stageWords = <BossSpellingWord>[
  (
    word: 'ephemeral',
    meaning: 'ชั่วคราว',
    typo: 'ephemral',
    hint: 'หลังตัว m ยังมีตัว e',
    partOfSpeech: null,
    example: null,
    exampleMeaning: null,
  ),
  (
    word: 'meticulous',
    meaning: 'พิถีพิถัน',
    typo: 'meticulus',
    hint: 'ช่วงท้ายสะกดว่า -lous',
    partOfSpeech: null,
    example: null,
    exampleMeaning: null,
  ),
  (
    word: 'sustainable',
    meaning: 'ยั่งยืน',
    typo: 'sustainble',
    hint: 'สะกดส่วนท้ายว่า -able',
    partOfSpeech: 'คำคุณศัพท์',
    example: 'We need sustainable energy.',
    exampleMeaning: 'เราต้องการพลังงานที่ยั่งยืน',
  ),
];

class BossBattleScreen extends StatefulWidget {
  const BossBattleScreen({
    super.key,
    required this.onChooseGame,
    this.onReturnPractice,
  });

  final VoidCallback onChooseGame;
  final VoidCallback? onReturnPractice;

  @override
  State<BossBattleScreen> createState() => _BossBattleScreenState();
}

class _BossBattleScreenState extends State<BossBattleScreen> {
  final _roundId = const Uuid().v4();
  AppDependencies? _scope;
  bool _bound = false;
  bool _invalid = false;
  bool _saving = false;
  String? _ownerId;
  StreamSubscription<void>? _ownerWrites;
  ArcadeResult? _previousResult;
  String? _saveError;
  Future<void>? _initialLoad;
  final _answer = TextEditingController();
  final _passedWords = <BossSpellingWord>[];
  String? _submitted;
  bool _needsAnswer = false;
  bool _confirmingExit = false;
  bool _finished = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppDependenciesScope.maybeOf(context);
    if (_bound) {
      if (!identical(scope, _scope)) _invalidate();
      return;
    }
    _bound = true;
    _scope = scope;
    if (scope != null) _initialLoad = _loadRound(scope);
  }

  bool _canRecord(AppDependencies scope) =>
      scope.learning?.supportsArcadeResults == true &&
      scope.fieldFeatures.isVisible(FieldFeature.quiz) &&
      scope.fieldFeatures.isVisible(FieldFeature.vocabulary) &&
      scope.features.isVisible(Feature.quiz) &&
      scope.features.isVisible(Feature.vocabulary);

  void _invalidate() {
    if (!mounted || _invalid) return;
    setState(() {
      _invalid = true;
      _previousResult = null;
      _answer.clear();
    });
  }

  Future<void> _loadRound(AppDependencies scope) async {
    if (!_canRecord(scope)) {
      _invalidate();
      return;
    }
    try {
      final learning = scope.learning!;
      final owner = await learning.owners.getOrCreateActiveOwner();
      if (!mounted || _invalid) return;
      _ownerId = owner.id;
      _ownerWrites = scope.watchLocalOwnerWrites()?.listen(
        (_) => _invalidate(),
        onError: (Object _) => _invalidate(),
      );
      final previous = await learning.latestArcadeResult(
        expectedOwnerId: owner.id,
        game: ArcadeGame.bossSpelling,
      );
      if (mounted && !_invalid) setState(() => _previousResult = previous);
    } on Object {
      _invalidate();
    }
  }

  Future<void> _submit() async {
    if (_finished ||
        _saving ||
        _invalid ||
        (_scope != null && _ownerId == null) ||
        _submitted != null ||
        _confirmingExit ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final answer = _answer.text.trim();
    if (answer.isEmpty) {
      setState(() => _needsAnswer = true);
      return;
    }
    final prompt = _stageWords[_passedWords.length];
    FocusScope.of(context).unfocus();
    if (answer.toLowerCase() != prompt.word) {
      setState(() => _submitted = answer);
      return;
    }
    final isLast = _passedWords.length + 1 == _stageWords.length;
    final scope = _scope;
    if (isLast && scope != null) {
      setState(() {
        _saving = true;
        _saveError = null;
      });
      try {
        await _initialLoad;
        if (!mounted || _invalid || !_canRecord(scope)) return;
        await scope.learning!.completeArcade(
          expectedOwnerId: _ownerId!,
          game: ArcadeGame.bossSpelling,
          attemptId: _roundId,
          solved: _stageWords.length,
          total: _stageWords.length,
        );
        if (!mounted || _invalid || ModalRoute.isCurrentOf(context) != true) {
          return;
        }
      } on Object {
        if (mounted && !_invalid) {
          setState(
            () => _saveError =
                'บันทึกผลด่านไม่สำเร็จ แตะส่งคำตอบเพื่อลองอีกครั้ง',
          );
        }
        return;
      } finally {
        if (mounted) setState(() => _saving = false);
      }
    }
    setState(() {
      _passedWords.add(prompt);
      _answer.clear();
      _needsAnswer = false;
      _finished = _passedWords.length == _stageWords.length;
    });
    if (!_finished) return;
    final passedWords = List<BossSpellingWord>.unmodifiable(_passedWords);
    final onChooseGame = widget.onChooseGame;
    final onReturnPractice = widget.onReturnPractice;
    AppNavigator.pushPage<void>(
      context,
      AppPage<void>(
        name: 'learning/spelling-result',
        builder: (_) => ResultScreen(
          passedWords: passedWords,
          onChooseGame: onChooseGame,
          onReturnPractice: onReturnPractice,
        ),
      ),
      replace: true,
    );
  }

  Future<void> _requestExit(BuildContext pageContext) async {
    if (_confirmingExit ||
        _saving ||
        _finished ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    setState(() => _confirmingExit = true);
    FocusScope.of(context).unfocus();
    final exit = await showDialog<bool>(
      context: pageContext,
      builder: (context) => AlertDialog(
        title: const Text('จะออกจากด่านไหม'),
        content: const Text('รอบนี้ยังเล่นไม่จบ ครั้งหน้าจะเริ่มที่คำแรก'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('เล่นคำเดิมต่อ'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('ออกไปเลือกเกม'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    setState(() => _confirmingExit = false);
    if (exit == true) widget.onChooseGame();
  }

  @override
  void dispose() {
    unawaited(_ownerWrites?.cancel());
    _answer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) {
    if (_invalid) {
      return Scaffold(
        appBar: AppBar(title: const Text('ด่านสะกดคำ')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'เปิดผลด่านของผู้เรียนไม่สำเร็จ กรุณากลับไปเปิดใหม่',
                textAlign: TextAlign.center,
              ),
              TextButton(
                onPressed: widget.onChooseGame,
                child: const Text('เลือกเกมอื่น'),
              ),
            ],
          ),
        ),
      );
    }
    if (_scope != null && _ownerId == null) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(
            semanticsLabel: 'กำลังเปิดด่านสะกดคำ',
          ),
        ),
      );
    }
    final count = _passedWords.length;
    final total = _stageWords.length;
    final health = (100 - count * 35).clamp(0, 100);
    final question = _stageWords[count.clamp(0, total - 1)];
    final submitted = _submitted;
    final theme = Theme.of(context);
    return PopScope<void>(
      canPop: _finished,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestExit(context);
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: M3Theme.appBarToolbarHeight(context),
          title: M3Theme.appBarTitle(
            context,
            submitted == null ? 'ด่านสะกดคำ' : 'ลองตรวจตัวสะกด',
          ),
        ),
        body: AdaptiveContentPane(
          maxWidth: AdaptiveContentPane.formMaxWidth,
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                Card(
                  color: const Color(0xFF1E1B4B),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: DefaultTextStyle(
                      style: theme.textTheme.titleSmall!.copyWith(
                        color: Colors.white,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Vocab Golem',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: health / 100,
                            minHeight: 14,
                            borderRadius: BorderRadius.circular(8),
                            color: M3Theme.error,
                            backgroundColor: Colors.white24,
                            semanticsLabel: 'พลังของ Vocab Golem',
                          ),
                          Text(
                            'พลังคู่ต่อสู้ $health',
                            textAlign: TextAlign.end,
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              const Flexible(
                                child: Column(
                                  children: [
                                    CircleAvatar(
                                      radius: 30,
                                      backgroundColor: Color(0xFFDFE7FF),
                                      child: CustomPaint(
                                        size: Size.square(60),
                                        painter: KhaoManeePortrait(
                                          collar: false,
                                        ),
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text('ขาวมณี', textAlign: TextAlign.center),
                                  ],
                                ),
                              ),
                              const Text(
                                '⚡ VS',
                                style: TextStyle(
                                  color: M3Theme.momentum,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const Flexible(
                                child: Column(
                                  children: [
                                    CircleAvatar(
                                      radius: 32,
                                      backgroundColor: Color(0xFF4C1D95),
                                      child: Text(
                                        '🗿',
                                        semanticsLabel: 'โกเลมศิลา',
                                        style: TextStyle(fontSize: 30),
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'Boss Golem',
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Semantics(
                  liveRegion: true,
                  child: Text('ผ่านแล้ว $count จาก $total คำ'),
                ),
                if (!_finished) ...[
                  const SizedBox(height: 6),
                  if (submitted == null) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'คำที่ ${count + 1} จาก $total',
                              style: theme.textTheme.labelMedium,
                            ),
                            Text(
                              question.meaning,
                              style: theme.textTheme.titleLarge,
                            ),
                            Text(
                              'เขียนเป็นภาษาอังกฤษ · ${question.word.length} ตัวอักษร',
                            ),
                            Text(
                              'สะกดถูก ลดพลังบอส ${health.clamp(0, 35)} HP',
                              style: const TextStyle(color: M3Theme.error),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _SpellEntry(
                      controller: _answer,
                      length: question.word.length,
                      onSubmit: _submit,
                      onChange: (_) {
                        if (_needsAnswer) setState(() => _needsAnswer = false);
                      },
                    ),
                    if (_needsAnswer)
                      const Text(
                        'พิมพ์คำตอบก่อนส่ง',
                        style: TextStyle(color: M3Theme.error),
                      ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _saving ? null : _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: M3Theme.error,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: const Icon(Icons.bolt),
                      label: const Text('ส่งคำตอบ'),
                    ),
                  ] else ...[
                    const Text('คำที่ส่ง'),
                    Text(submitted, style: theme.textTheme.headlineSmall),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        submitted.toLowerCase() == question.typo
                            ? question.hint
                            : 'ตรวจตัวสะกด เทียบกับ ${question.word}',
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => setState(() => _submitted = null),
                      child: const Text('แก้คำตอบ'),
                    ),
                  ],
                  if (_saving) const Text('กำลังบันทึกผลด่าน'),
                  if (_saveError case final message?)
                    Semantics(liveRegion: true, child: Text(message)),
                  TextButton(
                    onPressed: () => _requestExit(context),
                    child: const Text('ออกจากด่าน'),
                  ),
                ],
                if (_previousResult case final previous?)
                  Text(
                    'ผลด่านล่าสุด · สะกดผ่าน ${previous.solved}/${previous.total} คำ',
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
