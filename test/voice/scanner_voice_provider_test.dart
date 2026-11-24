import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/services/persistent_audio_cache.dart';
import 'package:vocab_learning_app/voice/scanner_voice_provider.dart';
import 'package:vocab_learning_app/voice/voice_audio_player.dart';
import 'package:vocab_learning_app/voice/voice_models.dart';
import 'package:vocab_learning_app/voice/voice_provider.dart';

final _request = VoiceRequest.create(
  text: 'apple',
  language: 'en',
  voiceId: 'device-default',
  speed: 0.9,
  contentId: 'scanner-vocabulary',
  contentType: 'object-scanner',
  mode: VoiceMode.practice,
  deviceOnly: true,
);

void main() {
  late Directory storage;
  final providers = <ScannerVoiceProvider>[];

  setUp(() async {
    final build = await Directory('build').create(recursive: true);
    storage = await build.createTemp('scanner-speech-test-');
  });

  tearDown(() async {
    for (final provider in providers) {
      await provider.dispose();
    }
    providers.clear();
    await storage.delete(recursive: true);
  });

  ScannerVoiceProvider provider(
    _Synthesizer synth,
    _Player player,
    _Fallback fallback,
  ) {
    final cache = PersistentAudioCache(storage);
    final voice = ScannerVoiceProvider(
      openCache: () async => cache,
      synthesizer: synth,
      audioPlayer: player,
      fallback: fallback,
    );
    providers.add(voice);
    return voice;
  }

  test(
    'prepared WAV survives provider reopen without native synthesis',
    () async {
      final initial = _Synthesizer();
      final voice = provider(initial, _Player(), _Fallback());
      await voice.prepare(_request);
      await voice.prepare(_request);
      await voice.dispose();
      expect(initial.startedIds, hasLength(1));

      final synth = _Synthesizer();
      final player = _Player();
      final fallback = _Fallback();
      final reopened = provider(synth, player, fallback);
      final simultaneousWarm = reopened.prepare(_request);
      final result = await reopened.speak(_request);
      await simultaneousWarm;
      expect(result.cacheHit, isTrue);
      expect(result.actualEngine, VoiceEngine.nativeTts);
      expect(player.played.single, _wav());
      expect(synth.startedIds, isEmpty);
      expect(fallback.said, isEmpty);
    },
  );

  test(
    'duplicate preparation coalesces and listening uses native meanwhile',
    () async {
      final pending = Completer<Uint8List?>();
      final synth = _Synthesizer()..pending = pending;
      final player = _Player();
      final fallback = _Fallback();
      final voice = provider(synth, player, fallback);
      final first = voice.prepare(_request);
      expect(voice.prepare(_request), same(first));
      await synth.entered.future;

      final live = await voice.speak(_request);
      expect(live.cacheHit, isFalse);
      expect(fallback.said, [_request]);
      expect(player.played, isEmpty);
      expect(synth.startedIds, hasLength(1));

      pending.complete(_wav());
      await first;
      expect((await voice.speak(_request)).cacheHit, isTrue);
      expect(player.played, hasLength(1));
      expect(fallback.said, hasLength(1));
    },
  );

  for (final throwsNative in [false, true]) {
    test(
      'partial or failed synthesis uses live native playback ($throwsNative)',
      () async {
        final synth = _Synthesizer()
          ..usePartialFile = !throwsNative
          ..fail = throwsNative;
        final player = _Player();
        final fallback = _Fallback();
        final voice = provider(synth, player, fallback);
        await voice.prepare(_request);
        expect((await voice.speak(_request)).cacheHit, isFalse);
        expect(fallback.said, [_request]);
        expect(player.played, isEmpty);
        expect(await storage.list().toList(), isEmpty);
      },
    );
  }

  test('stop cancels and fences publication by an old native job', () async {
    final pending = Completer<Uint8List?>();
    final synth = _Synthesizer()..pending = pending;
    final player = _Player();
    final fallback = _Fallback();
    final voice = provider(synth, player, fallback);
    final preparing = voice.prepare(_request);
    await synth.entered.future;
    await voice.stop();
    expect(synth.cancelledIds, synth.startedIds);

    pending.complete(_wav());
    await preparing;
    expect(await storage.list().toList(), isEmpty);
    expect((await voice.speak(_request)).cacheHit, isFalse);
    expect(player.played, isEmpty);
    expect(fallback.said, [_request]);
  });

  for (final cached in [false, true]) {
    test(
      'stop interrupts a blocked adapter immediately and fences playback ($cached)',
      () async {
        final pending = Completer<void>();
        final player = _Player()..pending = cached ? pending : null;
        final fallback = _Fallback()..pending = cached ? null : pending;
        final voice = provider(_Synthesizer(), player, fallback);
        if (cached) await voice.prepare(_request);

        final cancelled = expectLater(
          voice.speak(_request),
          throwsA(
            isA<VoiceFailure>().having(
              (failure) => failure.category,
              'category',
              VoiceFailureCategory.cancelled,
            ),
          ),
        );
        await (cached ? player.entered.future : fallback.entered.future);
        final stopping = voice.stop();
        await (cached ? player.stopped.future : fallback.stopped.future);
        expect(pending.isCompleted, isFalse);
        pending.complete();
        await cancelled;
        await stopping;
      },
    );
  }
}

Uint8List _wav() {
  final view = ByteData(46)
    ..setUint32(0, 0x52494646)
    ..setUint32(4, 38, Endian.little)
    ..setUint32(8, 0x57415645)
    ..setUint32(12, 0x666d7420)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, 16000, Endian.little)
    ..setUint32(28, 32000, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(36, 0x64617461)
    ..setUint32(40, 2, Endian.little);
  return view.buffer.asUint8List();
}

final class _Synthesizer implements ScannerFileSynthesizer {
  final entered = Completer<void>();
  final startedIds = <String>[];
  final cancelledIds = <String>[];
  Completer<Uint8List?>? pending;
  bool fail = false;
  bool usePartialFile = false;

  @override
  Future<Uint8List?> synthesize(String id, VoiceRequest request) async {
    startedIds.add(id);
    if (!entered.isCompleted) entered.complete();
    if (fail) throw StateError('synthetic platform failure');
    if (usePartialFile) return Uint8List.sublistView(_wav(), 0, 44);
    if (pending case final completion?) return completion.future;
    return _wav();
  }

  @override
  Future<void> cancel(String id) async => cancelledIds.add(id);
}

final class _Player implements VoiceAudioPlayer {
  final entered = Completer<void>();
  final stopped = Completer<void>();
  final played = <Uint8List>[];
  Completer<void>? pending;

  @override
  Future<void> play(Uint8List bytes) async {
    played.add(bytes);
    if (!entered.isCompleted) entered.complete();
    await pending?.future;
  }

  @override
  Future<void> stop() async {
    if (!stopped.isCompleted) stopped.complete();
  }

  @override
  Future<void> dispose() async {}
}

final class _Fallback implements VoiceProvider {
  final entered = Completer<void>();
  final stopped = Completer<void>();
  final said = <VoiceRequest>[];
  Completer<void>? pending;

  @override
  Future<VoicePlaybackResult> speak(VoiceRequest request) async {
    said.add(request);
    if (!entered.isCompleted) entered.complete();
    await pending?.future;
    return const VoicePlaybackResult(
      requestedEngine: VoiceEngine.nativeTts,
      actualEngine: VoiceEngine.nativeTts,
      usedFallback: false,
      cacheHit: false,
    );
  }

  @override
  Future<void> stop() async {
    if (!stopped.isCompleted) stopped.complete();
  }
}
