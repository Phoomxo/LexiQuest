import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../config/m3_theme.dart';
import '../features/learning/domain/arcade_result.dart';
import '../widgets/spelling_tile_field.dart';
import '../features/voice/application/voice_use_cases.dart';
import '../runtime/app_dependencies.dart';
import '../voice/voice_models.dart';
import '../widgets/adaptive_content_pane.dart';

enum _Step { listen, hint, write, miss, correct }

class DictationQuizScreen extends StatefulWidget {
  const DictationQuizScreen({
    super.key,
    required this.targetWord,
    this.meaning,
    this.partOfSpeech,
    this.categoryName,
    this.expectedOwnerId,
    this.wordId,
    this.returnLabel = 'กลับไปดูคำเดิม',
    this.onReturn,
    this.autoPlay = true,
    this.voice,
  }) : _startWithHint = false;

  const DictationQuizScreen.withHint({
    super.key,
    required this.targetWord,
    required this.meaning,
    this.partOfSpeech,
    this.returnLabel = 'กลับไปดูคำเดิม',
  }) : categoryName = null,
       expectedOwnerId = null,
       wordId = null,
       onReturn = null,
       autoPlay = false,
       voice = null,
       _startWithHint = true;

  final String targetWord;
  final String? meaning;
  final String? partOfSpeech;
  final String? categoryName;
  final String? expectedOwnerId;
  final String? wordId;
  final String returnLabel;
  final VoidCallback? onReturn;
  final bool autoPlay;
  final VoiceUseCases? voice;
  final bool _startWithHint;

  @override
  State<DictationQuizScreen> createState() => _DictationQuizScreenState();
}

