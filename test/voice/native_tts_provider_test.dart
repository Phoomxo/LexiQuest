import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/features/voice/application/voice_use_cases.dart';
import 'package:vocab_learning_app/voice/native_tts_provider.dart';
import 'package:vocab_learning_app/voice/voice_models.dart';
import 'package:vocab_learning_app/voice/voice_provider.dart';

const _credentialSentinel = 'COINTH_GLM_API_KEY=super-secret-token';

VoiceRequest _validRequest({
  String text = 'Hello world.',
  String language = 'en',
  double speed = 1.0,
  VoiceMode mode = VoiceMode.practice,
  VoiceEngine? assignedEngine,
  bool deviceOnly = false,
}) {
  return VoiceRequest.create(
    text: text,
    language: language,
    voiceId: 'teacher_female',
    speed: speed,
    contentId: 'word-001',
    contentType: 'word',
    mode: mode,
    assignedEngine: assignedEngine,
    deviceOnly: deviceOnly,
  );
}

double _recordedRate(_RecordingTtsAdapter adapter) {
  final invocation = adapter.invocations.firstWhere(
    (invocation) => invocation.call == _TtsCall.setSpeechRate,
  );
  return invocation.argument as double;
}

String _recordedLanguage(_RecordingTtsAdapter adapter) {
  final invocation = adapter.invocations.firstWhere(
    (invocation) => invocation.call == _TtsCall.setLanguage,
  );
  return invocation.argument as String;
}

Future<VoiceFailure> _captureSpeakFailure({
  required _TtsCall failingCall,
  required Object failure,
}) async {
  final adapter = _RecordingTtsAdapter(
    failingCall: failingCall,
    failure: failure,
  );
  final provider = NativeTtsProvider(adapter);
  try {
    await provider.speak(_validRequest());
    fail('Expected a VoiceFailure during speak.');
  } on VoiceFailure catch (voiceFailure) {
    return voiceFailure;
  }
}

