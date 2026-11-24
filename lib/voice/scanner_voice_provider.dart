import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../services/persistent_audio_cache.dart';
import 'native_tts_provider.dart';
import 'voice_audio_player.dart';
import 'voice_models.dart';
import 'voice_provider.dart';

abstract interface class ScannerVoicePreparer implements VoiceProvider {
  Future<void> prepare(VoiceRequest request);
}

abstract interface class ScannerFileSynthesizer {
  Future<Uint8List?> synthesize(String id, VoiceRequest request);
  Future<void> cancel(String id);
}

final class ScannerVoiceProvider implements ScannerVoicePreparer {
  ScannerVoiceProvider({
    required this._openCache,
    required this._synthesizer,
    required this._audioPlayer,
    required this._fallback,
  });

  factory ScannerVoiceProvider.create() => ScannerVoiceProvider(
    openCache: !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? _openProductionCache
        : () async => null,
    synthesizer: const _AndroidScannerFileSynthesizer(),
    audioPlayer: _LazyScannerAudioPlayer(),
    fallback: _LazyScannerNativeVoice(),
  );

  static Future<PersistentAudioCache?>? _productionCache;

  static Future<PersistentAudioCache?> _openProductionCache() =>
      _productionCache ??= _loadProductionCache().then((cache) {
        if (cache == null) _productionCache = null;
        return cache;
      });

  static Future<PersistentAudioCache?> _loadProductionCache() async {
    try {
      final root = await getApplicationSupportDirectory();
      return PersistentAudioCache(
        Directory.fromUri(root.uri.resolve('scanner-audio-v1/')),
      );
    } on Object {
      return null;
    }
  }

  final Future<PersistentAudioCache?> Function() _openCache;
  final ScannerFileSynthesizer _synthesizer;
  final VoiceAudioPlayer _audioPlayer;
  final VoiceProvider _fallback;

  _ScannerPreparation? _preparation;
  Future<void> _playbackTail = Future<void>.value();
  Future<void>? _disposing;
  int _playbackGeneration = 0;
  bool? _usingCache;
  bool _startingPlayback = false;
  bool _disposed = false;

  @override
  Future<void> prepare(VoiceRequest request) {
    if (_disposed || !_isScannerRequest(request)) return Future<void>.value();
    final key = _key(request);
    final pending = _preparation;
    if (pending != null) {
      return pending.key == key ? pending.done : Future<void>.value();
    }
    final job = _ScannerPreparation(key: key, id: const Uuid().v4());
    _preparation = job;
    return job.done = _prepare(job, request);
  }

  Future<void> _prepare(_ScannerPreparation job, VoiceRequest request) async {
    bool current() => !_disposed && identical(_preparation, job);
    try {
      final cache = await _openCache().timeout(const Duration(seconds: 1));
      if (!current() || cache == null) return;
      final cached = await cache
          .get(job.key)
          .timeout(const Duration(seconds: 1));
      if (!current() || (cached != null && _validWav(cached))) return;
      final bytes = await _synthesizer
          .synthesize(job.id, request)
          .timeout(const Duration(seconds: 8));
      if (!current() || bytes == null || !_validWav(bytes)) return;
      await cache
          .put(job.key, bytes, canCommit: current)
          .timeout(const Duration(seconds: 2));
    } on TimeoutException {
      if (current()) await _cancelPreparation(job);
    } on Object {
      // Playback can use the live on-device voice after a prewarm failure.
    } finally {
      if (identical(_preparation, job)) _preparation = null;
    }
  }

  @override
  Future<VoicePlaybackResult> speak(VoiceRequest request) {
    if (_disposed || !_isScannerRequest(request)) {
      return Future<VoicePlaybackResult>.error(_scannerRequestUnavailable);
    }
    final generation = ++_playbackGeneration;
    final interruption = _startingPlayback
        ? _stopPlayback(release: false)
        : null;
    return _serializePlayback(() async {
      await interruption;
      _requireCurrent(generation);
      await _stopPlayback();
      _requireCurrent(generation);
      // Bounded disk read can reuse an earlier launch's WAV during prewarming.
      final bytes = await _readCache(_key(request));
      _requireCurrent(generation);
      if (bytes != null) {
        try {
          _usingCache = true;
          await _startPlayback(
            () => _audioPlayer.play(bytes).timeout(const Duration(seconds: 3)),
          );
          _requireCurrent(generation);
          return const VoicePlaybackResult(
            requestedEngine: VoiceEngine.nativeTts,
            actualEngine: VoiceEngine.nativeTts,
            usedFallback: false,
            cacheHit: true,
          );
        } on Object {
          await _stopPlayback();
          _requireCurrent(generation);
        }
      }
      _usingCache = false;
      try {
        final result = await _startPlayback(
          () => _fallback.speak(request).timeout(const Duration(seconds: 8)),
        );
        _requireCurrent(generation);
        return result;
      } on TimeoutException {
        await _stopPlayback();
        _requireCurrent(generation);
        throw _scannerPlaybackTimeout;
      } on Object {
        _requireCurrent(generation);
        rethrow;
      }
    });
  }

