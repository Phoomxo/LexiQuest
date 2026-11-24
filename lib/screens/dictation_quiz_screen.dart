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
  Widget build(BuildContext context) {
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
          child: ListView(
            key: ValueKey(_step),
            padding: const EdgeInsets.all(20),
            children: [
              if (widget.categoryName case final name?) ...[
                Text('$name · 1 คำ'),
                const SizedBox(height: 12),
              ],
              ..._stepContent(context),
              if (_lastPractice != null)
                FutureBuilder<ArcadeResult?>(
                  future: _lastPractice,
                  builder: (context, snapshot) {
                    final previous = snapshot.data;
                    if (previous == null) return const SizedBox.shrink();
                    return Text(
                      previous.game == ArcadeGame.dictationWithHelp
                          ? 'รอบล่าสุดของคำนี้ · ฝึกจบโดยใช้ตัวช่วย'
                          : 'รอบล่าสุดของคำนี้ · ฝึกจบโดยไม่ใช้ตัวช่วย',
                    );
                  },
                ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: widget.onReturn ?? () => Navigator.maybePop(context),
                child: Text(widget.returnLabel),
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
          const Text('ลองฟัง แล้วพิมพ์คำที่ได้ยิน'),
          const SizedBox(height: 12),
          ..._audioButtons(),
          FilledButton(
            onPressed: _write,
            child: const Text('ลองเขียนคำที่ได้ยิน'),
          ),
          TextButton(onPressed: _openHint, child: const Text('เปิดคำใบ้แทน')),
          if (widget.autoPlay) ..._answerForm(),
        ];
      case _Step.hint:
        return [
          const Text('ฝึกต่อโดยไม่เปิดเสียง'),
          const SizedBox(height: 12),
          if (widget.meaning case final meaning?) Text(meaning, style: heading),
          if (widget.partOfSpeech case final part?) Text(part),
          if (_target.characters.length > 1)
            Text('ขึ้นต้นด้วย ${_target.characters.take(_station ? 2 : 1)}'),
          if (_station) ...[
            const SizedBox(height: 12),
            const Text('Meet me at the ____.'),
          ],
          const SizedBox(height: 12),
          FilledButton(onPressed: _write, child: const Text('ลองเขียนคำ')),
        ];
      case _Step.write:
        return [
          if (!_useHint) ..._audioButtons(),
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
    FilledButton.tonalIcon(
      onPressed: _speed == null ? () => _play(1) : null,
      icon: const Icon(Icons.volume_up_rounded, size: 26),
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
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
    FilledButton(
      onPressed: _saving ? null : _checkFromForm,
      child: Text(_saving ? 'กำลังบันทึก' : 'ตรวจคำตอบ'),
    ),
  ];

  void _checkFromForm() {
    if (_step == _Step.listen && widget.autoPlay) _write();
    _submit();
  }
}
