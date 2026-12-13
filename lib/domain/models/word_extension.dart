enum AiExtensionCategory {
  wordFamily('詞族變化'),
  synonym('近義詞'),
  antonym('反義詞'),
  confused('易混淆');

  const AiExtensionCategory(this.label);
  final String label;

  static AiExtensionCategory fromWire(String value) => switch (value) {
    'word_family' || 'wordFamily' => AiExtensionCategory.wordFamily,
    'synonym' => AiExtensionCategory.synonym,
    'antonym' => AiExtensionCategory.antonym,
    'confused' => AiExtensionCategory.confused,
    _ => AiExtensionCategory.synonym,
  };
}

class AiCollocation {
  const AiCollocation({
    required this.phrase,
    required this.meaning,
    required this.example,
  });

  final String phrase;
  final String meaning;
  final String example;

  Map<String, Object?> toMap() => {
    'phrase': phrase,
    'meaning': meaning,
    'example': example,
  };

  factory AiCollocation.fromMap(Map raw) => AiCollocation(
    phrase: (raw['phrase'] as String? ?? '').trim(),
    meaning: (raw['meaning'] as String? ?? '').trim(),
    example: (raw['example'] as String? ?? '').trim(),
  );
}

class AiExtensionItem {
  const AiExtensionItem({
    required this.word,
    required this.category,
    required this.partOfSpeech,
    required this.meaning,
    required this.note,
    required this.example,
  });

  final String word;
  final AiExtensionCategory category;
  final String partOfSpeech;
  final String meaning;
  final String note;
  final String example;

  Map<String, Object?> toMap() => {
    'word': word,
    'category': category.name,
    'partOfSpeech': partOfSpeech,
    'meaning': meaning,
    'note': note,
    'example': example,
  };

  factory AiExtensionItem.fromMap(Map raw) => AiExtensionItem(
    word: (raw['word'] as String? ?? '').trim(),
    category: AiExtensionCategory.fromWire(raw['category'] as String? ?? ''),
    partOfSpeech: (raw['partOfSpeech'] as String? ?? '').trim(),
    meaning: (raw['meaning'] as String? ?? '').trim(),
    note: (raw['note'] as String? ?? '').trim(),
    example: (raw['example'] as String? ?? '').trim(),
  );
}

class AiWordExtension {
  const AiWordExtension({
    required this.word,
    required this.meaning,
    required this.generatedAt,
    required this.collocations,
    required this.items,
  });

  final String word;
  final String meaning;
  final DateTime generatedAt;
  final List<AiCollocation> collocations;
  final List<AiExtensionItem> items;

  bool get isEmpty => collocations.isEmpty && items.isEmpty;

  Map<String, Object?> toMap() => {
    'word': word,
    'meaning': meaning,
    'generatedAt': generatedAt.millisecondsSinceEpoch,
    'collocations': collocations.map((c) => c.toMap()).toList(),
    'items': items.map((i) => i.toMap()).toList(),
  };

  factory AiWordExtension.fromMap(Map raw) => AiWordExtension(
    word: (raw['word'] as String? ?? '').trim(),
    meaning: (raw['meaning'] as String? ?? '').trim(),
    generatedAt: DateTime.fromMillisecondsSinceEpoch(
      raw['generatedAt'] is int ? raw['generatedAt'] as int : 0,
    ),
    collocations: [
      for (final item in raw['collocations'] as List? ?? const [])
        if (item is Map) AiCollocation.fromMap(item),
    ],
    items: [
      for (final item in raw['items'] as List? ?? const [])
        if (item is Map) AiExtensionItem.fromMap(item),
    ],
  );
}
