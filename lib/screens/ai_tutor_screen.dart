import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';

import '../config/m3_theme.dart';
import '../features/gemini/domain/gemini_contracts.dart';
import '../features/learning/application/learning_use_cases.dart';
import '../features/vocabulary/application/vocabulary_use_cases.dart';
import '../features/media_practice/application/speech_practice_use_cases.dart';
import '../features/media_practice/domain/media_practice_contracts.dart';
import '../runtime/app_dependencies.dart';
import '../runtime/field_feature.dart';
import '../runtime/registries/feature_registry.dart';
import '../widgets/vocabulary_lookup_card.dart';
import '../navigation/app_routes.dart';
import '../features/voice/application/voice_use_cases.dart';
import '../voice/voice_models.dart';
import '../widgets/adaptive_content_pane.dart';
import 'gemini_settings_screen.dart';
import 'choose_mode_screen.dart';
import 'quiz_screen.dart';
import 'device_permission_center_screen.dart';

final class ChatMessage {
  const ChatMessage({
    required this.sender,
    required this.text,
    required this.isUser,
    this.model,
  });

  final String sender;
  final String text;
  final bool isUser;
  final String? model;
}

final class TutorWordDraft {
  const TutorWordDraft({
    required this.controller,
    required this.ownerScope,
    required this.ownerEpoch,
    required this.text,
    this.wordId,
    this.spelling,
  });
  final GeminiTutorController controller;
  final GeminiScope ownerScope;
  final int ownerEpoch;
  final String text;
  final String? wordId;
  final String? spelling;
}

/// Holds the main-menu composer's unsent text in Flutter's OS restoration data.
class AiTutorDraftRestorationScope extends StatefulWidget {
  const AiTutorDraftRestorationScope({
    super.key,
    required this.tutor,
    required this.child,
  });

  final GeminiTutorController? tutor;
  final Widget child;

  @override
  State<AiTutorDraftRestorationScope> createState() =>
      _AiTutorDraftRestorationScopeState();
}

class _AiTutorDraftRestorationScopeState
    extends State<AiTutorDraftRestorationScope>
    with RestorationMixin {
  final _draft = RestorableStringN(null);
  StreamSubscription<int>? _invalidations;
  bool _registered = false;

  @override
  String get restorationId => 'ai-tutor-draft';

  @override
  void initState() {
    super.initState();
    _observeOwner();
  }

  @override
  void didUpdateWidget(covariant AiTutorDraftRestorationScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.tutor, oldWidget.tutor)) {
      clear();
      _observeOwner();
    }
  }

  void _observeOwner() {
    unawaited(_invalidations?.cancel());
    _invalidations = widget.tutor?.invalidations.listen(
      (_) => clear(),
      onError: (Object _) => clear(),
    );
  }

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_draft, 'unsent');
    _registered = true;
  }

  String? read(GeminiTutorController tutor, GeminiScope owner) {
    if (!_registered || !identical(tutor, widget.tutor)) return null;
    final saved = _draft.value;
    if (saved == null) return null;
    final prefix = '${_ownerBinding(owner)}:';
    if (!saved.startsWith(prefix)) {
      clear();
      return null;
    }
    final text = saved.substring(prefix.length);
    if (text.length <= 500 && text.trim().isNotEmpty) return text;
    clear();
    return null;
  }

  void write(GeminiTutorController tutor, GeminiScope owner, String text) {
    if (!_registered || !identical(tutor, widget.tutor)) return;
    _draft.value = text.length <= 500 && text.trim().isNotEmpty
        ? '${_ownerBinding(owner)}:$text'
        : null;
  }

  void clear() {
    if (_registered) _draft.value = null;
  }

  String _ownerBinding(GeminiScope scope) => sha256
      .convert(
        utf8.encode(
          jsonEncode([scope.ownerId, scope.firebaseUid, scope.isAnonymous]),
        ),
      )
      .toString();

  @override
  void dispose() {
    unawaited(_invalidations?.cancel());
    _registered = false;
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _AiTutorDraftStorage(storage: this, child: widget.child);
}

class _AiTutorDraftStorage extends InheritedWidget {
  const _AiTutorDraftStorage({required this.storage, required super.child});

  final _AiTutorDraftRestorationScopeState storage;

  @override
  bool updateShouldNotify(_AiTutorDraftStorage oldWidget) =>
      !identical(oldWidget.storage, storage);
}

class AiTutorScreen extends StatefulWidget {
  const AiTutorScreen({
    super.key,
    this.voice,
    this.geminiTutor,
    this.speechPractice,
    this.wordDraft,
    this.learning,
    this.restoreComposerDraft = false,
  });

  final VoiceUseCases? voice;
  final GeminiTutorController? geminiTutor;
  final SpeechPracticeUseCases? speechPractice;
  final TutorWordDraft? wordDraft;
  final LearningUseCases? learning;
  final bool restoreComposerDraft;

