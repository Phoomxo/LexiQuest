/// Voice Use Cases — screen-facing boundary for all speech synthesis.
///
/// Screens MUST use this class instead of importing VoiceProvider directly.
/// This ensures a single enforcement point for consent, quota, logging, and
/// future policy changes.
///
/// Screens get this from [AppDependenciesScope] or from constructor injection
/// in tests.
library;

import '../../../voice/native_tts_provider.dart';
import '../../../voice/scanner_voice_provider.dart';
import '../../../voice/voice_models.dart';
import '../../../voice/voice_provider.dart';
import '../../../voice/voice_service_factory.dart';

final class VoiceUseCases {
  /// Creates a [VoiceUseCases] wrapping the given [provider].
  ///
  /// Pass a concrete provider in production; pass a [FakeVoiceProvider] in
  /// widget tests.
  const VoiceUseCases(this._provider);

  /// Creates a [VoiceUseCases] with a lazily-created default provider.
  ///
  /// Used by screens when no provider was injected via [AppDependencies].
  factory VoiceUseCases.createDefault() =>
      VoiceUseCases(VoiceServiceFactory.create());

  factory VoiceUseCases.createOnDevice({bool awaitCompletion = false}) =>
      VoiceUseCases(
        NativeTtsProvider(FlutterTtsAdapter(awaitCompletion: awaitCompletion)),
      );

  factory VoiceUseCases.createScanner() =>
      VoiceUseCases(ScannerVoiceProvider.create());

  final VoiceProvider _provider;

  Future<void> prepare(VoiceRequest request) {
    final provider = _provider;
    return provider is ScannerVoicePreparer
        ? provider.prepare(request)
        : Future<void>.value();
  }

  /// Synthesise [request] and return the playback result.
  Future<VoicePlaybackResult> speak(VoiceRequest request) =>
      _provider.speak(request);

  /// Stop any currently-playing speech.
  Future<void> stop() => _provider.stop();

  /// Releases resources when the screen created the provider itself.
  void disposeIfOwned(bool owns) {
    if (!owns) return;
    switch (_provider) {
      case final ManagedVoiceService provider:
        provider.dispose().ignore();
      case final ScannerVoiceProvider provider:
        provider.dispose().ignore();
      default:
        break;
    }
  }

  /// Access the underlying provider when a legacy service requires a raw
  /// [VoiceProvider] (e.g. [BackgroundAudioPlayerService]).
  VoiceProvider get provider => _provider;
}
