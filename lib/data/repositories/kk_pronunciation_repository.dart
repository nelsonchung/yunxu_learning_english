import 'dart:convert';

import 'package:flutter/services.dart';

typedef KkReading = ({
  String kk,
  String? partOfSpeech,
  String? form,
  String? usage,
});

class KkPronunciationRepository {
  KkPronunciationRepository({AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  Future<Map<String, List<KkReading>>>? _loading;
  Map<String, List<KkReading>>? _index;

  bool get isLoaded => _index != null;

  Future<void> ensureLoaded() async {
    _index ??= await (_loading ??= _load());
  }

  List<KkReading> lookupSync(String word) {
    final index = _index;
    if (index == null) {
      return const [];
    }
    return index[word.trim().toLowerCase()] ?? const [];
  }

  Future<List<KkReading>> lookup(String word) async {
    await ensureLoaded();
    return lookupSync(word);
  }

  Future<Map<String, List<KkReading>>> _load() async {
    final json =
        jsonDecode(
              await _bundle.loadString('assets/pronunciation/kk_ceec.json'),
            )
            as Map<String, dynamic>;
    if (json['version'] != 1) {
      throw const FormatException('Unsupported KK pronunciation data version');
    }

    final entries = json['entries'] as Map<String, dynamic>;
    return {
      for (final entry in entries.entries)
        entry.key: List<KkReading>.unmodifiable(
          (entry.value as List<dynamic>).cast<Map<String, dynamic>>().map(
            (reading) => (
              kk: reading['kk'] as String,
              partOfSpeech: reading['partOfSpeech'] as String?,
              form: reading['form'] as String?,
              usage: reading['usage'] as String?,
            ),
          ),
        ),
    };
  }
}