Future<VoiceFailure> _captureStopFailure(Object failure) async {
  final adapter = _RecordingTtsAdapter(
    failingCall: _TtsCall.stop,
    failure: failure,
  );
  final provider = NativeTtsProvider(adapter);
  try {
    await provider.stop();
    fail('Expected a VoiceFailure during stop.');
  } on VoiceFailure catch (voiceFailure) {
    return voiceFailure;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('device-only speech selects an installed Android voice', () async {
    const channel = MethodChannel('flutter_tts');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'getVoices') {
        return [
          {
            'name': 'remote',
            'locale': 'en-US',
            'network_required': '1',
            'features': '',
          },
          {
            'name': 'not-downloaded',
            'locale': 'en-US',
            'network_required': '0',
            'features': 'fallback\tnotInstalled',
          },
          {
            'name': 'installed',
            'locale': 'en-US',
            'network_required': '0',
            'features': '',
          },
        ];
      }
      return 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final voice = VoiceUseCases.createOnDevice();
    final result = await voice.speak(_validRequest(deviceOnly: true));
    expect(result.actualEngine, VoiceEngine.nativeTts);
    expect(calls.map((call) => call.method), isNot(contains('setLanguage')));
    expect(calls.singleWhere((call) => call.method == 'setVoice').arguments, {
      'name': 'installed',
      'locale': 'en-US',
    });
    expect(calls.last.method, 'speak');
  });

  test(
    'device-only speech fails without invoking speak on network voice',
    () async {
      const channel = MethodChannel('flutter_tts');
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'getVoices') {
          return [
            {
              'name': 'remote',
              'locale': 'en-US',
              'network_required': '1',
              'features': '',
            },
          ];
        }
        return 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final voice = VoiceUseCases.createOnDevice();
      await expectLater(
        voice.speak(_validRequest(deviceOnly: true)),
        throwsA(
          isA<VoiceFailure>().having(
            (failure) => failure.category,
            'category',
            VoiceFailureCategory.modelUnavailable,
          ),
        ),
      );
      expect(calls, isNot(contains('setVoice')));
      expect(calls, isNot(contains('speak')));
    },
  );

  test('on-device facade uses the native plugin without a fallback', () async {
    const channel = MethodChannel('flutter_tts');
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return 1;
    });
    try {
      final voice = VoiceUseCases.createOnDevice();
      expect(voice.provider, isA<NativeTtsProvider>());
      final result = await voice.speak(_validRequest());
      expect(result.actualEngine, VoiceEngine.nativeTts);
      expect(result.usedFallback, isFalse);
      expect(calls, contains('speak'));
      await voice.stop();
      expect(calls.last, 'stop');
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test(
    'playlist requests native completion without changing other speech',
    () async {
      const channel = MethodChannel('flutter_tts');
      final completionModes = <bool>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'awaitSpeakCompletion') {
          completionModes.add(call.arguments as bool);
        }
        return 1;
      });
      try {
        await VoiceUseCases.createOnDevice(
          awaitCompletion: true,
        ).speak(_validRequest());
        await VoiceUseCases.createOnDevice().speak(_validRequest());
        expect(completionModes, [true, false]);
      } finally {
        messenger.setMockMethodCallHandler(channel, null);
      }
    },
  );

  testWidgets('playlist times out when native speech never completes', (
    tester,
  ) async {
    const channel = MethodChannel('flutter_tts');
    final stalled = Completer<int>();
    var stops = 0;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'speak') return stalled.future;
      if (call.method == 'stop') {
        stops++;
        stalled.complete(0);
      }
      return 1;
    });
    try {
      final result = expectLater(
        VoiceUseCases.createOnDevice(
          awaitCompletion: true,
        ).speak(_validRequest()),
        throwsA(isA<VoiceFailure>()),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 26));
      await result;
      expect(stops, 1);
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  for (final blockedCall in [_TtsCall.setLanguage, _TtsCall.setPitch]) {
    test('stop cancels speech waiting for ${blockedCall.name}', () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      final adapter = _RecordingTtsAdapter(
        blockedCall: blockedCall,
        entered: entered,
        release: release,
      );
      final provider = NativeTtsProvider(adapter);
      final pending = provider.speak(_validRequest(text: 'Old question.'));
      await entered.future;
      final cancelled = expectLater(
        pending,
        throwsA(
          isA<VoiceFailure>().having(
            (failure) => failure.category,
            'category',
            VoiceFailureCategory.cancelled,
          ),
        ),
      );
      await provider.stop();
      release.complete();
      await cancelled;
      expect(
        adapter.invocations.where((call) => call.call == _TtsCall.speak),
        isEmpty,
      );

      final next = await provider.speak(_validRequest(text: 'New question.'));
      expect(next.actualEngine, VoiceEngine.nativeTts);
      expect(adapter.invocations.where((call) => call.call == _TtsCall.speak), [
        const _TtsInvocation(_TtsCall.speak, 'New question.'),
      ]);
    });
  }

  for (final failedMethod in [
    'setLanguage',
    'setSpeechRate',
    'setVolume',
    'setPitch',
    'speak',
    'stop',
  ]) {
    test('native plugin zero from $failedMethod is not success', () async {
      const channel = MethodChannel('flutter_tts');
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return call.method == failedMethod ? 0 : 1;
      });
      try {
        final provider = NativeTtsProvider(FlutterTtsAdapter());
        await expectLater(
          failedMethod == 'stop'
              ? provider.stop()
              : provider.speak(_validRequest()),
          throwsA(
            isA<VoiceFailure>().having(
              (failure) => failure.category,
              'category',
              failedMethod == 'stop'
                  ? VoiceFailureCategory.playback
                  : VoiceFailureCategory.synthesis,
            ),
          ),
        );
        expect(calls, contains(failedMethod));
        if (failedMethod != 'speak' && failedMethod != 'stop') {
          expect(calls, isNot(contains('speak')));
        }
      } finally {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });
  }

  group('language mapping', () {
    test('maps English to en-US', () async {
      final adapter = _RecordingTtsAdapter();
      await NativeTtsProvider(adapter).speak(_validRequest(language: 'en'));
      expect(_recordedLanguage(adapter), 'en-US');
    });

    test('maps Thai to th-TH', () async {
      final adapter = _RecordingTtsAdapter();
      await NativeTtsProvider(adapter).speak(_validRequest(language: 'th'));
      expect(_recordedLanguage(adapter), 'th-TH');
    });
  });

  group('speed mapping', () {
    const cases = <(double, double)>[
      (0.5, 0.25),
      (0.75, 0.375),
      (1.0, 0.5),
      (1.25, 0.625),
      (1.5, 0.75),
    ];

    for (final (semantic, flutterRate) in cases) {
      test(
        'maps semantic speed $semantic to FlutterTts rate $flutterRate',
        () async {
          final adapter = _RecordingTtsAdapter();
          await NativeTtsProvider(
            adapter,
          ).speak(_validRequest(speed: semantic));
          expect(_recordedRate(adapter), flutterRate);
        },
      );
    }
  });

  test('configures the adapter and speaks normalized text in order', () async {
    final adapter = _RecordingTtsAdapter();
    final provider = NativeTtsProvider(adapter);

    await provider.speak(
      _validRequest(text: '  Hello   world.  ', language: 'en', speed: 1.0),
    );

    expect(adapter.invocations, [
      const _TtsInvocation(_TtsCall.setLanguage, 'en-US'),
      const _TtsInvocation(_TtsCall.setSpeechRate, 0.5),
      const _TtsInvocation(_TtsCall.setVolume, 1.0),
      const _TtsInvocation(_TtsCall.setPitch, 1.0),
      const _TtsInvocation(_TtsCall.speak, 'Hello world.'),
    ]);
  });

  group('successful speak result', () {
    test('reports native provenance without fallback or cache', () async {
      final adapter = _RecordingTtsAdapter();
      final result = await NativeTtsProvider(adapter).speak(_validRequest());

      expect(result.actualEngine, VoiceEngine.nativeTts);
      expect(result.requestedEngine, VoiceEngine.nativeTts);
      expect(result.usedFallback, isFalse);
      expect(result.cacheHit, isFalse);
      expect(result.requestId, isNull);
      expect(result.modelVersion, isNull);
    });

    test('requestedEngine follows the assigned engine', () async {
      final adapter = _RecordingTtsAdapter();
      final result = await NativeTtsProvider(
        adapter,
      ).speak(_validRequest(assignedEngine: VoiceEngine.omniVoice));

      expect(result.actualEngine, VoiceEngine.nativeTts);
      expect(result.requestedEngine, VoiceEngine.omniVoice);
    });
  });

  test('stop delegates exactly once to the adapter', () async {
    final adapter = _RecordingTtsAdapter();
    final provider = NativeTtsProvider(adapter);

    await provider.stop();

    expect(
      adapter.invocations
          .where((invocation) => invocation.call == _TtsCall.stop)
          .length,
      1,
    );
  });

  test('implements VoiceProvider', () {
    expect(NativeTtsProvider(_RecordingTtsAdapter()), isA<VoiceProvider>());
  });

  group('adapter failures during speak', () {
    for (final failingCall in <_TtsCall>[
      _TtsCall.setLanguage,
      _TtsCall.setSpeechRate,
      _TtsCall.setVolume,
      _TtsCall.setPitch,
      _TtsCall.speak,
    ]) {
      test('${failingCall.name} becomes a synthesis VoiceFailure', () async {
        final failure = await _captureSpeakFailure(
          failingCall: failingCall,
          failure: Exception('platform error exposing $_credentialSentinel'),
        );

        expect(failure.category, VoiceFailureCategory.synthesis);
        expect(failure.toString(), isNot(contains(_credentialSentinel)));
        expect(failure.toString(), isNot(contains('platform error exposing')));
      });
    }

    test('uses a fixed safe message for any source exception', () async {
      final first = await _captureSpeakFailure(
        failingCall: _TtsCall.speak,
        failure: StateError('boom one'),
      );
      final second = await _captureSpeakFailure(
        failingCall: _TtsCall.setLanguage,
        failure: Exception('completely different underlying reason'),
      );

      expect(first.category, VoiceFailureCategory.synthesis);
      expect(second.category, VoiceFailureCategory.synthesis);
      expect(first.toString(), second.toString());
    });
  });

  test('stop failure is a safe playback VoiceFailure', () async {
    final first = await _captureStopFailure(
      Exception('stop blew up exposing $_credentialSentinel'),
    );
    final second = await _captureStopFailure(StateError('other reason'));

    expect(first.category, VoiceFailureCategory.playback);
    expect(second.category, VoiceFailureCategory.playback);
    expect(first.toString(), second.toString());
    expect(first.toString(), isNot(contains(_credentialSentinel)));
    expect(first.toString(), isNot(contains('stop blew up exposing')));
  });
}