  @override
  State<AiTutorScreen> createState() => _AiTutorScreenState();
}

class _AiTutorScreenState extends State<AiTutorScreen>
    with WidgetsBindingObserver {
  late final VoiceUseCases _voiceProvider;
  bool _ownsVoiceProvider = false;
  GeminiTutorController? _tutor;
  GeminiScope? _visibleScope;
  StreamSubscription<int>? _scopeSubscription;
  SpeechPracticeUseCases? _speech;
  final TextEditingController _inputController = TextEditingController();
  final GlobalKey _composerSlot = GlobalKey();
  _AiTutorDraftRestorationScopeState? _draftStorage;
  ({GeminiScope owner, int epoch})? _verifiedDraftOwner;
  String _observedComposerText = '';
  final ScrollController _scrollController = ScrollController();
  final List<ChatMessage> _messages = [];
  GeminiCancellation? _generationCancellation;
  GeminiTutorMode _selectedMode = GeminiTutorMode.guided;
  int _sendAttempts = 0;
  bool _sending = false;
  bool _canRetry = false;
  ChatMessage? _pendingMessage;
  bool _isGenerating = false;
  bool _isListening = false;
  bool _startingSpeech = false;
  bool _hasKey = false;
  bool _providerActive = false;
  bool _shareLearningSummary = false;
  String? _error;
  int _interactionEpoch = 0;
  bool _draftHandled = false;
  bool _draftPending = false;
  bool _wordDraftNotice = false;
  TutorWordDraft? _wordTarget;
  bool _openingTargetPractice = false;
  static const _draftUnavailable =
      'เตรียมคำถามไม่ได้ กรุณาพิมพ์ใหม่ในบัญชีปัจจุบัน หรือกลับไปฝึกคำศัพท์';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _voiceProvider = widget.voice ?? VoiceUseCases.createDefault();
    _ownsVoiceProvider = widget.voice == null;
    _inputController.addListener(_onComposerChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveTutor();
  }

  @override
  void didUpdateWidget(AiTutorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.geminiTutor, widget.geminiTutor)) _resolveTutor();
  }

  void _resolveTutor() {
    final dependencies = AppDependenciesScope.maybeOf(context);
    _draftStorage = widget.restoreComposerDraft && widget.wordDraft == null
        ? context
              .dependOnInheritedWidgetOfExactType<_AiTutorDraftStorage>()
              ?.storage
        : null;
    final resolvedTutor = widget.geminiTutor ?? dependencies?.geminiTutor;
    final draft = _draftHandled ? null : widget.wordDraft;
    _draftHandled = true;
    _speech ??= widget.speechPractice ?? dependencies?.speechPractice;
    if (!identical(resolvedTutor, _tutor)) {
      _interactionEpoch += 1;
      _generationCancellation?.cancel();
      _verifiedDraftOwner = null;
      _inputController.clear();
      _messages.clear();
      _draftPending = false;
      _wordDraftNotice = false;
      _wordTarget = null;
      _pendingMessage = null;
      _canRetry = false;
      _hasKey = false;
      _providerActive = false;
      _shareLearningSummary = false;
      if (_tutor != null) unawaited(_cancelAudioForLifecycle());
      unawaited(_scopeSubscription?.cancel());
      _tutor = resolvedTutor;
      _visibleScope = resolvedTutor?.scope;
      _scopeSubscription = resolvedTutor?.invalidations.listen(
        (_) => _onScopeInvalidated(),
      );
      _draftPending = draft != null;
      unawaited(_loadKeyStatus(draft: draft));
    } else if (draft != null) {
      _error = _draftUnavailable;
    }
  }

  Future<void> _loadKeyStatus({TutorWordDraft? draft}) async {
    final tutor = _tutor;
    if (tutor == null) return;
    final epoch = _interactionEpoch;
    final scopeEpoch = tutor.epoch;
    try {
      final status = await tutor.loadSettings();
      if (_current(epoch, scopeEpoch)) {
        setState(() {
          _hasKey = status.hasKey;
          _providerActive = status.providerConsent;
          _shareLearningSummary = status.shareLearningSummary;
          _restoreComposer(tutor, scopeEpoch);
          if (draft != null && _draftPending) {
            _draftPending = false;
            if (identical(tutor, draft.controller) &&
                tutor.scope == draft.ownerScope &&
                tutor.epoch == draft.ownerEpoch &&
                draft.text.trim().isNotEmpty &&
                draft.text.length <= 500 &&
                _inputController.text.isEmpty) {
              _inputController.text = draft.text;
              _wordDraftNotice = true;
              if (draft.wordId?.trim().isNotEmpty == true &&
                  draft.spelling?.trim().isNotEmpty == true) {
                _wordTarget = draft;
              }
            } else {
              _error = _draftUnavailable;
            }
          }
        });
      }
    } on GeminiException {
      if (_current(epoch, scopeEpoch)) {
        setState(() {
          _hasKey = false;
          _draftPending = false;
          if (draft != null) _error = _draftUnavailable;
        });
      }
    }
  }

  void _restoreComposer(GeminiTutorController tutor, int epoch) {
    final storage = _draftStorage;
    final scope = tutor.scope;
    if (storage == null || scope == null || _verifiedDraftOwner != null) return;
    _verifiedDraftOwner = (owner: scope, epoch: epoch);
    final saved = storage.read(tutor, scope);
    if (_inputController.text.isNotEmpty) {
      storage.write(tutor, scope, _inputController.text);
    } else if (saved != null) {
      _inputController.value = TextEditingValue(
        text: saved,
        selection: TextSelection.collapsed(offset: saved.length),
      );
    }
  }

  void _onComposerChanged() {
    _draftPending = false;
    final text = _inputController.text;
    if (text == _observedComposerText) return;
    _observedComposerText = text;
    final verified = _verifiedDraftOwner;
    final tutor = _tutor;
    if (tutor == null ||
        verified == null ||
        verified.owner != tutor.scope ||
        verified.epoch != tutor.epoch) {
      return;
    }
    _draftStorage?.write(tutor, verified.owner, text);
  }

  Future<void> _sendQuickAction(String text, GeminiTutorMode mode) async {
    if (_sending) return;
    await _sendMessageWithMode(text, mode);
  }

  Future<void> _sendMessage() async {
    final text = _inputController.text.trim();
    if (text.isEmpty || _sending) return;
    await _sendMessageWithMode(text, _selectedMode, fromComposer: true);
  }

  Future<void> _sendMessageWithMode(
    String text,
    GeminiTutorMode mode, {
    bool fromComposer = false,
  }) async {
    final tutor = _tutor;
    if (text.isEmpty || _sending) return;
    if (text.length > 500) {
      setState(
        () => _error =
            '📝 ข้อความต้องไม่เกิน 500 ตัวอักษร (ตอนนี้ ${text.length} ตัวอักษร)',
      );
      return;
    }
    if (tutor == null) {
      setState(() => _error = '⚠️ ผู้ช่วยยังไม่พร้อมใช้งาน กรุณาตั้งค่าก่อน');
      return;
    }
    if (_wordTarget != null && _shareLearningSummary) {
      setState(
        () => _error =
            '🔒 กรุณาปิดการแชร์สรุปผลเรียนในการตั้งค่าก่อนส่งคำถามจากคำศัพท์นี้',
      );
      return;
    }
    if (!_hasKey || !_providerActive || tutor.scope == null) {
      setState(
        () => _error = _geminiFailureText(
          !_hasKey
              ? GeminiFailureCode.missingKey
              : GeminiFailureCode.consentRequired,
        ),
      );
      return;
    }
    if (_sendAttempts >= 8) {
      setState(
        () => _error = 'ครบ 8 ครั้งในรอบนี้แล้ว เริ่มรอบใหม่เพื่อถามต่อ',
      );
      return;
    }
    if (fromComposer) _draftStorage?.clear();
    final scenario = 'English practice'; // Simplified scenario
    final message = ChatMessage(sender: 'คุณ', text: text, isUser: true);
    final cancellation = GeminiCancellation();
    final epoch = ++_interactionEpoch;
    final scopeEpoch = tutor.epoch;
    _generationCancellation = cancellation;
    setState(() {
      _messages.add(message);
      _pendingMessage = message;
      _sending = true;
      _canRetry = false;
      _isListening = false;
      _startingSpeech = false;
      _isGenerating = true;
      _error = null;
    });
    _scrollToLatest();
    try {
      await _speech?.cancel();
      if (!_current(epoch, scopeEpoch)) return;
      // A screen-local attempt, not a provider receipt or a billing quota.
      setState(() => _sendAttempts += 1);
      final reply = await tutor.reply(
        scenario: scenario,
        learnerMessage: text,
        mode: mode,
        cancellation: cancellation,
      );
      if (!_current(epoch, scopeEpoch) || cancellation.isCancelled) return;
      setState(() {
        _pendingMessage = null;
        _inputController.clear();
        _messages.add(
          ChatMessage(
            sender: 'ผู้ช่วยฝึกภาษา',
            text: reply.text,
            isUser: false,
            model: reply.model,
          ),
        );
      });
      _scrollToLatest();
      if (_current(epoch, scopeEpoch)) unawaited(_speakAiResponse(reply.text));
    } on GeminiException catch (error) {
      if (_current(epoch, scopeEpoch)) {
        setState(() => _error = _geminiFailureText(error.code));
      }
    } on SpeechPracticeException catch (error) {
      if (_current(epoch, scopeEpoch)) {
        setState(() => _error = _speechFailureText(error.code));
      }
    } on Object {
      if (_current(epoch, scopeEpoch)) {
        setState(
          () => _error =
              'ระบบเสียงหรือผู้ช่วยฝึกภาษาไม่พร้อมใช้งาน ข้อมูลการเรียนในเครื่องยังใช้ได้',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          if (_current(epoch, scopeEpoch) &&
              identical(_pendingMessage, message)) {
            _messages.remove(message);
            _pendingMessage = null;
            _canRetry = true;
          }
        });
      }
      if (_current(epoch, scopeEpoch)) {
        setState(() => _isGenerating = false);
      }
      if (epoch == _interactionEpoch &&
          identical(_generationCancellation, cancellation)) {
        _generationCancellation = null;
      }
    }
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _toggleMicListening() async {
    if (_startingSpeech || _sending) return;
    final epoch = _interactionEpoch;
    final scopeEpoch = _tutor?.epoch;
    final speech = _speech;
    if (_isListening) {
      await _cancelAudioForLifecycle();
      return;
    }
    if (speech == null) {
      setState(() => _error = 'ระบบรู้จำเสียงไม่พร้อมใช้งาน');
      _scrollToLatest();
      return;
    }
    setState(() {
      _error = null;
      _startingSpeech = true;
    });
    try {
      await speech.start(
        locale: 'en-US',
        onEvent: (event) {
          if (!_current(epoch, scopeEpoch)) return;
          if (event.isFinal) {
            setState(() => _isListening = false);
            if (event.transcript.trim().isNotEmpty) {
              _inputController.text = event.transcript;
            }
          }
        },
        onFailure: (failure) {
          if (!_current(epoch, scopeEpoch)) return;
          setState(() {
            _isListening = false;
            _error = _speechFailureText(failure);
          });
          _scrollToLatest();
        },
        onStatus: (status) {
          if (_current(epoch, scopeEpoch)) {
            setState(() => _isListening = status == 'listening');
          }
        },
      );
      if (_current(epoch, scopeEpoch)) {
        setState(() => _isListening = speech.isListening);
      }
    } on SpeechPracticeException catch (error) {
      if (_current(epoch, scopeEpoch)) {
        setState(() => _error = _speechFailureText(error.code));
        _scrollToLatest();
      }
    } finally {
      if (_current(epoch, scopeEpoch)) setState(() => _startingSpeech = false);
    }
  }

  Future<void> _speakAiResponse(String text) async {
    try {
      await _voiceProvider.speak(
        VoiceRequest.create(
          text: text,
          language: 'en',
          voiceId: 'device-default',
          speed: 1,
          mode: VoiceMode.practice,
          contentId: 'gemini-tutor-response',
          contentType: 'ai_tutor',
        ),
      );
    } on Object {
      // The verified text reply remains usable when device TTS is unavailable.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_cancelAudioForLifecycle());
    }
  }

  Future<void> _cancelAudioForLifecycle() async {
    _draftPending = false;
    _interactionEpoch += 1;
    _generationCancellation?.cancel();
    _generationCancellation = null;
    if (mounted) {
      setState(() {
        if (_pendingMessage != null) {
          _messages.remove(_pendingMessage);
          _pendingMessage = null;
          _canRetry = true;
          _error = 'ยกเลิกคำขอแล้ว แก้ข้อความหรือลองส่งอีกครั้งได้';
        }
        _isListening = false;
        _startingSpeech = false;
        _isGenerating = false;
      });
    }
    await _stopAudio(reportFailure: true);
  }

  Future<void> _stopAudio({bool reportFailure = false}) async {
    final epoch = _interactionEpoch;
    final scopeEpoch = _tutor?.epoch;
    try {
      await Future.wait([
        if (_speech != null) _speech!.cancel(),
        _voiceProvider.stop(),
      ]);
    } on Object {
      if (reportFailure && _current(epoch, scopeEpoch)) {
        setState(() => _error = 'หยุดเสียงไม่สำเร็จ กรุณาลองอีกครั้ง');
      }
    }
  }

  bool _current(int epoch, int? scopeEpoch) =>
      mounted &&
      epoch == _interactionEpoch &&
      scopeEpoch == _tutor?.epoch &&
      _visibleScope == _tutor?.scope;

  void _onScopeInvalidated() {
    if (!mounted) return;
    _verifiedDraftOwner = null;
    _visibleScope = _tutor?.scope;
    unawaited(_cancelAudioForLifecycle());
    setState(() {
      _inputController.clear();
      _wordDraftNotice = false;
      _wordTarget = null;
      _messages.clear();
      _pendingMessage = null;
      _canRetry = false;
      _sendAttempts = 0;
      _hasKey = false;
      _providerActive = false;
      _shareLearningSummary = false;
      _error = widget.wordDraft == null ? null : _draftUnavailable;
    });
    unawaited(_loadKeyStatus());
  }

  Future<void> _openGeminiSettings() async {
    await _cancelAudioForLifecycle();
    if (!mounted) return;
    setState(() {
      _isListening = false;
      _isGenerating = false;
    });
    await AppNavigator.pushPage<void>(
      context,
      AppPage<void>(
        name: 'gemini/settings',
        builder: (_) => GeminiSettingsScreen(geminiTutor: _tutor),
      ),
    );
    await _loadKeyStatus();
  }

  void _startNewRound() {
    if (_sending || _startingSpeech || _isListening) return;
    _interactionEpoch += 1;
    _draftPending = false;
    _draftStorage?.clear();
    unawaited(_stopAudio(reportFailure: true));
    setState(() {
      _messages.clear();
      _wordDraftNotice = false;
      _wordTarget = null;
      _inputController.clear();
      _pendingMessage = null;
      _sendAttempts = 0;
      _canRetry = false;
      _error = null;
    });
  }

  Future<void> _openPractice() async {
    await _cancelAudioForLifecycle();
    if (!mounted) return;
    await AppNavigator.pushPage<void>(
      context,
      AppPage<void>(
        name: 'learning/modes',
        builder: (_) => const ChooseModeScreen(),
      ),
    );
  }

  Future<void> _openTargetPractice() async {
    if (_openingTargetPractice) return;
    setState(() => _openingTargetPractice = true);
    try {
      await _openTargetPracticeOnce();
    } finally {
      if (mounted) setState(() => _openingTargetPractice = false);
    }
  }

  Future<void> _openTargetPracticeOnce() async {
    final target = _wordTarget;
    final tutor = _tutor;
    final learning =
        widget.learning ?? AppDependenciesScope.maybeOf(context)?.learning;
    if (target == null || tutor == null || learning == null) return;
    await _cancelAudioForLifecycle();
    if (!mounted ||
        !identical(_wordTarget, target) ||
        !identical(tutor, target.controller) ||
        tutor.scope != target.ownerScope ||
        tutor.epoch != target.ownerEpoch) {
      return;
    }
    try {
      final owner = await learning.owners.getOrCreateActiveOwner();
      final words = owner.id == target.ownerScope.ownerId
          ? await learning.repository.listQuizWords(
              ownerId: owner.id,
              wordIds: [target.wordId!],
              limit: 1,
            )
          : const [];
      if (!mounted ||
          !identical(_wordTarget, target) ||
          !identical(tutor, target.controller) ||
          tutor.scope != target.ownerScope ||
          tutor.epoch != target.ownerEpoch) {
        return;
      }
      if (words.length != 1 ||
          words.single.id != target.wordId ||
          words.single.spelling != target.spelling) {
        setState(() {
          _wordTarget = null;
          _wordDraftNotice = false;
          _error = 'คำศัพท์เปลี่ยนแล้ว กรุณากลับไปเลือกคำจากแหล่งเรียนอีกครั้ง';
        });
        return;
      }
    } on Object {
      if (mounted && identical(_wordTarget, target)) {
        setState(
          () => _error =
              'ตรวจสอบคำศัพท์ในเครื่องไม่สำเร็จ กรุณากลับไปเลือกคำอีกครั้ง',
        );
      }
      return;
    }
    await AppNavigator.pushPage<void>(
      context,
      AppPage<void>(
        name: 'learning/source-tutor-target',
        builder: (_) => QuizScreen(
          learning: learning,
          wordIds: [target.wordId!],
          selectionMode: QuizWordSelectionMode.sourcePractice,
        ),
      ),
    );
  }

  Future<void> _showTargetDataDisclosure() => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('ข้อมูลที่ AI ใช้'),
      content: const Text(
        'เมื่อกดส่ง AI จะได้รับข้อความที่เห็นในช่องพิมพ์ สถานการณ์ และรูปแบบคำตอบเท่านั้น '
        'ชื่อไฟล์ ข้อความต้นฉบับ รหัสบัญชี รหัสคำศัพท์ และประวัติคำตอบไม่ได้ถูกส่ง',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('ปิด'),
        ),
      ],
    ),
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _interactionEpoch += 1;
    _generationCancellation?.cancel();
    unawaited(_scopeSubscription?.cancel());
    unawaited(_stopAudio());
    _scrollController.dispose();
    _inputController.dispose();
    _voiceProvider.disposeIfOwned(_ownsVoiceProvider);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: M3Theme.appBarToolbarHeight(context),
        title: M3Theme.appBarTitle(context, 'ผู้ช่วย AI'),
        actions: [
          IconButton(
            tooltip: 'ตั้งค่าผู้ช่วย AI',
            onPressed: _openGeminiSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 180;
          final composer = KeyedSubtree(
            key: _composerSlot,
            child: _buildComposer(context),
          );
          if (compact) {
            return SingleChildScrollView(
              controller: _scrollController,
              child: Column(
                children: [
                  _buildConversation(context, scrollable: false),
                  composer,
                ],
              ),
            );
          }
          return Column(
            children: [
              Expanded(child: _buildConversation(context)),
              composer,
            ],
          );
        },
      ),
    );
  }

  Widget _buildConversation(BuildContext context, {bool scrollable = true}) {
    final content = Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(12, 6, 12, 2),
          child: Card(
            child: ListTile(
              leading: Icon(Icons.auto_awesome, color: M3Theme.primary),
              title: Text('Astra Socratic Tutor'),
              subtitle: Text('ใช้คำถามชี้นำเพื่อฝึกคิดทีละขั้น'),
            ),
          ),
        ),
        if (_wordTarget != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Card(
              key: const ValueKey('ai-tutor-word-target'),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('คำที่กำลังฝึก: ${_wordTarget!.spelling}'),
                    const SizedBox(height: 4),
                    const Text(
                      'ไฟล์และข้อความต้นฉบับไม่ได้แนบ ตรวจแก้คำถามก่อนกดส่ง',
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        TextButton(
                          key: const ValueKey('ai-tutor-data-disclosure'),
                          onPressed: _showTargetDataDisclosure,
                          child: const Text('ดูข้อมูลที่ AI ใช้'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_wordDraftNotice && _wordTarget == null)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('ไฟล์และข้อความต้นฉบับไม่ได้แนบ ตรวจแก้คำถามก่อนกดส่ง'),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Icon(
                _hasKey && _providerActive
                    ? Icons.check_circle_outline
                    : Icons.info_outline,
                size: 16,
                color: _hasKey && _providerActive
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _hasKey
                      ? _providerActive
                            ? 'พร้อมใช้งาน'
                            : 'กรุณาเปิดการยินยอมในการตั้งค่า'
                      : 'ตั้งค่าผู้ช่วยก่อนเริ่มใช้งาน',
                  key: const ValueKey<String>('ai-tutor-key-status'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mode in GeminiTutorMode.values)
                ChoiceChip(
                  label: Text(
                    mode == GeminiTutorMode.guided
                        ? 'คิดทีละขั้น'
                        : 'อธิบายให้เลย',
                  ),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  visualDensity: VisualDensity.standard,
                  selected: _selectedMode == mode,
                  onSelected: _sending
                      ? null
                      : (_) => setState(() => _selectedMode = mode),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'ลองส่งแล้ว $_sendAttempts/8 ครั้งในหน้านี้',
                key: const ValueKey('ai-tutor-budget'),
              ),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _sending || _startingSpeech || _isListening
                    ? null
                    : _startNewRound,
                child: const Text('เริ่มรอบใหม่'),
              ),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _openPractice,
                child: const Text('กลับไปฝึกคำศัพท์'),
              ),
            ],
          ),
        ),
        _messages.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.chat_bubble_outline,
                        size: 40,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'พิมพ์หรือพูดภาษาอังกฤษเพื่อเริ่มฝึก',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'ลองใช้ปุ่มด่วนเหนือช่องพิมพ์เพื่อเริ่มต้น',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  final message = _messages[index];
                  final isUser = message.isUser;
                  final showTimestamp =
                      index == 0 || _messages[index - 1].isUser != isUser;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: isUser
                          ? CrossAxisAlignment.end
                          : CrossAxisAlignment.start,
                      children: [
                        if (showTimestamp)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: 4,
                              left: 12,
                              right: 12,
                            ),
                            child: Text(
                              message.sender,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                        Align(
                          alignment: isUser
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            constraints: BoxConstraints(
                              maxWidth:
                                  MediaQuery.of(context).size.width * 0.75,
                            ),
                            decoration: BoxDecoration(
                              color: isUser
                                  ? M3Theme.primary
                                  : const Color(0xFFF0FAF6),
                              border: isUser
                                  ? null
                                  : Border.all(color: const Color(0xFFBDDDD1)),
                              borderRadius: BorderRadius.only(
                                topLeft: const Radius.circular(20),
                                topRight: const Radius.circular(20),
                                bottomLeft: Radius.circular(isUser ? 20 : 4),
                                bottomRight: Radius.circular(isUser ? 4 : 20),
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  message.text,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: isUser
                                            ? Colors.white
                                            : M3Theme.ink,
                                      ),
                                ),
                                if (message.model != null) ...[
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.auto_awesome,
                                        size: 12,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                      ),
                                      Text(
                                        'ตอบโดย Gemini',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    key: const ValueKey<String>('ai-tutor-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
                if (_error ==
                    _speechFailureText(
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
              ],
            ),
          ),
        if (_isGenerating)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Expanded(
                  child: LinearProgressIndicator(
                    semanticsLabel: 'กำลังรอคำตอบจากผู้ช่วย AI',
                  ),
                ),
                TextButton(
                  onPressed: () => unawaited(_cancelAudioForLifecycle()),
                  child: const Text('ยกเลิก'),
                ),
              ],
            ),
          ),
        if (_canRetry)
          TextButton(
            onPressed: _sending ? null : _sendMessage,
            child: const Text('ลองส่งอีกครั้ง'),
          ),
      ],
    );
    return AdaptiveContentPane(
      maxWidth: AdaptiveContentPane.tutorMaxWidth,
      child: SafeArea(
        child: scrollable
            ? SingleChildScrollView(
                controller: _scrollController,
                child: content,
              )
            : content,
      ),
    );
  }

  Widget _buildComposer(BuildContext context) {
    final scope = AppDependenciesScope.maybeOf(context);
    final canLookup =
        scope?.database != null &&
        scope?.vocabulary != null &&
        scope!.features.isVisible(Feature.vocabulary) &&
        scope.fieldFeatures.isVisible(FieldFeature.vocabulary);
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AdaptiveContentPane.tutorMaxWidth,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Docked InputAccessoryView: Quick Contextual Action Chips (0px gap above composer)
              Container(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(
                    top: BorderSide(
                      color: Theme.of(
                        context,
                      ).colorScheme.outlineVariant.withValues(alpha: 0.3),
                    ),
                  ),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (_wordTarget != null) ...[
                        FilledButton.tonalIcon(
                          key: const ValueKey('ai-tutor-practice-target'),
                          label: const Text('ฝึกคำนี้'),
                          icon: const Icon(Icons.school_outlined),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: _openingTargetPractice
                              ? null
                              : _openTargetPractice,
                        ),
                        const SizedBox(width: 8),
                      ],
                      _QuickActionChip(
                        label: 'ช่วยฉันคิดทีละขั้น',
                        icon: Icons.lightbulb_outline,
                        isLoading: _sending,
                        onTap: _sending
                            ? null
                            : () => _sendQuickAction(
                                'Help me think step by step about this word',
                                GeminiTutorMode.guided,
                              ),
                      ),
                      if (canLookup) ...[
                        const SizedBox(width: 8),
                        _QuickActionChip(
                          label: 'ค้นคำในคลัง',
                          icon: Icons.menu_book_outlined,
                          isLoading: false,
                          onTap: () => _openLocalLookup(scope),
                        ),
                      ],
                      const SizedBox(width: 8),
                      _QuickActionChip(
                        label: 'ขอคำอธิบาย',
                        icon: Icons.description_outlined,
                        isLoading: _sending,
                        onTap: _sending
                            ? null
                            : () => _sendQuickAction(
                                'Explain this word directly',
                                GeminiTutorMode.direct,
                              ),
                      ),
                      const SizedBox(width: 8),
                      _QuickActionChip(
                        label: 'สร้างตัวอย่าง',
                        icon: Icons.auto_stories_outlined,
                        isLoading: _sending,
                        onTap: _sending
                            ? null
                            : () => _sendQuickAction(
                                'Give me example sentences',
                                GeminiTutorMode.direct,
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              // Text Composer
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Row(
                  children: [
                    IconButton(
                      key: const ValueKey<String>('ai-tutor-mic'),
                      tooltip: _isListening ? 'หยุดฟัง' : 'พูดภาษาอังกฤษ',
                      onPressed: _sending || _startingSpeech
                          ? null
                          : _toggleMicListening,
                      icon: Icon(_isListening ? Icons.stop : Icons.mic_none),
                    ),
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('ai-tutor-input'),
                        controller: _inputController,
                        enabled: !_sending,
                        maxLength: 500,
                        minLines: 1,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: 'ข้อความถึง AI',
                          hintText: 'พิมพ์ภาษาอังกฤษ...',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          filled: true,
                          fillColor: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerLowest,
                          counterText: '',
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                        ),
                        onSubmitted: (_) => _sendMessage(),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filled(
                      key: const ValueKey<String>('ai-tutor-send'),
                      tooltip: 'ส่ง',
                      onPressed: _sending ? null : () => _sendMessage(),
                      icon: const Icon(Icons.send_rounded, size: 20),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openLocalLookup(AppDependencies expected) async {
    final String? owner;
    try {
      owner = await expected.readActiveOwnerId();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('เปิดคลังคำศัพท์ไม่ได้ ลองอีกครั้ง')),
        );
      }
      return;
    }
    if (!mounted ||
        owner == null ||
        !identical(expected, AppDependenciesScope.maybeOf(context)) ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final changes = expected.watchActiveOwnerId();
    final vocabulary = expected.vocabulary;
    if (changes == null || vocabulary == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => StreamBuilder<String?>(
        stream: changes,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: LinearProgressIndicator(),
            );
          }
          if (snapshot.hasError ||
              snapshot.data != owner ||
              !identical(expected, AppDependenciesScope.maybeOf(context))) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text('กรุณาปิดแล้วค้นหาใหม่สำหรับผู้เรียนปัจจุบัน'),
            );
          }
          return _LocalLookupForm(vocabulary: vocabulary, owner: owner!);
        },
      ),
    );
  }

  String _geminiFailureText(GeminiFailureCode code) => switch (code) {
    GeminiFailureCode.missingKey =>
      '🔑 ยังไม่ได้ตั้งค่าผู้ช่วย กดไอคอนตั้งค่าด้านบนเพื่อเริ่มใช้งาน',
    GeminiFailureCode.consentRequired =>
      '✋ กรุณาเปิดการยินยอมในการตั้งค่าก่อนใช้งาน',
    GeminiFailureCode.invalidKey =>
      '❌ รหัสเชื่อมต่อไม่ถูกต้อง กรุณาตรวจสอบและตั้งค่าใหม่',
    GeminiFailureCode.quota => '⏰ สิทธิ์การใช้งานเต็มแล้ว ลองใหม่ในภายหลัง',
    GeminiFailureCode.offline =>
      '📡 อุปกรณ์ออฟไลน์ คุณยังฝึกคำศัพท์ในเครื่องได้ตามปกติ',
    GeminiFailureCode.timeout => '⏱️ ผู้ช่วยตอบช้าเกินไป กรุณาลองใหม่อีกครั้ง',
    GeminiFailureCode.providerUnavailable =>
      '⚠️ ผู้ช่วยไม่พร้อมใช้งานชั่วคราว ข้อมูลในเครื่องปลอดภัย',
    GeminiFailureCode.malformedResponse =>
      '🔧 คำตอบจากผู้ช่วยผิดพลาด กรุณาลองใหม่',
    GeminiFailureCode.blocked =>
      '🛡️ คำขอถูกระบบความปลอดภัยปฏิเสธ ลองถามด้วยวิธีอื่น',
    GeminiFailureCode.cancelled => '↩️ ยกเลิกคำขอแล้ว',
    GeminiFailureCode.validation =>
      '⚠️ ข้อความไม่ถูกต้องหรือยาวเกิน 500 ตัวอักษร',
    GeminiFailureCode.secureStorage =>
      '🔒 ที่จัดเก็บข้อมูลปลอดภัยไม่พร้อมใช้งาน',
  };

  String _speechFailureText(SpeechFailureCode code) => switch (code) {
    SpeechFailureCode.permissionDenied => '🎤 ไม่ได้รับสิทธิ์ใช้ไมโครโฟน',
    SpeechFailureCode.permissionPermanentlyDenied =>
      '🔒 สิทธิ์ไมโครโฟนถูกปิดถาวร กรุณาเปิดจากการตั้งค่าระบบ',
    SpeechFailureCode.noMatch =>
      '👂 ไม่ได้ยินคำพูดที่ชัดเจน ลองพูดใหม่อีกครั้ง',
    SpeechFailureCode.cancelled => '↩️ ยกเลิกการฟังแล้ว',
    SpeechFailureCode.unavailable ||
    SpeechFailureCode.engine => '⚠️ ระบบรู้จำเสียงไม่พร้อมใช้งาน',
  };
}

