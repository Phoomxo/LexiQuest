import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';

import '../config/m3_theme.dart';
import '../features/voice/application/voice_use_cases.dart';
import '../features/learning/application/learning_use_cases.dart';
import '../runtime/field_feature.dart';
import '../runtime/registries/feature_registry.dart';
import '../widgets/vocabulary_lookup_card.dart';
import '../navigation/app_routes.dart';
import '../runtime/app_dependencies.dart';
import '../voice/voice_models.dart';
import '../widgets/adaptive_content_pane.dart';
import 'cefr_station_exercise_screen.dart';

class CefrArticleReaderScreen extends StatefulWidget {
  const CefrArticleReaderScreen({
    super.key,
    required this.title,
    required this.content,
    required this.cefrLevel,
    this.voice,
    this.returnLabel,
    this.showStationExercise = false,
    this.onOpenNext,
    this.onReturnHome,
  });

  final String title;
  final String content;
  final String cefrLevel;
  final VoiceUseCases? voice;
  final String? returnLabel;
  final bool showStationExercise;
  final ValueChanged<BuildContext>? onOpenNext;
  final VoidCallback? onReturnHome;

  @override
  State<CefrArticleReaderScreen> createState() =>
      _CefrArticleReaderScreenState();
}

class _CefrArticleReaderScreenState extends State<CefrArticleReaderScreen> {
  AppDependencies? _scope;
  StreamSubscription<String?>? _owners;
  String? _ownerId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppDependenciesScope.maybeOf(context);
    if (!identical(scope, _scope)) {
      unawaited(_owners?.cancel());
      _scope = scope;
      _ownerId = null;
      void changed(String? owner) {
        if (mounted && identical(scope, _scope) && owner != _ownerId) {
          setState(() => _ownerId = owner);
        }
      }

      _owners = scope?.watchActiveOwnerId()?.listen(
        changed,
        onError: (Object _) => changed(null),
      );
    }
  }

  VoiceUseCases? _localVoice;
  final _lookupAnchor = GlobalKey();
  String? _selected;
  int? _selectedLine;
  bool _speaking = false;
  bool _voiceFailed = false;

  Future<bool> _speak(String text) async {
    if (_speaking) return false;
    setState(() {
      _speaking = true;
      _voiceFailed = false;
    });
    final voice =
        widget.voice ?? (_localVoice ??= VoiceUseCases.createOnDevice());
    var failed = false;
    try {
      await voice.speak(
        VoiceRequest.create(
          text: text,
          language: 'en',
          voiceId: 'native-default',
          speed: 1,
          mode: VoiceMode.practice,
          contentId: widget.cefrLevel,
          contentType: 'article_reader',
        ),
      );
    } on Object {
      failed = true;
    } finally {
      if (mounted) {
        setState(() {
          _speaking = false;
          _voiceFailed = failed;
        });
      }
    }
    return !failed;
  }

  void _tapWord(String word, String line, int lineIndex) {
    if (widget.showStationExercise && word.toLowerCase() == 'platform') {
      _openPlatform(line, lineIndex);
      return;
    }
    if (_speaking) return;
    setState(() {
      _selected = word;
      _selectedLine = lineIndex;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchor = _lookupAnchor.currentContext;
      if (anchor == null ||
          _selected != word ||
          _selectedLine != lineIndex ||
          ModalRoute.isCurrentOf(anchor) != true) {
        return;
      }
      unawaited(
        Scrollable.ensureVisible(
          anchor,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          duration: MediaQuery.disableAnimationsOf(anchor)
              ? Duration.zero
              : const Duration(milliseconds: 180),
        ),
      );
    });
    unawaited(_speak(word));
  }

  void _openPlatform([
    String line = 'They meet on the platform.',
    int? lineIndex,
  ]) {
    if (_speaking || ModalRoute.of(context)?.isCurrent != true) return;
    final index = lineIndex ?? widget.content.split('\n').lastIndexOf(line);
    setState(() {
      _selected = 'platform';
      _selectedLine = index < 0 ? null : index;
    });
    unawaited(
      AppNavigator.pushPage<void>(
        context,
        AppPage<void>(
          name: 'learning/cefr/station-word',
          builder: (_) => _PlatformInContext(line: line, speak: _speak),
        ),
      ),
    );
  }

  Future<void> _openExercise() async {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final exit = await AppNavigator.pushPage<CefrStationExit>(
      context,
      AppPage<CefrStationExit>(
        name: 'learning/cefr/station-practice',
        builder: (_) => CefrStationExerciseScreen(
          returnLabel: widget.returnLabel,
          canReturnHome: widget.onReturnHome != null,
        ),
      ),
    );
    if (!mounted) return;
    switch (exit) {
      case CefrStationExit.origin:
        await Navigator.maybePop(context);
      case CefrStationExit.home:
        widget.onReturnHome?.call();
      case null:
        break;
    }
  }

  @override
  void dispose() {
    unawaited(_owners?.cancel());
    final voice = widget.voice ?? _localVoice;
    if (voice != null) {
      unawaited(voice.stop().catchError((Object _) {}));
      voice.disposeIfOwned(widget.voice == null);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) {
    final theme = Theme.of(context);
    final lines = widget.content.split('\n');
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: M3Theme.appBarToolbarHeight(context),
        title: M3Theme.appBarTitle(context, 'บทอ่าน ${widget.cefrLevel}'),
      ),
      body: AdaptiveContentPane(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          widget.title,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      Chip(
                        label: Text(widget.cefrLevel),
                        backgroundColor: theme.colorScheme.primaryContainer,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                widget.showStationExercise
                    ? 'แตะคำเพื่อฟัง หรือเปิดความหมายของ platform'
                    : 'แตะคำเพื่อฟังและดูข้อมูลจากคลังคำศัพท์',
              ),
              Card(
                margin: const EdgeInsets.symmetric(vertical: 12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (index, line) in lines.indexed)
                        if (line.trim().isEmpty)
                          const SizedBox(height: 14)
                        else ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                for (final token in line.split(RegExp(r'\s+')))
                                  if (token.isNotEmpty)
                                    _wordTile(token, line, index),
                              ],
                            ),
                          ),
                          if (_selectedLine == index && _selected != null)
                            Padding(
                              key: _lookupAnchor,
                              padding: const EdgeInsets.only(top: 8),
                              child: _lookup(_selected!),
                            ),
                        ],
                    ],
                  ),
                ),
              ),
              if (_selectedLine == null && _selected != null)
                _lookup(_selected!),
              if (_voiceFailed)
                Semantics(
                  liveRegion: true,
                  child: const Text('เปิดเสียงไม่ได้ อ่านต่อจากข้อความได้'),
                ),
              const SizedBox(height: 16),
              if ((_scope?.learning, _ownerId) case (
                final learning?,
                final owner?,
              ))
                _ReadingCompletion(
                  key: ValueKey((owner, _documentId, learning)),
                  ownerId: owner,
                  documentId: _documentId,
                  position: widget.content
                      .split('\n')
                      .where((line) => line.trim().isNotEmpty)
                      .length,
                  learning: learning,
                ),
              if (widget.showStationExercise) ...[
                OutlinedButton(
                  onPressed: _speaking ? null : _openPlatform,
                  child: const Text('ดูความหมายของ platform'),
                ),
                FilledButton(
                  onPressed: _openExercise,
                  child: const Text('ฝึกคำจากเรื่องนี้'),
                ),
              ],
              if (widget.onOpenNext case final open?)
                OutlinedButton(
                  onPressed: () => open(context),
                  child: const Text('อ่านเรื่องนัดกันที่สถานี'),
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

  String get _documentId =>
      'cefr:${sha256.convert(utf8.encode(jsonEncode([widget.cefrLevel, widget.title, widget.content])))}';

  Widget _lookup(String word) => switch ((_scope?.vocabulary, _ownerId)) {
    (final vocabulary?, final owner?)
        when _scope!.fieldFeatures.isVisible(FieldFeature.vocabulary) &&
            _scope!.features.isVisible(Feature.vocabulary) =>
      VocabularyLookupCard(
        key: ValueKey((owner, word, vocabulary)),
        vocabulary: vocabulary,
        owner: owner,
        word: word,
        onSpeak: _speaking ? null : () => unawaited(_speak(word)),
      ),
    _ => Card(
      child: ListTile(
        title: Text('คำที่เลือก $word'),
        trailing: IconButton(
          onPressed: _speaking ? null : () => unawaited(_speak(word)),
          tooltip: 'ฟังเสียงอ่าน',
          icon: const Icon(Icons.volume_up_outlined),
        ),
      ),
    ),
  };

  Widget _wordTile(String token, String line, int index) {
    final word = token.replaceAll(RegExp(r"^[^a-zA-Z]+|[^a-zA-Z]+$"), '');
    final selected = word == _selected && index == _selectedLine;
    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: word.isEmpty || _speaking
            ? null
            : () => _tapWord(word, line, index),
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          backgroundColor: selected
              ? const Color(0xFFFFEFCA)
              : widget.showStationExercise && word.toLowerCase() == 'platform'
              ? const Color(0xFFEEF2FF)
              : null,
          foregroundColor: Theme.of(context).colorScheme.onSurface,
        ),
        child: Text(
          token,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            decoration: selected ? TextDecoration.underline : null,
            fontWeight: selected ? FontWeight.w700 : null,
          ),
        ),
      ),
    );
  }
}

