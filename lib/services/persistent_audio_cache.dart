import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Persistent local disk audio cache for saving WAV audio bytes offline.
class PersistentAudioCache {
  final Directory storageDirectory;
  final int maxEntries;
  final int maxBytes;
  final int maxEntryBytes;

  PersistentAudioCache(
    this.storageDirectory, {
    this.maxEntries = 64,
    this.maxBytes = 8 * 1024 * 1024,
    this.maxEntryBytes = 512 * 1024,
  }) {
    if (maxEntries <= 0 || maxBytes <= 0 || maxEntryBytes <= 0) {
      throw ArgumentError('Audio cache limits must be positive');
    }
  }

  Future<void> _tail = Future<void>.value();
  bool _cleaned = false;
  static final _entryName = RegExp(r'^[a-f0-9]{64}[.]wav$');

  File _getFileForKey(String key) {
    final digest = sha256.convert(utf8.encode(key));
    return File.fromUri(storageDirectory.uri.resolve('$digest.wav'));
  }

  Future<bool> containsKey(String key) async => await get(key) != null;

  Future<Uint8List?> get(String key) => _serialize(() async {
    final file = _getFileForKey(key);
    try {
      final stat = await file.stat();
      final limit = maxEntryBytes < maxBytes ? maxEntryBytes : maxBytes;
      if (stat.type != FileSystemEntityType.file ||
          stat.size <= 0 ||
          stat.size > limit) {
        return null;
      }
      final bytes = await file.readAsBytes();
      if (bytes.lengthInBytes != stat.size) return null;
      try {
        await file.setLastModified(DateTime.now());
      } on FileSystemException {
        // A readable entry is still useful without a recency update.
      }
      return bytes;
    } catch (_) {
      return null;
    }
  });

  Future<void> put(String key, Uint8List bytes, {bool Function()? canCommit}) =>
      _serialize(() async {
        final length = bytes.lengthInBytes;
        if (length == 0 || length > maxEntryBytes || length > maxBytes) return;
        Directory? staging;
        try {
          if (canCommit?.call() == false) return;
          await storageDirectory.create(recursive: true);
          await _cleanStaging();
          staging = await storageDirectory.createTemp('.audio-stage-');
          final partial = File.fromUri(staging.uri.resolve('payload'));
          await partial.writeAsBytes(bytes, flush: true);
          if (canCommit?.call() == false) return;
          final file = _getFileForKey(key);
          await _makeRoom(file.path, length);
          if (canCommit?.call() == false) return;
          await partial.rename(file.path);
        } catch (_) {
          // Audio remains available through live on-device synthesis.
        } finally {
          if (staging != null) {
            try {
              await staging.delete(recursive: true);
            } on FileSystemException {
              // Unpublished staging is ignored and can be removed on reopen.
            }
          }
        }
      });

  Future<void> _cleanStaging() async {
    if (_cleaned) return;
    _cleaned = true;
    final cutoff = DateTime.now().subtract(const Duration(minutes: 10));
    await for (final child in storageDirectory.list(followLinks: false)) {
      if (child is! Directory) continue;
      final segments = child.uri.pathSegments;
      final name = segments[segments.length - 2];
      if (name.startsWith('.audio-stage-') &&
          (await child.stat()).modified.isBefore(cutoff)) {
        await child.delete(recursive: true);
      }
    }
  }

  Future<void> _makeRoom(String destination, int replacementBytes) async {
    final entries = <({File file, FileStat stat})>[];
    var total = replacementBytes;
    await for (final child in storageDirectory.list(followLinks: false)) {
      if (child is File &&
          child.path != destination &&
          _entryName.hasMatch(child.uri.pathSegments.last)) {
        final stat = await child.stat();
        if (stat.type != FileSystemEntityType.file) continue;
        entries.add((file: child, stat: stat));
        total += stat.size;
      }
    }
    entries.sort(
      (first, second) => first.stat.modified.compareTo(second.stat.modified),
    );
    var count = entries.length + 1;
    for (final entry in entries) {
      if (count <= maxEntries && total <= maxBytes) break;
      await entry.file.delete();
      count--;
      total -= entry.stat.size;
    }
  }

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final next = _tail.then((_) => operation());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }
}