/// Quick Action Chip widget for Codex Advisor (Card R4)
class _LocalLookupForm extends StatefulWidget {
  const _LocalLookupForm({required this.vocabulary, required this.owner});
  final VocabularyUseCases vocabulary;
  final String owner;
  @override
  State<_LocalLookupForm> createState() => _LocalLookupFormState();
}

class _LocalLookupFormState extends State<_LocalLookupForm> {
  final _input = TextEditingController();
  String _word = '';
  void _search() {
    setState(() => _word = _input.text.trim());
    FocusScope.of(context).unfocus();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20,
      20,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 20,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'ค้นคำในคลังบนเครื่อง',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _input,
          maxLength: maxSpellingLength,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: 'คำศัพท์ภาษาอังกฤษ',
            counterText: '',
            suffixIcon: IconButton(
              tooltip: 'ค้นหาคำศัพท์',
              onPressed: _search,
              icon: const Icon(Icons.search),
            ),
          ),
          onSubmitted: (_) => _search(),
        ),
        if (_word.isNotEmpty) ...[
          const SizedBox(height: 12),
          VocabularyLookupCard(
            key: ValueKey((widget.owner, _word)),
            vocabulary: widget.vocabulary,
            owner: widget.owner,
            word: _word,
          ),
        ],
      ],
    ),
  );
}

class _QuickActionChip extends StatelessWidget {
  const _QuickActionChip({
    required this.label,
    required this.icon,
    this.onTap,
    this.isLoading = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: isLoading
          ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            )
          : Icon(icon, size: 18),
      label: Text(label),
      onPressed: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    );
  }
}
