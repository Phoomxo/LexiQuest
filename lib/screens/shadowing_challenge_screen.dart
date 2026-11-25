import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config/m3_theme.dart';
import '../features/learning/application/learning_use_cases.dart';
import '../features/media_practice/application/speech_practice_use_cases.dart';
import '../features/media_practice/domain/media_practice_contracts.dart';
import '../runtime/app_dependencies.dart';
import '../features/voice/application/voice_use_cases.dart';
import '../voice/voice_models.dart';
import '../widgets/adaptive_content_pane.dart';
import '../navigation/app_routes.dart';
import 'device_permission_center_screen.dart';

class ShadowingChallengeScreen extends StatefulWidget {
  const ShadowingChallengeScreen({
    super.key,
    this.referenceSentence,
    this.voice,
    this.speechPractice,
    this.learning,
    this.returnLabel,
  });

  final String? referenceSentence;
  final VoiceUseCases? voice;
  final SpeechPracticeUseCases? speechPractice;
  final LearningUseCases? learning;
  final String? returnLabel;

  @override
  State<ShadowingChallengeScreen> createState() =>
      _ShadowingChallengeScreenState();
}

class _ShadowingChallengeScreenState extends State<ShadowingChallengeScreen>
    with WidgetsBindingObserver {
  late final VoiceUseCases _voice;
  bool _ownsVoice = false;
  SpeechPracticeUseCases? _speech;
  LearningUseCases? _learning;
  String? _referenceSentence;
  String? _wordId;
  String? _sessionId;
  String? _ownerId;
  AppDependencies? _scope;
  StreamSubscription<String?>? _ownerChanges;
  bool _invalid = false;
  final _ownerValid = ValueNotifier(true);
  Future<void>? _learningLoad;
  bool _evidenceSaved = false;
  bool _answerAcknowledged = false;
  bool _savingEvidence = false;
  ({bool correct, String provenance, DateTime time})? _pendingEvidence;
  bool _listening = false;
  bool _starting = false;
  int _speechEpoch = 0;
  String _transcript = '';
  String? _error;
  TranscriptPronunciationAssessment? _assessment;
  double? _recognitionConfidence;
  final _levels = ValueNotifier<List<double>>(const []);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _voice = widget.voice ?? VoiceUseCases.createDefault();
    _ownsVoice = widget.voice == null;
    _referenceSentence = widget.referenceSentence;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppDependenciesScope.maybeOf(context);
    if (_learningLoad != null && !identical(_scope, scope)) {
      _invalidateOwner();
      return;
    }
    _scope = scope;
    _speech ??=
        widget.speechPractice ??
        AppDependenciesScope.maybeOf(context)?.speechPractice;
    _learning ??=
        widget.learning ?? AppDependenciesScope.maybeOf(context)?.learning;
    if (_referenceSentence == null && _learningLoad == null) {
      _learningLoad = _loadLocalPrompt();
    }
  }

  Future<void> _loadLocalPrompt() async {
    final learning = _learning;
    if (learning == null) {
      if (mounted) {
        setState(() => _error = 'ไม่สามารถอ่านคำศัพท์ในเครื่องได้');
      }
      return;
    }
    try {
      final owner = (await learning.owners.getOrCreateActiveOwner()).id;
      if (!mounted || _invalid) return;
      _ownerId = owner;
      _ownerChanges = _scope?.watchActiveOwnerId()?.listen((current) {
        if (current != owner) _invalidateOwner();
      }, onError: (Object _) => _invalidateOwner());
      final session = await learning.startQuiz(
        limit: 1,
        expectedOwnerId: owner,
      );
      if (!mounted || _invalid) return;
      if ((await learning.owners.getOrCreateActiveOwner()).id != owner) {
        _invalidateOwner();
        return;
      }
      if (!mounted || _invalid) return;
      if (session.isEmpty) {
        setState(() => _error = 'ยังไม่มีคำศัพท์สำหรับฝึกพูด');
        return;
      }
      setState(() {
        _sessionId = session.id;
        _wordId = session.questions.single.word.id;
        _referenceSentence = session.questions.single.word.spelling;
      });
    } catch (_) {
      if (mounted && !_invalid) {
        setState(() => _error = 'ไม่สามารถเริ่มการฝึกพูดได้');
      }
    }
  }

  void _invalidateOwner() {
    if (!mounted || _invalid) return;
    _ownerValid.value = false;
    _speechEpoch++;
    _levels.value = const [];
    setState(() {
      _invalid = true;
      _wordId = _sessionId = _ownerId = _referenceSentence = null;
      _transcript = '';
      _assessment = null;
      _recognitionConfidence = null;
      _listening = _starting = false;
      _pendingEvidence = null;
      _error = 'ผู้เรียนเปลี่ยนแล้ว กรุณากลับไปเลือกกิจกรรม';
    });
    unawaited(_speech?.cancel());
    _voice.stop().ignore();
  }

  Future<void> _playReference() async {
    final reference = _referenceSentence;
    if (reference == null) return;
    try {
      await _voice.speak(
        VoiceRequest.create(
          text: reference,
          language: 'en',
          voiceId: 'device-default',
          speed: 1,
          mode: VoiceMode.practice,
          contentId: 'shadowing:${reference.hashCode}',
          contentType: 'shadowing-reference',
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _error = 'ระบบอ่านเสียงต้นแบบไม่พร้อมใช้งาน');
    }
  }

  Future<void> _toggleListening() async {
    if (_starting || ModalRoute.isCurrentOf(context) != true) return;
    if (_listening) {
      await _speech?.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    final speech = _speech;
    if (speech == null) {
      setState(() => _error = 'ระบบรู้จำเสียงไม่พร้อมใช้งาน');
      return;
    }
    final epoch = ++_speechEpoch;
    _levels.value = const [];
    setState(() {
      _starting = true;
      _error = null;
      _transcript = '';
      _assessment = null;
      _recognitionConfidence = null;
    });
    try {
      await speech.start(
        locale: 'en-US',
        onLevel: (level) {
          if (!mounted || epoch != _speechEpoch) return;
          final samples = _levels.value;
          _levels.value = [
            ...samples.skip(samples.length >= 32 ? 1 : 0),
            level,
          ];
        },
        onEvent: (event) {
          if (!mounted || epoch != _speechEpoch) return;
          final reference = _referenceSentence;
          if (reference == null) return;
          late final TranscriptPronunciationAssessment assessment;
          try {
            assessment = speech.assess(target: reference, event: event);
          } on SpeechPracticeException catch (error) {
            setState(() {
              _listening = false;
              _assessment = null;
              _error = _failureText(error.code);
            });
            return;
          }
          setState(() {
            _transcript = event.transcript;
            _assessment = assessment;
            _recognitionConfidence = event.recognitionConfidence;
            if (event.isFinal) _listening = false;
          });
          if (event.isFinal) {
            if (_sessionId != null && !_evidenceSaved) {
              _pendingEvidence ??= (
                correct: assessment.similarityPercent >= 80,
                provenance:
                    '${event.engine}:${event.locale}:transcript-similarity-v1',
                time: event.recognizedAtUtc,
              );
              unawaited(_recordEvidence());
            }
          }
        },
        onFailure: (failure) {
          if (!mounted || epoch != _speechEpoch) return;
          setState(() {
            _listening = false;
            _assessment = null;
            _error = _failureText(failure);
          });
        },
        onStatus: (status) {
          if (mounted && epoch == _speechEpoch) {
            setState(() => _listening = status == 'listening');
          }
        },
      );
      if (mounted && epoch == _speechEpoch) {
        setState(() => _listening = speech.isListening);
      }
    } on SpeechPracticeException catch (error) {
      if (mounted && epoch == _speechEpoch) {
        setState(() => _error = _failureText(error.code));
      }
    } finally {
      if (mounted && epoch == _speechEpoch) setState(() => _starting = false);
    }
  }

  Future<void> _recordEvidence() async {
    final pending = _pendingEvidence;
    final learning = _learning;
    final sessionId = _sessionId;
    final wordId = _wordId;
    final ownerId = _ownerId;
    if (_evidenceSaved ||
        _savingEvidence ||
        pending == null ||
        learning == null ||
        sessionId == null ||
        wordId == null ||
        ownerId == null ||
        _invalid) {
      return;
    }
    setState(() {
      _savingEvidence = true;
      _error = null;
    });
    try {
      if (!_answerAcknowledged) {
        await learning.recordAnswer(
          sessionId: sessionId,
          expectedOwnerId: ownerId,
          wordId: wordId,
          promptMode: 'shadowing',
          isCorrect: pending.correct,
          attemptId: 'attempt:$sessionId:shadowing',
          occurredAtUtc: pending.time,
          responseTimeMs: null,
          attemptNumber: 1,
          providerProvenance: pending.provenance,
        );
        _answerAcknowledged = true;
      }
      if (!mounted || _invalid) return;
      await learning.finishSession(sessionId, expectedOwnerId: ownerId);
      _evidenceSaved = true;
      _pendingEvidence = null;
    } catch (_) {
      if (mounted && !_invalid) {
        setState(() => _error = 'วิเคราะห์เสียงได้แต่บันทึกประวัติไม่สำเร็จ');
      }
    } finally {
      if (mounted) setState(() => _savingEvidence = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android's own permission prompt makes the app inactive during startup.
    if ((state == AppLifecycleState.inactive && !_starting) ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_cancelForLifecycle());
    }
  }

  Future<void> _cancelForLifecycle() async {
    _speechEpoch += 1;
    _levels.value = const [];
    if (mounted) {
      setState(() {
        _starting = false;
        _listening = false;
      });
    }
    await _speech?.cancel();
  }

  @override
  void dispose() {
    _speechEpoch += 1;
    unawaited(_ownerChanges?.cancel());
    _levels.dispose();
    _ownerValid.dispose();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_speech?.cancel());
    if (_ownsVoice) {
      _voice.disposeIfOwned(true);
    } else {
      _voice.stop().ignore();
    }
    super.dispose();
  }

  Future<void> _openSilentPractice(String reference) async {
    final route = ModalRoute.of(context);
    if (_starting || _listening || route?.isCurrent != true) return;
    _voice.stop().ignore();
    await AppNavigator.pushPage<void>(
      context,
      AppPage<void>(
        name: 'practice/shadowing/no-mic',
        builder: (context) => Scaffold(
          appBar: AppBar(
            toolbarHeight: M3Theme.appBarToolbarHeight(context),
            title: M3Theme.appBarTitle(context, 'ฝึกโดยไม่ใช้ไมค์'),
          ),
          body: AdaptiveContentPane(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                ValueListenableBuilder<bool>(
                  valueListenable: _ownerValid,
                  builder: (context, valid, _) => Text(
                    valid
                        ? reference
                        : 'ผู้เรียนเปลี่ยนแล้ว กรุณากลับไปเลือกกิจกรรม',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                const SizedBox(height: 12),
                const Text('ลองอ่านประโยคออกเสียงด้วยตัวเอง'),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: const Text('กลับไปฝึกพูด'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) {
    final assessment = _assessment;
    final reference = _referenceSentence;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: M3Theme.appBarToolbarHeight(context),
        title: M3Theme.appBarTitle(context, 'ฝึกพูดตามเสียง'),
      ),
      body: AdaptiveContentPane(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (reference == null && _error == null)
                const Center(
                  child: CircularProgressIndicator(
                    semanticsLabel: 'กำลังเตรียมคำศัพท์สำหรับฝึกพูด',
                  ),
                )
              else if (reference != null)
                Card(
                  margin: EdgeInsets.zero,
                  color: const Color(0xFF172039),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.graphic_eq_rounded,
                              color: Color(0xFF76E6C5),
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'ประโยคเป้าหมาย',
                                style: TextStyle(color: Colors.white70),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          reference,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(color: Colors.white),
                        ),
                        ValueListenableBuilder<List<double>>(
                          valueListenable: _levels,
                          builder: (context, levels, _) => levels.isEmpty
                              ? const ExcludeSemantics(
                                  child: Icon(
                                    Icons.graphic_eq_rounded,
                                    color: Color(0xFF76E6C5),
                                    size: 36,
                                  ),
                                )
                              : Semantics(
                                  label: 'ความดังสัมพัทธ์จากไมโครโฟน',
                                  child: SizedBox(
                                    width: double.infinity,
                                    height: 36,
                                    child: CustomPaint(
                                      key: const ValueKey('shadowing-waveform'),
                                      painter: _LevelWaveform(levels),
                                    ),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                key: const ValueKey<String>('shadowing-play-reference'),
                onPressed: reference == null ? null : _playReference,
                icon: const Icon(Icons.volume_up_outlined),
                label: const Text('ฟังเสียงต้นแบบ (ความเร็วปกติ)'),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey<String>('shadowing-listen-button'),
                style: FilledButton.styleFrom(
                  backgroundColor: M3Theme.error,
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed:
                    reference == null || _starting || _pendingEvidence != null
                    ? null
                    : _toggleListening,
                icon: Icon(_listening ? Icons.stop : Icons.mic),
                label: Text(_listening ? 'หยุดบันทึก' : 'พูดตามประโยค'),
              ),
              if (_transcript.isNotEmpty) ...[
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('ข้อความที่ได้ยิน: $_transcript'),
                        if (assessment != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            'ผลวิเคราะห์การพูด',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Center(
                            child: CustomPaint(
                              key: const ValueKey('shadowing-radar'),
                              size: const Size(110, 87),
                              painter: _SpeechRadar(
                                assessment.similarityPercent / 100,
                                assessment.wordCoveragePercent / 100,
                                _recognitionConfidence,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'ความเหมือนของข้อความ: '
                            '${assessment.similarityPercent}%',
                          ),
                          Text(
                            'คำเป้าหมายที่ระบบฟังได้: ${assessment.wordCoveragePercent}%',
                          ),
                          const Text(
                            'เกณฑ์บันทึกคำตอบถูก: ความเหมือนของข้อความอย่างน้อย 80%',
                          ),
                          if (_recognitionConfidence case final confidence?)
                            Text(
                              'ความมั่นใจของระบบรู้จำเสียง: ${(confidence * 100).round()}%',
                            )
                          else
                            const Text(
                              'อุปกรณ์ไม่ได้ส่งค่าความมั่นใจของระบบรู้จำเสียง',
                            ),
                          Text(
                            'ใช้ระบบรู้จำเสียงของอุปกรณ์ · '
                            'ภาษาอังกฤษ (สหรัฐฯ)',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'รอบนี้ประเมินจากข้อความที่ระบบฟังได้เท่านั้น '
                            'ยังไม่ได้ประเมินเสียงสูงต่ำหรือการออกเสียงรายหน่วย',
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (assessment != null)
                  Card(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        'ฝึกต่อจากผลรอบนี้\n${_practiceTip(assessment)}',
                      ),
                    ),
                  ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    key: const ValueKey<String>('shadowing-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
                if (_pendingEvidence != null)
                  OutlinedButton.icon(
                    onPressed: _savingEvidence ? null : _recordEvidence,
                    icon: const Icon(Icons.refresh),
                    label: const Text('ลองบันทึกผลเดิมอีกครั้ง'),
                  ),
                if (_error ==
                    _failureText(
                      SpeechFailureCode.permissionPermanentlyDenied,
                    )) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => AppNavigator.pushPage<void>(
                      context,
                      AppPage<void>(
                        name: 'settings/device-permissions',
                        builder: (_) => const DevicePermissionCenterScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.settings_outlined),
                    label: const Text('เปิดศูนย์สิทธิ์อุปกรณ์'),
                  ),
                ],
                if (reference == null) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => Navigator.maybePop(context),
                    child: const Text('กลับไปเลือกกิจกรรม'),
                  ),
                ],
              ],
              if (reference != null)
                OutlinedButton(
                  onPressed: _listening || _starting
                      ? null
                      : () => _openSilentPractice(reference),
                  child: const Text('ฝึกโดยไม่ใช้ไมค์'),
                ),
              if (widget.returnLabel case final label?)
                TextButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: Text(label),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _practiceTip(TranscriptPronunciationAssessment assessment) {
    if (assessment.isExactMatch) {
      return 'ระบบจับคำได้ตรงกับประโยคต้นแบบ ลองพูดอีกครั้งโดยเว้นจังหวะตามเสียงต้นแบบ';
    }
    if (assessment.wordCoveragePercent < 100) {
      return 'ระบบจับคำในประโยคได้ ${assessment.wordCoveragePercent}% ลองฟังต้นแบบแล้วพูดเป็นช่วงสั้น ๆ ก่อนพูดทั้งประโยค';
    }
    return 'ระบบจับคำเป้าหมายได้ครบ ลองเทียบข้อความที่ได้ยินกับต้นแบบ แล้วพูดตามลำดับคำอีกครั้ง';
  }

  String _failureText(SpeechFailureCode code) => switch (code) {
    SpeechFailureCode.permissionDenied => 'ไม่ได้รับสิทธิ์ใช้ไมโครโฟน',
    SpeechFailureCode.permissionPermanentlyDenied =>
      'สิทธิ์ไมโครโฟนถูกปิดถาวร กรุณาเปิดจากการตั้งค่าระบบ',
    SpeechFailureCode.noMatch => 'ไม่ได้ยินเสียงพูดที่ชัดเจน',
    SpeechFailureCode.cancelled => 'ยกเลิกการฟังแล้ว',
    SpeechFailureCode.unavailable ||
    SpeechFailureCode.engine => 'ระบบรู้จำเสียงไม่พร้อมใช้งาน',
  };
}

class _LevelWaveform extends CustomPainter {
  const _LevelWaveform(this.levels);
  final List<double> levels;
  @override
  void paint(Canvas canvas, Size size) {
    final low = math.min(0.0, levels.reduce(math.min));
    final high = math.max(0.0, levels.reduce(math.max));
    final paint = Paint()
      ..color = const Color(0xFF76E6C5)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < levels.length; i++) {
      final amplitude = high <= low ? 0 : (levels[i] - low) / (high - low);
      final x = (i + .5) * size.width / 32;
      final dy = amplitude * (size.height - 6) / 2;
      canvas.drawLine(
        Offset(x, size.height / 2 - dy),
        Offset(x, size.height / 2 + dy),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_LevelWaveform previous) => previous.levels != levels;
}

class _SpeechRadar extends CustomPainter {
  const _SpeechRadar(this.similarity, this.coverage, this.confidence);
  final double similarity;
  final double coverage;
  final double? confidence;
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * .59);
    final vertices = [
      Offset(size.width / 2, 4),
      Offset(size.width - 5, size.height - 5),
      Offset(5, size.height - 5),
    ];
    final grid = Paint()
      ..color = M3Theme.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final scale in [.5, 1.0]) {
      canvas.drawPath(
        Path()..addPolygon([
          for (final v in vertices) Offset.lerp(center, v, scale)!,
        ], true),
        grid,
      );
    }
    final measured = <Offset>[];
    final values = [similarity, coverage, confidence];
    for (var i = 0; i < vertices.length; i++) {
      canvas.drawLine(center, vertices[i], grid);
      if (values[i] case final value?) {
        final point = Offset.lerp(center, vertices[i], value)!;
        measured.add(point);
        canvas.drawCircle(point, 3, Paint()..color = M3Theme.mastery);
      }
    }
    if (measured.length == 3) {
      canvas.drawPath(
        Path()..addPolygon(measured, true),
        Paint()..color = M3Theme.mastery.withValues(alpha: .22),
      );
    }
    canvas.drawPath(
      Path()..addPolygon(measured, measured.length == 3),
      Paint()
        ..color = M3Theme.mastery
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_SpeechRadar previous) =>
      similarity != previous.similarity ||
      coverage != previous.coverage ||
      confidence != previous.confidence;
}