class _DictationQuizScreenState extends State<DictationQuizScreen> {
  final _answer = TextEditingController();
  VoiceUseCases? _localVoice;
  _Step _step = _Step.listen;
  double? _speed;
  double? _requestedSpeed;
  int _playGeneration = 0;
  bool _mayBePlaying = false;
  bool _audioUnavailable = false;
  bool _useHint = false;
  bool _emptyAnswer = false;
  String _roundId = const Uuid().v4();
  Future<ArcadeResult?>? _lastPractice;
  String get _wordPrefix =>
      '${sha256.convert(utf8.encode(jsonEncode([widget.wordId, _target, widget.meaning])))}-';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final learning = AppDependenciesScope.maybeOf(context)?.learning;
    final owner = widget.expectedOwnerId;
    if (_lastPractice != null ||
        owner == null ||
        widget.wordId == null ||
        learning == null ||
        !learning.supportsArcadeResults) {
      return;
    }
    _lastPractice =
        Future.wait([
              for (final game in [
                ArcadeGame.dictation,
                ArcadeGame.dictationWithHelp,
              ])
                learning.latestArcadeResult(
                  expectedOwnerId: owner,
                  game: game,
                  attemptPrefix: _wordPrefix,
                ),
            ])
            .then<ArcadeResult?>((items) {
              final results = items.nonNulls.toList()
                ..sort((a, b) => b.completedAtUtc.compareTo(a.completedAtUtc));
              return results.firstOrNull;
            })
            .onError<Object>((_, _) => null);
  }

  bool _saving = false;
  bool _revealed = false;
  bool _saveFailed = false;
  String _submitted = '';

  String get _target => widget.targetWord.trim();
  bool get _station =>
      _target.toLowerCase() == 'station' && widget.meaning?.trim() == 'สถานี';
  bool get _missingStationI =>
      _target.toLowerCase() == 'station' &&
      _submitted.toLowerCase() == 'staton';
  VoiceUseCases? get _activeVoice => widget.voice ?? _localVoice;

  @override
  void initState() {
    super.initState();
    if (widget._startWithHint) {
      _useHint = true;
      _step = _Step.hint;
    }
    if (widget.autoPlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_play(1));
      });
    }
  }

  Future<void> _play(double speed) async {
    if (_speed != null || ModalRoute.isCurrentOf(context) != true) return;
    final generation = ++_playGeneration;
    setState(() {
      _speed = speed;
      _requestedSpeed = speed;
      _audioUnavailable = false;
      _mayBePlaying = true;
    });
    var failed = false;
    try {
      final voice =
          widget.voice ?? (_localVoice ??= VoiceUseCases.createOnDevice());
      await voice.speak(
        VoiceRequest.create(
          text: _target,
          language: 'en',
          voiceId: 'native-default',
          speed: speed,
          mode: VoiceMode.practice,
          contentId: _target,
          contentType: 'dictation_quiz',
        ),
      );
    } catch (_) {
      failed = true;
    }
    if (!mounted || generation != _playGeneration) return;
    setState(() {
      _speed = null;
      _audioUnavailable = failed;
    });
  }

  void _stopAudio() {
    _playGeneration++;
    _speed = null;
    if (!_mayBePlaying) return;
    _mayBePlaying = false;
    unawaited(_activeVoice?.stop().catchError((Object _) {}));
  }

  void _openHint() {
    _stopAudio();
    setState(() {
      _useHint = true;
      _step = _Step.hint;
    });
  }

  void _write() => setState(() => _step = _Step.write);

  Future<void> _submit() async {
    if (_saving ||
        _step != _Step.write ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final answer = _answer.text.trim();
    if (answer.isEmpty) {
      setState(() => _emptyAnswer = true);
      return;
    }
    FocusScope.of(context).unfocus();
    _stopAudio();
    final correct = answer.toLowerCase() == _target.toLowerCase();
    final owner = widget.expectedOwnerId;
    final learning = AppDependenciesScope.maybeOf(context)?.learning;
    if (correct && owner != null && learning?.supportsArcadeResults == true) {
      setState(() {
        _saving = true;
        _saveFailed = false;
      });
      try {
        final saved = await learning!.completeArcade(
          expectedOwnerId: owner,
          game: _useHint || _revealed
              ? ArcadeGame.dictationWithHelp
              : ArcadeGame.dictation,
          attemptId: '$_wordPrefix$_roundId',
          solved: 1,
          total: 1,
        );
        _lastPractice = Future.value(saved);
      } catch (_) {
        if (mounted) {
          setState(() {
            _saving = false;
            _saveFailed = true;
          });
        }
        return;
      }
      if (!mounted) return;
    }
    setState(() {
      _saving = false;
      _saveFailed = false;
      if (!correct) _revealed = true;
      _submitted = answer;
      _step = correct ? _Step.correct : _Step.miss;
    });
  }

  void _restart() {
    _answer.clear();
    setState(() {
      _roundId = const Uuid().v4();
      _revealed = false;
      _saveFailed = false;
      _audioUnavailable = false;
      _requestedSpeed = null;
      _useHint = widget._startWithHint;
      _emptyAnswer = false;
      _submitted = '';
      _step = _useHint ? _Step.hint : _Step.listen;
    });
  }

  @override
  void dispose() {
    _stopAudio();
    _localVoice?.disposeIfOwned(true);
    _answer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) {
    final answering =
        _step == _Step.write || (_step == _Step.listen && widget.autoPlay);
    final title = switch (_step) {
      _Step.listen => 'ฟังแล้วเขียน',
      _Step.hint => 'เขียนจากคำใบ้',
      _Step.write => 'เขียนคำตอบ',
      _Step.miss when _missingStationI => 'ยังขาดตัว i',
      _Step.miss => 'ลองตรวจตัวสะกดอีกครั้ง',
      _Step.correct => 'สะกดถูกแล้ว',
    };
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: M3Theme.appBarToolbarHeight(context),
        title: M3Theme.appBarTitle(context, title),
      ),
      body: AdaptiveContentPane(
        maxWidth: AdaptiveContentPane.formMaxWidth,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  key: ValueKey(_step),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [
                    Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        horizontalTitleGap: 12,
                        leading: const Icon(Icons.headphones_outlined),
                        title: const Text('ฟังเสียงแล้วสะกดคำศัพท์'),
                        subtitle: Text(widget.categoryName ?? 'Dictation'),
                        trailing: const Text('1/1'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ..._stepContent(context),
                    if (_lastPractice != null)
                      FutureBuilder<ArcadeResult?>(
                        future: _lastPractice,
                        builder: (context, snapshot) {
                          final previous = snapshot.data;
                          if (previous == null) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              previous.game == ArcadeGame.dictationWithHelp
                                  ? 'รอบล่าสุดของคำนี้ · ฝึกจบโดยใช้ตัวช่วย'
                                  : 'รอบล่าสุดของคำนี้ · ฝึกจบโดยไม่ใช้ตัวช่วย',
                            ),
                          );
                        },
                      ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed:
                          widget.onReturn ?? () => Navigator.maybePop(context),
                      child: Text(widget.returnLabel),
                    ),
                  ],
                ),
              ),
              if (answering)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: FilledButton(
                    onPressed: _saving ? null : _checkFromForm,
                    child: Text(_saving ? 'กำลังบันทึก' : 'ตรวจคำตอบ'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _stepContent(BuildContext context) {
    final heading = Theme.of(context).textTheme.headlineSmall;
    switch (_step) {
      case _Step.listen:
        return [
          Text(
            'ลองฟัง แล้วพิมพ์คำที่ได้ยิน',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          ..._audioButtons(),
          _wordClue(),
          if (widget.autoPlay) ..._answerForm(),
          if (!widget.autoPlay)
            FilledButton(
              onPressed: _write,
              child: const Text('ลองเขียนคำที่ได้ยิน'),
            ),
          TextButton(onPressed: _openHint, child: const Text('เปิดคำใบ้แทน')),
        ];
      case _Step.hint:
        return [
          const Text('ฝึกต่อโดยไม่เปิดเสียง'),
          const SizedBox(height: 12),
          _wordClue(),
          _hintCard(),
          const SizedBox(height: 12),
          FilledButton(onPressed: _write, child: const Text('ลองเขียนคำ')),
        ];
      case _Step.write:
        return [
          if (!_useHint) ..._audioButtons(),
          _wordClue(),
          if (_useHint) _hintCard(),
          ..._answerForm(),
          if (!_useHint)
            TextButton(onPressed: _openHint, child: const Text('เปิดคำใบ้แทน')),
        ];
      case _Step.miss:
        return [
          Text(_submitted, style: heading),
          Text(
            'เทียบกับ $_target${widget.meaning == null ? '' : ' · ${widget.meaning}'}',
          ),
          if (_missingStationI) const Text('คำว่า station ลงท้ายด้วย -tion'),
          const SizedBox(height: 12),
          FilledButton(onPressed: _write, child: const Text('แก้คำตอบ')),
        ];
      case _Step.correct:
        return [
          Text(_target, style: heading),
          if (widget.meaning case final meaning?) Text(meaning),
          if (_station) ...[
            const SizedBox(height: 12),
            const Text('Meet me at the station.'),
            const Text('มาเจอกันที่สถานีนะ'),
          ],
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _restart,
            child: Text(
              widget._startWithHint
                  ? 'ลองเขียนอีกครั้ง'
                  : 'ลองฟังคำนี้อีกครั้ง',
            ),
          ),
        ];
    }
  }

  List<Widget> _audioButtons() => [
    Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const ExcludeSemantics(
                  child: Icon(
                    Icons.graphic_eq,
                    color: M3Theme.mastery,
                    size: 36,
                  ),
                ),
                Flexible(
                  child: Badge(
                    backgroundColor:
                        M3Theme.porcelainTheme.colorScheme.secondaryContainer,
                    textColor:
                        M3Theme.porcelainTheme.colorScheme.onSecondaryContainer,
                    textStyle: M3Theme.porcelainTheme.textTheme.labelMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                    largeSize: 24,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    label: Text(_requestedSpeed == .75 ? '0.75x' : 'ปกติ'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _speed == null ? () => _play(1) : null,
                  icon: const Icon(Icons.volume_up_rounded, size: 24),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFEEF2FF),
                    foregroundColor: M3Theme.primary,
                  ),
                  label: const Text('ฟังด้วยความเร็วปกติ'),
                ),
                OutlinedButton.icon(
                  onPressed: _speed == null ? () => _play(.75) : null,
                  icon: const Icon(Icons.slow_motion_video),
                  label: const Text('ฟังช้าลง'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
    if (_speed case final speed?)
      Semantics(
        liveRegion: true,
        child: Text(
          speed == .75 ? 'กำลังเปิดเสียง 0.75 เท่า' : 'กำลังเปิดเสียง',
        ),
      ),
    if (_audioUnavailable)
      Semantics(liveRegion: true, child: const Text('ตอนนี้ฟังเสียงไม่ได้'))
    else if (_speed == null && _requestedSpeed != null)
      Text(_requestedSpeed == .75 ? 'ความเร็ว 0.75 เท่า' : 'ความเร็วปกติ'),
  ];

  Widget _wordClue() => Card(
    margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
    color: M3Theme.porcelainTheme.colorScheme.surfaceContainerLow,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.meaning case final meaning?) ...[
            const Text('ความหมายภาษาไทย'),
            Text(meaning, style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
          Text(
            [
              if (widget.partOfSpeech case final part? when part.isNotEmpty)
                part,
              '${_target.characters.length} ตัวอักษร',
            ].join(' · '),
          ),
        ],
      ),
    ),
  );

  Widget _hintCard() => Card(
    color: M3Theme.porcelainTheme.colorScheme.tertiaryContainer,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'คำใบ้ · ขึ้นต้นด้วย ${_target.characters.take(_station ? 2 : 1)}',
            style: const TextStyle(color: M3Theme.momentumInk),
          ),
          if (_station) const Text('Meet me at the ____.'),
        ],
      ),
    ),
  );

  List<Widget> _answerForm() => [
    SpellingTileField(
      cellKeyPrefix: 'dictation-letter',
      controller: _answer,
      length: _target.characters.length,
      readOnly: _saving,
      onChange: (_) {
        if (_emptyAnswer) setState(() => _emptyAnswer = false);
      },
      onSubmit: _checkFromForm,
    ),
    if (_emptyAnswer)
      Semantics(
        liveRegion: true,
        child: Text(
          'พิมพ์คำตอบก่อนตรวจ',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    if (_saveFailed)
      const Text('บันทึกรอบฝึกไม่ได้ กดตรวจคำตอบเพื่อลองอีกครั้ง'),
  ];

  void _checkFromForm() {
    if (_step == _Step.listen && widget.autoPlay) _write();
    _submit();
  }
}
