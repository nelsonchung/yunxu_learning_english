import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/repositories/builtin_word_bank_repository.dart';
import '../../domain/models/ai_provider.dart';
import '../../domain/models/builtin_word_entry.dart';
import '../../domain/models/word_card.dart';
import '../../domain/models/word_extension.dart';
import '../../domain/services/pronunciation_service.dart';
import '../pages/word_detail_page.dart';
import '../state/learning_image_notifier.dart';
import '../state/settings_notifier.dart';
import '../state/words_notifier.dart';
import 'ai_learning_image_settings.dart';
import 'section_card.dart';

class WordExtensionSection extends StatefulWidget {
  const WordExtensionSection({super.key, required this.card});

  final WordCard card;

  @override
  State<WordExtensionSection> createState() => _WordExtensionSectionState();
}

class _WordExtensionSectionState extends State<WordExtensionSection> {
  AiWordExtension? _aiExtension;
  bool _loadingCache = false;
  bool _generatingAi = false;
  String? _aiError;
  final _addingWords = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_loadCachedAi());
  }

  @override
  void didUpdateWidget(covariant WordExtensionSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.card.id != widget.card.id) {
      _aiExtension = null;
      _aiError = null;
      unawaited(_loadCachedAi());
    }
  }

  Future<void> _loadCachedAi() async {
    final ai = context.read<LearningImageNotifier?>();
    if (ai == null) return;
    setState(() => _loadingCache = true);
    final wordId = widget.card.id;
    final cached = await ai.cachedWordExtension(wordId);
    if (!mounted || widget.card.id != wordId) return;
    setState(() {
      _loadingCache = false;
      _aiExtension = cached;
    });
  }

  Future<void> _generateAi() async {
    final ai = context.read<LearningImageNotifier?>();
    if (ai == null || _generatingAi || ai.isBusy) return;
    setState(() {
      _generatingAi = true;
      _aiError = null;
    });
    if (ai.chatGptAccount == null && ai.provider != AiProvider.openai) {
      try {
        await ai.setProvider(AiProvider.openai);
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _generatingAi = false;
          _aiError = '無法切換至 OpenAI，請稍後再試。';
        });
        return;
      }
    }
    final wordId = widget.card.id;
    final result = await ai.generateWordExtension(widget.card);
    if (!mounted || widget.card.id != wordId) return;
    setState(() {
      _generatingAi = false;
      if (result != null) {
        _aiExtension = result;
      } else {
        _aiError = ai.error ?? 'AI 正忙碌，請稍後再試。';
      }
    });
  }

  WordCard? _existing(WordsNotifier words, String word) {
    for (final card in words.words) {
      if (!card.isDeleted &&
          card.word.trim().toLowerCase() == word.trim().toLowerCase()) {
        return card;
      }
    }
    return null;
  }

  Future<void> _speak(String text) async {
    final pronunciation = context.read<PronunciationService?>();
    final settings = context.read<SettingsNotifier?>();
    if (pronunciation == null || settings == null) return;
    if (!settings.pronunciationSupported || !settings.pronunciationEnabled) {
      return;
    }
    await pronunciation.speak(text);
  }

  Future<void> _addBuiltin(BuiltinWordEntry entry) async {
    final key = entry.word.trim().toLowerCase();
    if (_addingWords.contains(key)) return;
    final words = context.read<WordsNotifier>();
    if (_existing(words, entry.word) != null) return;
    setState(() => _addingWords.add(key));
    try {
      await words.addWord(
        word: entry.word,
        meaning: entry.meaning,
        partsOfSpeech: entry.partsOfSpeech,
        sentences: entry.sentences,
        memoryHint: entry.memoryHint,
        origin: WordOrigin.builtinWordBank,
        customTags: const ['延伸學習'],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已將「${entry.word}」加入複習')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('加入失敗，請稍後再試')));
    } finally {
      if (mounted) setState(() => _addingWords.remove(key));
    }
  }

  Future<void> _addAiItem(AiExtensionItem item) async {
    final key = item.word.trim().toLowerCase();
    if (_addingWords.contains(key)) return;
    final words = context.read<WordsNotifier>();
    if (_existing(words, item.word) != null) return;
    final bank = context.read<BuiltinWordBankRepository?>();
    setState(() => _addingWords.add(key));
    try {
      BuiltinWordEntry? builtin;
      if (bank != null) {
        try {
          builtin = (await bank.findExact(item.word)).firstOrNull;
        } catch (_) {}
      }
      if (!mounted) return;
      if (builtin != null) {
        final mergedSentences = <String>[
          ...builtin.sentences,
          if (item.example.isNotEmpty &&
              !builtin.sentences.contains(item.example))
            item.example,
        ];
        await words.addWord(
          word: builtin.word,
          meaning: builtin.meaning,
          partsOfSpeech: builtin.partsOfSpeech,
          sentences: mergedSentences,
          memoryHint: builtin.memoryHint,
          origin: WordOrigin.builtinWordBank,
          customTags: const ['延伸學習'],
        );
      } else {
        await words.addWord(
          word: item.word,
          meaning: item.meaning,
          partsOfSpeech: _parsePartsOfSpeech(item.partOfSpeech),
          sentences: item.example.isEmpty ? const [] : [item.example],
          memoryHint: item.note,
          origin: WordOrigin.manual,
          customTags: const ['延伸學習'],
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已將「${item.word}」加入複習')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('加入失敗，請稍後再試')));
    } finally {
      if (mounted) setState(() => _addingWords.remove(key));
    }
  }

  Future<void> _previewBuiltinWord(String word) async {
    final bank = context.read<BuiltinWordBankRepository?>();
    if (bank == null) return;
    final entry = (await bank.findExact(word)).firstOrNull;
    if (!mounted) return;
    if (entry == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('內建字庫尚未收錄「$word」')));
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => WordDetailPage.builtin(
          entry: entry,
          onAdd: () => unawaited(_addBuiltin(entry)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ai = context.watch<LearningImageNotifier?>();
    if (ai == null) return const SizedBox.shrink();
    final words = context.watch<WordsNotifier>();
    final settings = context.watch<SettingsNotifier?>();
    final hasBuiltinBank = context.read<BuiltinWordBankRepository?>() != null;
    final canSpeak =
        settings != null &&
        settings.pronunciationSupported &&
        settings.pronunciationEnabled &&
        context.read<PronunciationService?>() != null;
    final hasAiAuth = ai.chatGptAccount != null || ai.hasOpenAiKey;

    return SectionCard(
      title: '延伸學習',
      subtitle: '搭配詞、詞族變化、近反義與易混淆比較',
      trailing: _aiExtension != null
          ? TextButton.icon(
              onPressed: _generatingAi || ai.isBusy ? null : _generateAi,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('重新生成'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loadingCache)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(),
            )
          else if (_aiExtension != null)
            _buildAiContent(
              context,
              _aiExtension!,
              words,
              canSpeak: canSpeak,
              hasBuiltinBank: hasBuiltinBank,
            )
          else ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _generatingAi || ai.isBusy ? null : _generateAi,
                  icon: const Icon(Icons.auto_awesome, size: 18),
                  label: Text(_generatingAi ? '生成中…' : 'AI 生成延伸學習'),
                ),
                if (!hasAiAuth)
                  TextButton(
                    onPressed: _generatingAi
                        ? null
                        : () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  const AiLearningImageSettingsPage(),
                            ),
                          ),
                    child: const Text('前往 AI 設定'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              ai.chatGptAccount != null
                  ? '使用 ChatGPT 方案生成，結果會保存在本機可離線查看。'
                  : ai.hasOpenAiKey
                  ? '使用 OpenAI API Key 生成，結果會保存在本機可離線查看。'
                  : '連線 ChatGPT 帳號（免 API Key）即可為任意單字生成搭配與相關字。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (_generatingAi) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
            const SizedBox(height: 6),
            const Text('正在透過 AI 整理搭配詞與相關字…'),
          ],
          if (_aiError != null) ...[
            const SizedBox(height: 8),
            Text(
              _aiError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAiContent(
    BuildContext context,
    AiWordExtension ext,
    WordsNotifier words, {
    required bool canSpeak,
    required bool hasBuiltinBank,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (ext.collocations.isNotEmpty) ...[
          Text('常見搭配', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          for (final col in ext.collocations) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF6F9FC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE3EAF2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          col.phrase,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (canSpeak)
                        IconButton(
                          tooltip: '播放搭配發音',
                          icon: const Icon(Icons.volume_up_outlined, size: 18),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _speak(col.phrase),
                        ),
                    ],
                  ),
                  Text(
                    col.meaning,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (col.example.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(col.example, style: theme.textTheme.bodySmall),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
        ],
        if (ext.items.isNotEmpty) ...[
          Text('相關字與易混淆字', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          for (final item in ext.items) ...[
            _aiItemCard(
              context,
              item,
              words,
              canSpeak: canSpeak,
              hasBuiltinBank: hasBuiltinBank,
            ),
            const SizedBox(height: 10),
          ],
        ],
      ],
    );
  }

  Widget _aiItemCard(
    BuildContext context,
    AiExtensionItem item,
    WordsNotifier words, {
    required bool canSpeak,
    required bool hasBuiltinBank,
  }) {
    final existing = _existing(words, item.word);
    final adding = _addingWords.contains(item.word.trim().toLowerCase());
    final color = _categoryColor(item.category);
    return _ExtensionInfoCard(
      title: item.word,
      subtitle: [
        if (item.partOfSpeech.isNotEmpty) item.partOfSpeech,
        item.meaning,
      ].join(' ｜ '),
      badgeLabel: item.category.label,
      badgeColor: color,
      body: item.note,
      example: item.example,
      onSpeak: canSpeak ? () => _speak(item.word) : null,
      actions: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (existing != null)
            OutlinedButton.icon(
              onPressed: () => Navigator.pushNamed(
                context,
                '/detail',
                arguments: existing.id,
              ),
              icon: const Icon(Icons.check, size: 18),
              label: Text('已加入・查看單字（${existing.reviewState.label}）'),
            )
          else
            FilledButton.tonalIcon(
              key: ValueKey('add-ai-extension-${item.word}'),
              onPressed: adding ? null : () => _addAiItem(item),
              icon: const Icon(Icons.add, size: 18),
              label: Text(adding ? '加入中…' : '加入複習'),
            ),
          if (existing == null && hasBuiltinBank)
            TextButton.icon(
              onPressed: () => _previewBuiltinWord(item.word),
              icon: const Icon(Icons.menu_book_outlined, size: 18),
              label: const Text('查字庫'),
            ),
        ],
      ),
    );
  }

  static Color _categoryColor(AiExtensionCategory category) =>
      switch (category) {
        AiExtensionCategory.wordFamily => const Color(0xFF1D4ED8),
        AiExtensionCategory.synonym => const Color(0xFF0F766E),
        AiExtensionCategory.antonym => const Color(0xFF7C3AED),
        AiExtensionCategory.confused => const Color(0xFFB45309),
      };

  static List<PartOfSpeech> _parsePartsOfSpeech(String raw) {
    final lower = raw.toLowerCase();
    final parts = <PartOfSpeech>{};
    if (RegExp(r'\b(n|noun)\b').hasMatch(lower) || lower.contains('名詞')) {
      parts.add(PartOfSpeech.noun);
    }
    if (RegExp(r'\b(v|vt|vi|verb)\b').hasMatch(lower) || lower.contains('動詞')) {
      parts.add(PartOfSpeech.verb);
    }
    if (RegExp(r'\b(adj|adjective)\b').hasMatch(lower) ||
        lower.contains('形容詞')) {
      parts.add(PartOfSpeech.adjective);
    }
    if (RegExp(r'\b(adv|adverb)\b').hasMatch(lower) || lower.contains('副詞')) {
      parts.add(PartOfSpeech.adverb);
    }
    if (RegExp(r'\b(prep|preposition)\b').hasMatch(lower) ||
        lower.contains('介系詞')) {
      parts.add(PartOfSpeech.preposition);
    }
    if (RegExp(r'\b(conj|conjunction)\b').hasMatch(lower) ||
        lower.contains('連接詞')) {
      parts.add(PartOfSpeech.conjunction);
    }
    if (RegExp(r'\b(phr|phrase)\b').hasMatch(lower) || lower.contains('片語')) {
      parts.add(PartOfSpeech.phrase);
    }
    return parts.isEmpty ? const [PartOfSpeech.other] : parts.toList();
  }
}

class _ExtensionInfoCard extends StatelessWidget {
  const _ExtensionInfoCard({
    required this.title,
    this.subtitle,
    required this.badgeLabel,
    required this.badgeColor,
    required this.body,
    required this.example,
    this.onSpeak,
    this.actions,
  });

  final String title;
  final String? subtitle;
  final String badgeLabel;
  final Color badgeColor;
  final String body;
  final String example;
  final VoidCallback? onSpeak;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE3EAF2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badgeLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: badgeColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (onSpeak != null)
                IconButton(
                  tooltip: '播放發音',
                  icon: const Icon(Icons.volume_up_outlined, size: 18),
                  visualDensity: VisualDensity.compact,
                  onPressed: onSpeak,
                ),
            ],
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              subtitle!,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (body.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(body, style: theme.textTheme.bodyMedium),
          ],
          if (example.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF6F9FC),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(example, style: theme.textTheme.bodySmall),
            ),
          ],
          if (actions != null) ...[const SizedBox(height: 10), actions!],
        ],
      ),
    );
  }
}
