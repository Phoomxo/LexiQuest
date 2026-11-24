import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/services/persistent_audio_cache.dart';

void main() {
  late Directory tempDir;
  late PersistentAudioCache cache;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('audio_cache_test_');
    cache = PersistentAudioCache(tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('PersistentAudioCache stores and retrieves WAV bytes', () async {
    final sampleBytes = Uint8List.fromList([82, 73, 70, 70, 0, 1, 2, 3]);
    expect(await cache.containsKey('apple'), false);

    await cache.put('apple', sampleBytes);
    expect(await cache.containsKey('apple'), true);

    final retrieved = await cache.get('apple');
    expect(retrieved, isNotNull);
    expect(retrieved, sampleBytes);
  });

  test(
    'retains at most the configured entries and bytes across reopen',
    () async {
      cache = PersistentAudioCache(
        tempDir,
        maxEntries: 2,
        maxBytes: 6,
        maxEntryBytes: 4,
      );
      final bytes = Uint8List.fromList([1, 2, 3]);
      await cache.put('first', bytes);
      final oldest = (await tempDir.list().toList()).single as File;
      await oldest.setLastModified(DateTime.utc(2000));
      await cache.put('second', bytes);
      await cache.put('third', bytes);
      await cache.put('oversized', Uint8List(5));

      final reopened = PersistentAudioCache(tempDir);
      expect(await reopened.get('first'), isNull);
      expect(await reopened.get('second'), bytes);
      expect(await reopened.get('third'), bytes);
      expect(await reopened.get('oversized'), isNull);
      final files = (await tempDir.list().toList()).cast<File>();
      expect(files, hasLength(2));
      expect(
        (await Future.wait(
          files.map((file) => file.length()),
        )).reduce((a, b) => a + b),
        6,
      );
    },
  );

  test(
    'a cancelled publish leaves no visible payload or staging entry',
    () async {
      var checks = 0;
      await cache.put(
        'cancelled',
        Uint8List.fromList([1, 2, 3]),
        canCommit: () => ++checks < 2,
      );
      expect(await cache.get('cancelled'), isNull);
      expect(await tempDir.list().toList(), isEmpty);
    },
  );
}