enum _TtsCall { setLanguage, setSpeechRate, setVolume, setPitch, speak, stop }

class _TtsInvocation {
  const _TtsInvocation(this.call, [this.argument]);

  final _TtsCall call;
  final Object? argument;

  @override
  bool operator ==(Object other) {
    if (other is! _TtsInvocation) return false;
    return other.call == call && other.argument == argument;
  }

  @override
  int get hashCode => Object.hash(call, argument);

  @override
  String toString() => '${call.name}($argument)';
}

class _RecordingTtsAdapter implements NativeTtsAdapter {
  _RecordingTtsAdapter({
    this.failingCall,
    this.failure,
    this.blockedCall,
    this.entered,
    this.release,
  });

  final List<_TtsInvocation> invocations = [];
  final _TtsCall? failingCall;
  final Object? failure;
  final _TtsCall? blockedCall;
  final Completer<void>? entered;
  final Completer<void>? release;
  bool _blockedOnce = false;

  Future<void> _invoke(_TtsCall call, [Object? argument]) async {
    if (failingCall == call && failure != null) {
      throw failure!;
    }
    invocations.add(_TtsInvocation(call, argument));
    if (call == blockedCall && !_blockedOnce) {
      _blockedOnce = true;
      entered!.complete();
      await release!.future;
    }
  }

  @override
  Future<void> setLanguage(String language) =>
      _invoke(_TtsCall.setLanguage, language);

  @override
  Future<void> setSpeechRate(double rate) =>
      _invoke(_TtsCall.setSpeechRate, rate);

  @override
  Future<void> setVolume(double volume) => _invoke(_TtsCall.setVolume, volume);

  @override
  Future<void> setPitch(double pitch) => _invoke(_TtsCall.setPitch, pitch);

  @override
  Future<void> speak(String text) => _invoke(_TtsCall.speak, text);

  @override
  Future<void> stop() => _invoke(_TtsCall.stop);
}