class _ReadingCompletion extends StatefulWidget {
  const _ReadingCompletion({
    super.key,
    required this.learning,
    required this.ownerId,
    required this.documentId,
    required this.position,
  });
  final LearningUseCases learning;
  final String ownerId;
  final String documentId;
  final int position;
  @override
  State<_ReadingCompletion> createState() => _ReadingCompletionState();
}

class _ReadingCompletionState extends State<_ReadingCompletion> {
  late Future<bool> _completion = _read();
  bool _saving = false;
  bool _saveFailed = false;

  Future<bool> _read() async =>
      (await widget.learning.loadReadingProgress(
        documentId: widget.documentId,
        documentRevision: 1,
        expectedOwnerId: widget.ownerId,
      ))?.isCompleted ??
      false;

  Future<void> _finish() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      final completed = await _read();
      if (!mounted) return;
      if (!completed) {
        await widget.learning.saveReadingProgress(
          expectedOwnerId: widget.ownerId,
          documentId: widget.documentId,
          documentRevision: 1,
          position: widget.position,
          isCompleted: true,
        );
      }
      if (mounted) setState(() => _completion = _read());
    } catch (_) {
      if (mounted) setState(() => _saveFailed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _completion,
    builder: (context, snapshot) {
      final completed = snapshot.data == true;
      return OutlinedButton.icon(
        icon: Icon(completed ? Icons.check_circle : Icons.bookmark_outline),
        label: Text(
          completed
              ? 'อ่านจบแล้ว'
              : snapshot.hasError || _saveFailed
              ? 'ลองบันทึกการอ่านอีกครั้ง'
              : 'บันทึกว่าอ่านจบแล้ว',
        ),
        onPressed:
            completed ||
                _saving ||
                snapshot.connectionState == ConnectionState.waiting
            ? null
            : _finish,
      );
    },
  );
}