  Future<Uint8List?> _readCache(String key) async {
    try {
      final cache = await _openCache().timeout(
        const Duration(milliseconds: 250),
      );
      final bytes = await cache
          ?.get(key)
          .timeout(const Duration(milliseconds: 250));
      return bytes != null && _validWav(bytes) ? bytes : null;
    } on Object {
      return null;
    }
  }

  @override
  Future<void> stop() async {
    ++_playbackGeneration;
    final job = _preparation;
    _preparation = null;
    final interruption = _startingPlayback
        ? _stopPlayback(release: false)
        : null;
    await Future.wait([
      if (job != null) _cancelPreparation(job),
      _serializePlayback(() async {
        await interruption;
        await _stopPlayback();
      }),
    ]);
  }

  Future<void> _cancelPreparation(_ScannerPreparation job) async {
    try {
      await _synthesizer.cancel(job.id).timeout(const Duration(seconds: 1));
    } on Object {
      // Late native results cannot publish because the preparation was fenced.
    }
  }

  Future<T> _startPlayback<T>(Future<T> Function() play) async {
    _startingPlayback = true;
    try {
      return await play();
    } finally {
      _startingPlayback = false;
    }
  }

  Future<void> _stopPlayback({bool release = true}) async {
    final usingCache = _usingCache;
    if (usingCache == null) return;
    if (release) _usingCache = null;
    try {
      await (usingCache ? _audioPlayer.stop() : _fallback.stop()).timeout(
        const Duration(seconds: 2),
      );
    } on Object {
      // A platform adapter may have been interrupted by teardown already.
    }
  }

  Future<void> dispose() => _disposing ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    await stop();
    try {
      await _audioPlayer.dispose().timeout(const Duration(seconds: 2));
    } on Object {
      // The screen has already released its playback state.
    }
  }

  Future<T> _serializePlayback<T>(Future<T> Function() operation) {
    final next = _playbackTail.then((_) => operation());
    _playbackTail = next.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return next;
  }

  void _requireCurrent(int generation) {
    if (_disposed || generation != _playbackGeneration) {
      throw _scannerPlaybackCancelled;
    }
  }

  static bool _isScannerRequest(VoiceRequest request) =>
      request.deviceOnly &&
      request.language == 'en' &&
      request.contentType == 'object-scanner';

  static String _key(VoiceRequest request) => jsonEncode([
    1,
    request.language,
    request.voiceId,
    request.speed,
    request.text,
  ]);

  static bool _validWav(Uint8List bytes) {
    if (bytes.lengthInBytes < 44 || bytes.lengthInBytes > 512 * 1024) {
      return false;
    }
    final view = ByteData.sublistView(bytes);
    if (view.getUint32(0) != 0x52494646 ||
        view.getUint32(4, Endian.little) != bytes.lengthInBytes - 8 ||
        view.getUint32(8) != 0x57415645) {
      return false;
    }
    var format = false;
    var audio = false;
    for (var offset = 12; offset + 8 <= bytes.lengthInBytes;) {
      final type = view.getUint32(offset);
      final size = view.getUint32(offset + 4, Endian.little);
      final next = offset + 8 + size;
      if (next > bytes.lengthInBytes) return false;
      if (type == 0x666d7420) format = size >= 16;
      if (type == 0x64617461) audio = size > 0;
      offset = next + (size.isOdd ? 1 : 0);
    }
    return format && audio;
  }
}

final class _ScannerPreparation {
  _ScannerPreparation({required this.key, required this.id});

  final String key;
  final String id;
  late final Future<void> done;
}

final class _LazyScannerAudioPlayer implements VoiceAudioPlayer {
  VoiceAudioPlayer? _player;

  @override
  Future<void> play(Uint8List bytes) =>
      (_player ??= PluginVoiceAudioPlayer(AudioplayersAdapter())).play(bytes);

  @override
  Future<void> stop() async {
    await _player?.stop();
  }

  @override
  Future<void> dispose() async {
    await _player?.dispose();
  }
}

final class _LazyScannerNativeVoice implements VoiceProvider {
  NativeTtsProvider? _provider;

  @override
  Future<VoicePlaybackResult> speak(VoiceRequest request) =>
      (_provider ??= NativeTtsProvider(FlutterTtsAdapter())).speak(request);

  @override
  Future<void> stop() async {
    await _provider?.stop();
  }
}

final class _AndroidScannerFileSynthesizer implements ScannerFileSynthesizer {
  const _AndroidScannerFileSynthesizer();

  static const _channel = MethodChannel('com.lexiquest.app/scanner_speech');

  @override
  Future<Uint8List?> synthesize(String id, VoiceRequest request) =>
      _channel.invokeMethod<Uint8List>('synthesize', {
        'id': id,
        'text': request.text,
        'speed': request.speed,
      });

  @override
  Future<void> cancel(String id) =>
      _channel.invokeMethod<void>('cancel', {'id': id});
}

const _scannerRequestUnavailable = VoiceFailure(
  category: VoiceFailureCategory.configuration,
  message: 'Scanner speech is unavailable for this request.',
);

const _scannerPlaybackCancelled = VoiceFailure(
  category: VoiceFailureCategory.cancelled,
  message: 'Scanner speech was cancelled.',
);

const _scannerPlaybackTimeout = VoiceFailure(
  category: VoiceFailureCategory.timeout,
  message: 'Scanner speech did not start.',
);
