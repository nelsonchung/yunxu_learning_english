import 'package:hive_flutter/hive_flutter.dart';

import '../../domain/models/word_extension.dart';

abstract class WordExtensionCache {
  Future<AiWordExtension?> load(String wordId);
  Future<void> save(String wordId, AiWordExtension extension);
}

class HiveWordExtensionCache implements WordExtensionCache {
  static const boxName = 'word_extension_cache';

  Future<Box<Map>> _box() async => Hive.isBoxOpen(boxName)
      ? Hive.box<Map>(boxName)
      : Hive.openBox<Map>(boxName);

  @override
  Future<AiWordExtension?> load(String wordId) async {
    final value = (await _box()).get(wordId);
    if (value == null) return null;
    try {
      final parsed = AiWordExtension.fromMap(value);
      return parsed.isEmpty ? null : parsed;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(String wordId, AiWordExtension extension) async {
    await (await _box()).put(wordId, extension.toMap());
  }
}

class MemoryWordExtensionCache implements WordExtensionCache {
  final _store = <String, AiWordExtension>{};

  @override
  Future<AiWordExtension?> load(String wordId) async => _store[wordId];

  @override
  Future<void> save(String wordId, AiWordExtension extension) async {
    _store[wordId] = extension;
  }
}
