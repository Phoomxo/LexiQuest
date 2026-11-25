import 'package:flutter/material.dart';
import '../config/m3_theme.dart';
import '../voice/voice_models.dart';
import '../features/voice/application/voice_use_cases.dart';
import '../features/learning/application/learning_use_cases.dart';
import '../features/learning/domain/learning_models.dart';
import '../runtime/field_feature_registry.dart';
import 'quiz_screen.dart';
import 'scramble_tiles.dart';

class SentenceScrambleScreen extends StatelessWidget {
  const SentenceScrambleScreen({
    super.key,
    required this.targetSentence,
    this.translation = '',
    this.voice,
  }) : _content = null;

  SentenceScrambleScreen.fromCategory({
    super.key,
    required String categoryId,
    required String categoryName,
    required String expectedOwnerId,
    required String returnLabel,
    LearningUseCases? learning,
    FieldFeatureRegistry? featureRegistry,
  }) : _content = QuizScreen(
         categoryId: categoryId,
         categoryName: categoryName,
         expectedOwnerId: expectedOwnerId,
         promptKind: QuizPromptKind.sentenceScramble,
         learning: learning,
         featureRegistry: featureRegistry,
         returnLabel: returnLabel,
       ),
       targetSentence = '',
       translation = '',
       voice = null;

  final QuizScreen? _content;
  final String targetSentence;
  final String translation;
  final VoiceUseCases? voice;

  @override
  Widget build(BuildContext context) =>
      _content ??
      M3Theme.porcelainPage(
        (_) => _SentencePreview(
          targetSentence: targetSentence,
          translation: translation,
          voice: voice,
        ),
      );
}

class _SentencePreview extends StatefulWidget {
  final String targetSentence;
  final String translation;
  final VoiceUseCases? voice;

  const _SentencePreview({
    required this.targetSentence,
    required this.translation,
    this.voice,
  });

  @override
  State<_SentencePreview> createState() => _SentenceScrambleScreenState();
}

class _SentenceScrambleScreenState extends State<_SentencePreview> {
  late final VoiceUseCases _voiceProvider;
  bool _ownsVoiceProvider = false;
  late List<String> _originalWords;
  late List<String> _scrambledWords;
  final List<String> _userSelection = [];
  bool? _isCorrect;

  @override
  void initState() {
    super.initState();
    _voiceProvider = widget.voice ?? VoiceUseCases.createDefault();
    _ownsVoiceProvider = widget.voice == null;

    _originalWords = widget.targetSentence.trim().split(RegExp(r'\s+'));
    _scrambledWords = List<String>.from(_originalWords)..shuffle();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _playAudio();
    });
  }

  Future<void> _playAudio() async {
    try {
      await _voiceProvider.speak(
        VoiceRequest.create(
          text: widget.targetSentence,
          language: 'en',
          voiceId: 'teacher_female',
          speed: 1.0,
          mode: VoiceMode.practice,
          contentId: widget.targetSentence,
          contentType: 'sentence_scramble',
        ),
      );
    } catch (e) {
      debugPrint('Sentence audio error: $e');
    }
  }

  void _selectWord(int index) {
    setState(() {
      final word = _scrambledWords.removeAt(index);
      _userSelection.add(word);
      _isCorrect = null;
    });
  }

  void _deselectWord(int index) {
    setState(() {
      final word = _userSelection.removeAt(index);
      _scrambledWords.add(word);
      _isCorrect = null;
    });
  }

  void _checkSentence() {
    final userSentence = _userSelection.join(' ');
    setState(() {
      _isCorrect = userSentence == _originalWords.join(' ');
    });
  }

  void _reset() {
    setState(() {
      _userSelection.clear();
      _scrambledWords = List<String>.from(_originalWords)..shuffle();
      _isCorrect = null;
    });
  }

  @override
  void dispose() {
    _voiceProvider.stop();
    _voiceProvider.disposeIfOwned(_ownsVoiceProvider);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: M3Theme.appBarToolbarHeight(context),
        title: M3Theme.appBarTitle(context, 'เรียงประโยคภาษาอังกฤษ'),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20.0),
        children: [
          if (widget.translation.isNotEmpty) ...[
            Text(
              widget.translation,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: M3Theme.primary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
          ],
          IconButton(
            icon: const Icon(Icons.volume_up, size: 36, color: M3Theme.primary),
            onPressed: _playAudio,
            tooltip: 'ฟังเสียงประโยค',
          ),
          const SizedBox(height: 20),
          ScrambleRack(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('คำที่เรียงไว้'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(_userSelection.length, (index) {
                    return ActionChip(
                      label: Text(
                        _userSelection[index],
                        style: const TextStyle(fontSize: 16),
                      ),
                      onPressed: () => _deselectWord(index),
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.primaryContainer,
                    );
                  }),
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: _userSelection.isEmpty
                        ? null
                        : () => _deselectWord(_userSelection.length - 1),
                    icon: const Icon(Icons.undo),
                    label: const Text('เอาคำล่าสุดออก'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(_scrambledWords.length, (index) {
              return ChoiceChip(
                label: Text(
                  _scrambledWords[index],
                  style: const TextStyle(fontSize: 16),
                ),
                selected: false,
                onSelected: (_) => _selectWord(index),
              );
            }),
          ),
          SentenceStructureHint(sentence: widget.targetSentence),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(onPressed: _reset, child: const Text('เริ่มใหม่')),
              FilledButton(
                onPressed: _userSelection.isNotEmpty ? _checkSentence : null,
                style: FilledButton.styleFrom(backgroundColor: M3Theme.primary),
                child: const Text(
                  'ตรวจประโยค',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
          if (_isCorrect != null) ...[
            const SizedBox(height: 16),
            Text(
              _isCorrect!
                  ? 'ถูกต้อง! (Great job)'
                  : 'เรียงยังไม่ถูกต้อง ลองใหม่อีกครั้ง',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: _isCorrect! ? M3Theme.mastery : M3Theme.error,
              ),
            ),
          ],
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
