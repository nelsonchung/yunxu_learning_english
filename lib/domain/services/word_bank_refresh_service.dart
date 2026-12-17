import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/builtin_word_entry.dart';
import '../models/word_card.dart';

enum WordBankMatchStatus { matched, notFound, ambiguous, ineligible }

class WordBankComparison {
  WordBankComparison({
    required WordCard card,
    required this.status,
    this.entry,
    this.ignored = false,
  }) : card = card.copyWith(sentences: List.unmodifiable(card.sentences));

  final WordCard card;
  final WordBankMatchStatus status;
  final BuiltinWordEntry? entry;

  final bool ignored;

  static Set<String> _meanings(String value) => value
      .split(RegExp(r'[；;、，,\n]+'))
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toSet();

  bool get meaningChanged =>
      entry != null &&
      !_meanings(card.meaning).containsAll(_meanings(entry!.meaning));
  bool get sentencesChanged =>
      entry != null &&
      !WordBankRefreshService.cleanSentences(card.sentences)
          .toSet()
          .containsAll(WordBankRefreshService.cleanSentences(entry!.sentences));
  bool get partsOfSpeechChanged =>
      entry != null &&
      !card.partsOfSpeech.toSet().containsAll(entry!.partsOfSpeech);
  bool get hasChanges =>
      meaningChanged || sentencesChanged || partsOfSpeechChanged;
  bool get shouldNotify => !ignored && hasChanges;

  static String _snapshot(BuiltinWordEntry entry) => jsonEncode([
    WordBankRefreshService.wordKey(entry.word),
    _meanings(entry.meaning).toList()..sort(),
    WordBankRefreshService.cleanSentences(entry.sentences).toSet().toList()
      ..sort(),
    entry.partsOfSpeech.map((part) => part.name).toSet().toList()..sort(),
  ]);

  bool matchesContent(WordCard current) =>
      current.id == card.id &&
      current.word == card.word &&
      current.origin == card.origin &&
      current.meaning == card.meaning &&
      listEquals(current.sentences, card.sentences) &&
      listEquals(current.partsOfSpeech, card.partsOfSpeech);
}

class WordBankRefreshService {
  WordBankRefreshService({
    required this.lookup,
    this.readIgnored,
    this.writeIgnored,
  });

  final String? Function(String id)? readIgnored;
  final Future<void> Function(String id, String? snapshot)? writeIgnored;
  final _memory = <String, String>{};

  Future<void> setIgnored(WordBankComparison comparison, bool ignored) async {
    final entry = comparison.entry;
    if (entry == null) return;
    final id = comparison.card.id;
    final snapshot = ignored ? WordBankComparison._snapshot(entry) : null;
    if (writeIgnored != null) {
      await writeIgnored!(id, snapshot);
    } else if (snapshot == null) {
      _memory.remove(id);
    } else {
      _memory[id] = snapshot;
    }
  }

  final Future<List<BuiltinWordEntry>> Function(String word) lookup;

  static String wordKey(String word) => word.trim().toLowerCase();

  static List<String> cleanSentences(Iterable<String> sentences) => sentences
      .map((sentence) => sentence.trim())
      .where((sentence) => sentence.isNotEmpty)
      .toList(growable: false);

  Future<WordBankComparison> compare(WordCard card) async {
    if (card.isDeleted || card.origin != WordOrigin.builtinWordBank) {
      return WordBankComparison(
        card: card,
        status: WordBankMatchStatus.ineligible,
      );
    }
    final key = wordKey(card.word);
    final matches = (await lookup(
      card.word,
    )).where((entry) => wordKey(entry.word) == key).toList(growable: false);
    if (matches.length != 1) {
      return WordBankComparison(
        card: card,
        status: matches.isEmpty
            ? WordBankMatchStatus.notFound
            : WordBankMatchStatus.ambiguous,
      );
    }
    final saved = readIgnored?.call(card.id) ?? _memory[card.id];
    return WordBankComparison(
      card: card,
      ignored:
          saved != null &&
          saved == WordBankComparison._snapshot(matches.single),
      entry: matches.single,
      status: WordBankMatchStatus.matched,
    );
  }
}