class _PlatformInContext extends StatefulWidget {
  const _PlatformInContext({required this.line, required this.speak});

  final String line;
  final Future<bool> Function(String) speak;

  @override
  State<_PlatformInContext> createState() => _PlatformInContextState();
}

class _PlatformInContextState extends State<_PlatformInContext> {
  bool _showPronunciation = false;
  bool _busy = false;
  bool _voiceFailed = false;

  Future<void> _play() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _voiceFailed = false;
    });
    final played = await widget.speak(widget.line);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _voiceFailed = !played;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      toolbarHeight: M3Theme.appBarToolbarHeight(context),
      title: M3Theme.appBarTitle(context, 'คำในบทอ่าน'),
    ),
    body: AdaptiveContentPane(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('platform', style: Theme.of(context).textTheme.headlineSmall),
            const Text('คำนาม · ชานชาลา'),
            const SizedBox(height: 16),
            Text(widget.line),
            Text(
              widget.line == 'Her friend is on platform two.'
                  ? 'เพื่อนของมินารออยู่ที่ชานชาลาสอง'
                  : 'ทั้งสองคนเจอกันที่ชานชาลา',
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : _play,
              icon: const Icon(Icons.volume_up_outlined),
              label: Text(_busy ? 'กำลังเปิดเสียง' : 'ฟังคำในประโยค'),
            ),
            TextButton(
              onPressed: () => setState(() => _showPronunciation = true),
              child: const Text('ดูคำอ่านแทน'),
            ),
            if (_voiceFailed)
              Semantics(
                liveRegion: true,
                child: const Text('เปิดเสียงไม่ได้ อ่านคำอ่านด้านล่างได้'),
              ),
            if (_showPronunciation || _voiceFailed)
              Semantics(
                liveRegion: true,
                child: const Text('แพลตฟอร์ม · เน้นพยางค์แรก'),
              ),
            OutlinedButton(
              onPressed: () => Navigator.maybePop(context),
              child: const Text('อ่านต่อที่เดิม'),
            ),
          ],
        ),
      ),
    ),
  );
}
