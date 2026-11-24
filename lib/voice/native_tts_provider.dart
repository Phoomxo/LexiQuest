import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';

import 'voice_models.dart';
import 'voice_provider.dart';

/// Narrow boundary over the on-device plugin for platform-free provider tests.
abstract interface class NativeTtsAdapter {
  Future<void> setLanguage(String language);

  Future<void> setSpeechRate(double rate);

  Future<void> setVolume(double volume);

  Future<void> setPitch(double pitch);

  Future<void> speak(String text);

  Future<void> stop();
}

abstract interface class OfflineTtsAdapter implements NativeTtsAdapter {
  Future<void> selectOfflineVoice(String language);
}

/// Production [NativeTtsAdapter] backed by an injected-or-default [FlutterTts].
final class FlutterTtsAdapter implements OfflineTtsAdapter {
  FlutterTtsAdapter({FlutterTts? flutterTts, this.awaitCompletion = false})
    : _flutterTts = flutterTts ?? FlutterTts();

  final FlutterTts _flutterTts;
  final bool awaitCompletion;
  Future<void>? _pendingStop;

  @override
  Future<void> setLanguage(String language) async {
    await _prepareSpeech();
    _requireAccepted(await _flutterTts.setLanguage(language));
  }

  Future<void> _prepareSpeech() async {
    if (_pendingStop case final pending?) {
      await pending.timeout(const Duration(seconds: 5));
    }
    // Set the plugin's shared mode before the provider checks cancellation.
    await _flutterTts.awaitSpeakCompletion(awaitCompletion);
  }

  @override
  Future<void> selectOfflineVoice(String language) async {
    await _prepareSpeech();
    const timeout = Duration(seconds: 3);
    final Object? voices = await _flutterTts.getVoices.timeout(timeout);
    if (voices is! List) throw _offlineVoiceUnavailable;
    final languageCode = language.split('-').first.toLowerCase();
    Map<String, String>? selected;
    for (final voice in voices) {
      if (voice case {
        'name': final String name,
        'locale': final String locale,
        'network_required': '0',
        'features': final String features,
      }) {
        if (name.trim().isEmpty ||
            features.split('\t').contains('notInstalled') ||
            locale.split('-').first.toLowerCase() != languageCode) {
          continue;
        }
        selected ??= {'name': name, 'locale': locale};
        if (locale == language) {
          selected = {'name': name, 'locale': locale};
          break;
        }
      }
    }
    if (selected == null ||
        await _flutterTts.setVoice(selected).timeout(timeout) != 1) {
      throw _offlineVoiceUnavailable;
    }
  }

  @override
  Future<void> setSpeechRate(double rate) async {
    _requireAccepted(await _flutterTts.setSpeechRate(rate));
  }

  @override
  Future<void> setVolume(double volume) async {
    _requireAccepted(await _flutterTts.setVolume(volume));
  }

  @override
  Future<void> setPitch(double pitch) async {
    _requireAccepted(await _flutterTts.setPitch(pitch));
  }

  @override
  Future<void> speak(String text) async {
    final speaking = _flutterTts.speak(text);
    if (!awaitCompletion) {
      _requireAccepted(await speaking);
      return;
    }
    try {
      _requireAccepted(await speaking.timeout(const Duration(seconds: 25)));
    } on TimeoutException {
      await stop().timeout(const Duration(seconds: 5));
      rethrow;
    }
  }

  @override
  Future<void> stop() {
    return _pendingStop ??= _stop().whenComplete(() => _pendingStop = null);
  }

  Future<void> _stop() async {
    _requireAccepted(await _flutterTts.stop());
  }

  void _requireAccepted(Object? result) {
    if (result == 0) {
      throw StateError('Native speech request was rejected');
    }
  }
}

const _nativeCancelled = VoiceFailure(
  category: VoiceFailureCategory.cancelled,
  message: 'On-device speech request was cancelled.',
);

const _nativeSynthesisFailure = VoiceFailure(
  category: VoiceFailureCategory.synthesis,
  message: 'On-device speech synthesis failed.',
);

const _offlineVoiceUnavailable = VoiceFailure(
  category: VoiceFailureCategory.modelUnavailable,
  message: 'No installed offline voice is available for this request.',
);

const _nativePlaybackFailure = VoiceFailure(
  category: VoiceFailureCategory.playback,
  message: 'On-device speech playback failed.',
);

String _languageTagFor(String language) => language == 'th' ? 'th-TH' : 'en-US';

/// Synthesizes speech through the native on-device TTS engine.
final class NativeTtsProvider implements VoiceProvider {
  NativeTtsProvider(this._adapter);

  final NativeTtsAdapter _adapter;
  int _stopGeneration = 0;

  @override
  Future<VoicePlaybackResult> speak(VoiceRequest request) async {
    final generation = _stopGeneration;
    try {
      final language = _languageTagFor(request.language);
      if (request.deviceOnly) {
        final adapter = _adapter;
        if (adapter is! OfflineTtsAdapter) throw _offlineVoiceUnavailable;
        await adapter.selectOfflineVoice(language);
      } else {
        await _adapter.setLanguage(language);
      }
      _requireCurrent(generation);
      await _adapter.setSpeechRate(request.speed / 2);
      _requireCurrent(generation);
      await _adapter.setVolume(1.0);
      _requireCurrent(generation);
      await _adapter.setPitch(1.0);
      _requireCurrent(generation);
      await _adapter.speak(request.text);
      _requireCurrent(generation);
      return VoicePlaybackResult(
        requestedEngine: request.assignedEngine ?? VoiceEngine.nativeTts,
        actualEngine: VoiceEngine.nativeTts,
        usedFallback: false,
        cacheHit: false,
      );
    } on VoiceFailure catch (failure) {
      _requireCurrent(generation);
      if (identical(failure, _offlineVoiceUnavailable)) rethrow;
      throw _nativeSynthesisFailure;
    } on Object {
      if (generation != _stopGeneration) {
        throw _nativeCancelled;
      }
      throw _nativeSynthesisFailure;
    }
  }

  void _requireCurrent(int generation) {
    if (generation != _stopGeneration) {
      throw _nativeCancelled;
    }
  }

  @override
  Future<void> stop() async {
    _stopGeneration++;
    try {
      await _adapter.stop();
    } on Object {
      throw _nativePlaybackFailure;
    }
  }
}
