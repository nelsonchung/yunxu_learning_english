import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:path/path.dart' as path;

import '../../data/repositories/kk_pronunciation_repository.dart';
import '../../domain/services/online_picture_service.dart';
import '../../domain/services/word_bank_refresh_service.dart';
import 'word_bank_refresh_page.dart';
import '../../domain/services/pronunciation_service.dart';
import '../../domain/models/builtin_word_entry.dart';
import '../../domain/models/word_card.dart';
import '../../domain/models/learning_image.dart';
import '../state/words_notifier.dart';
import '../state/settings_notifier.dart';
import '../state/learning_image_notifier.dart';
import 'learning_image_page.dart';
import 'voice_practice_page.dart';
import '../widgets/app_background.dart';
import '../widgets/date_utils.dart';
import '../widgets/image_preview.dart';
import '../widgets/online_picture_button.dart';
import '../widgets/ai_sentence_button.dart';
import '../widgets/section_card.dart';
import '../widgets/word_extension_section.dart';
import '../widgets/word_pronunciation_button.dart';

class WordDetailPage extends StatelessWidget {
  const WordDetailPage({super.key}) : entry = null, onAdd = null;

  const WordDetailPage.builtin({
    super.key,
    required BuiltinWordEntry this.entry,
    required VoidCallback this.onAdd,
  });

  final BuiltinWordEntry? entry;
  final VoidCallback? onAdd;

  WordCard _previewCard(BuiltinWordEntry entry) {
    final date = DateTime.fromMillisecondsSinceEpoch(0);
    return WordCard(
      id: 'builtin-preview:${entry.word}',
      word: entry.word,
      meaning: entry.meaning,
      memoryHint: entry.memoryHint,
      partsOfSpeech: entry.partsOfSpeech,
      sentences: entry.sentences,
      origin: WordOrigin.builtinWordBank,
      createdAt: date,
      updatedAt: date,
      reviewSchedule: const [],
      nextReviewIndex: 0,
      nextReviewDate: date,
      history: const [],
      isDeleted: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final args = ModalRoute.of(context)?.settings.arguments;
    final builtin = entry;
    final wordKey = builtin?.word.toLowerCase();
    final savedCard = builtin == null
        ? null
        : context.watch<WordsNotifier>().words
              .where((card) => card.word.toLowerCase() == wordKey)
              .firstOrNull;
    final id = builtin != null
        ? savedCard?.id
        : args is WordCard
        ? args.id
        : args as String?;

    return Scaffold(
      appBar: AppBar(
        title: const Text('單字詳情'),
        actions: [
          if (id != null &&
              context.watch<WordBankRefreshService?>() != null &&
              context.watch<WordsNotifier>().findById(id)?.origin ==
                  WordOrigin.builtinWordBank)
            IconButton(
              tooltip: '比對字庫內容',
              icon: const Icon(Icons.compare_arrows),
              onPressed: () => Navigator.push<bool>(
                context,
                MaterialPageRoute(
                  builder: (_) => WordBankRefreshPage(wordId: id),
                ),
              ),
            ),
          if (id != null)
            IconButton(
              onPressed: () {
                Navigator.pushNamed(context, '/edit', arguments: id);
              },
              icon: const Icon(Icons.edit_outlined),
              tooltip: '編輯單字',
            ),
          if (id != null)
            PopupMenuButton<_WordDetailAction>(
              tooltip: '更多操作',
              icon: const Icon(Icons.more_vert),
              onSelected: (action) {
                switch (action) {
                  case _WordDetailAction.delete:
                    _confirmDeleteWord(context, id);
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: _WordDetailAction.delete,
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline, color: Colors.red),
                      SizedBox(width: 12),
                      Text('刪除單字', style: TextStyle(color: Colors.red)),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: AppBackground(
        child: SafeArea(
          child: Consumer<WordsNotifier>(
            builder: (context, notifier, _) {
              final isPreview = id == null && builtin != null;
              final card = isPreview
                  ? _previewCard(builtin)
                  : id == null
                  ? null
                  : notifier.findById(id);
              if (card == null) {
                return const Center(child: Text('找不到單字資料'));
              }
              final settings = context.watch<SettingsNotifier>();
              final showImages = settings.showImages;
              final learningImages = context.watch<LearningImageNotifier?>();
              final onlinePictures = context.watch<OnlinePictureService?>();
              final meaning = card.meaning.trim();
              final meaningText = meaning.isEmpty ? '未填中文意義' : meaning;
              final memoryHint = card.memoryHint.trim();
              final tags = {
                ...card.customTags,
                if (builtin != null) ...builtin.audienceLabels,
                if (builtin != null)
                  ...builtin.sourceTags.map((tag) => tag.label),
              };
              final canSpeak =
                  settings.pronunciationSupported &&
                  settings.pronunciationEnabled;
              final imagePreviewHeight =
                  (MediaQuery.sizeOf(context).width * 1.05)
                      .clamp(280.0, 420.0)
                      .toDouble();

              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.06),
                          blurRadius: 18,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (showImages) ...[
                            if ((card.imageBytes != null &&
                                    card.imageBytes!.isNotEmpty) ||
                                card.imagePath != null)
                              ImagePreview(
                                imageFile: null,
                                imagePath: card.imagePath,
                                imageBytes: card.imageBytes,
                                height: imagePreviewHeight,
                                enableZoom: true,
                              ),
                            if ((card.imageBytes != null &&
                                    card.imageBytes!.isNotEmpty) ||
                                card.imagePath != null)
                              const SizedBox(height: 16),
                          ],
                          if (isPreview && showImages && onlinePictures != null)
                            OnlinePictureButton(
                              key: ValueKey(card.id),
                              card: card,
                              service: onlinePictures,
                              compact: true,
                              downloadIfMissing: true,
                              previewHeight: imagePreviewHeight,
                            ),
                          if (!isPreview &&
                              (onlinePictures != null || learningImages != null))
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (onlinePictures != null)
                                  Expanded(
                                    child: OnlinePictureButton(
                                      key: ValueKey(card.id),
                                      card: card,
                                      service: onlinePictures,
                                      compact: true,
                                      downloadIfMissing: true,
                                    ),
                                  ),
                                if (onlinePictures != null &&
                                    learningImages != null)
                                  const SizedBox(width: 8),
                                if (learningImages != null)
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 64),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 8,
                                        ),
                                      ),
                                      onPressed: () => Navigator.push(
                                        context,
                                        MaterialPageRoute<void>(
                                          builder: (_) => LearningImagePage(
                                            initialWord: card,
                                          ),
                                        ),
                                      ),
                                      icon: const Icon(
                                        Icons.auto_awesome,
                                        size: 18,
                                      ),
                                      label: const Text(
                                        'AI 生成學習圖卡',
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          if (!isPreview && learningImages != null) ...[
                            FutureBuilder<LearningImageMetadata?>(
                              future: learningImages.metadataFor(card.id),
                              builder: (context, snapshot) {
                                final metadata = snapshot.data;
                                if (metadata == null ||
                                    card.imagePath == null ||
                                    path.basename(metadata.imageIdentity) !=
                                        path.basename(card.imagePath!)) {
                                  return const SizedBox.shrink();
                                }
                                return ExpansionTile(
                                  title: const Text('AI 圖片參考來源'),
                                  children: metadata.content.sources
                                      .map(
                                        (source) => ListTile(
                                          title: Text(source.title),
                                          trailing: const Icon(
                                            Icons.open_in_new,
                                          ),
                                          onTap: () => openLearningImageSource(
                                            context,
                                            source.url,
                                          ),
                                        ),
                                      )
                                      .toList(),
                                );
                              },
                            ),
                            const SizedBox(height: 12),
                          ],
                          _WordPronunciationHeader(
                            key: ValueKey((card.id, card.word)),
                            word: card.word,
                            canSpeak: canSpeak,
                          ),
                          _KkPronunciation(
                            key: ValueKey(card.word),
                            word: card.word,
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (!isPreview) ...[
                                _InfoChip(
                                  icon: Icons.calendar_today,
                                  label: '建立日 ${formatDate(card.createdAt)}',
                                ),
                                _InfoChip(
                                  icon: Icons.schedule,
                                  label: card.isMastered
                                      ? '狀態 ${card.reviewState.label}'
                                      : card.hasCompletedReviewSchedule
                                      ? '狀態 已完成複習週期'
                                      : '下次複習 ${formatDate(card.nextReviewDate)}',
                                ),
                              ],
                              _InfoChip(
                                icon: Icons.translate,
                                label:
                                    '${card.partsOfSpeechLabel} · $meaningText',
                              ),
                              if (card.isMastered)
                                _InfoChip(
                                  icon: Icons.school_outlined,
                                  label: card.masteredAt == null
                                      ? '已掌握'
                                      : '已掌握 ${formatDate(card.masteredAt!)}',
                                ),
                              if (!isPreview && !card.isMastered &&
                                  card.hasCompletedReviewSchedule)
                                const _InfoChip(
                                  icon: Icons.check_circle_outline,
                                  label: '已完成完整複習週期',
                                ),
                              if (builtin != null && builtin.sourcePage > 0)
                                _InfoChip(
                                  icon: Icons.book_outlined,
                                  label: '來源頁碼 ${builtin.sourcePage}',
                                ),
                              if (builtin?.difficultyLevel case final int level)
                                _InfoChip(
                                  icon: Icons.bar_chart,
                                  label: '難度級數 $level',
                                ),
                              if (!isPreview && card.needsCompletion)
                                _InfoChip(
                                  icon: Icons.edit_note,
                                  label:
                                      '待補：${card.missingFieldLabels.join('、')}',
                                ),
                              if (card.isDifficult)
                                const _InfoChip(
                                  icon: Icons.psychology_alt_outlined,
                                  label: '需要加強',
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          if (isPreview)
                            FilledButton.icon(
                              onPressed: onAdd,
                              icon: const Icon(Icons.add),
                              label: const Text('加入複習庫'),
                            )
                          else Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                try {
                                  if (card.isMastered) {
                                    await notifier.resumeReview(card);
                                  } else if (card.hasCompletedReviewSchedule) {
                                    final confirmed = await showDialog<bool>(
                                      context: context,
                                      builder: (dialogContext) => AlertDialog(
                                        title: const Text('再複習一輪'),
                                        content: Text(
                                          '「${card.word}」將從第一階段重新開始，今天就會加入複習。'
                                          '單字內容與過往複習紀錄都會保留。',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(
                                              dialogContext,
                                              false,
                                            ),
                                            child: const Text('取消'),
                                          ),
                                          FilledButton(
                                            onPressed: () => Navigator.pop(
                                              dialogContext,
                                              true,
                                            ),
                                            child: const Text('開始複習'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirmed != true) {
                                      return;
                                    }
                                    await notifier.restartReviewCycle(card);
                                  } else {
                                    final confirmed = await showDialog<bool>(
                                      context: context,
                                      builder: (dialogContext) => AlertDialog(
                                        title: const Text('標記為已掌握'),
                                        content: Text(
                                          '「${card.word}」將提前結束複習，之後不再出現在今日複習。',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(
                                              dialogContext,
                                              false,
                                            ),
                                            child: const Text('取消'),
                                          ),
                                          FilledButton(
                                            onPressed: () => Navigator.pop(
                                              dialogContext,
                                              true,
                                            ),
                                            child: const Text('確認'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirmed != true) {
                                      return;
                                    }
                                    await notifier.markMastered(card);
                                  }
                                } catch (error) {
                                  if (!context.mounted) {
                                    return;
                                  }
                                  final message = card.isMastered
                                      ? '重新加入複習失敗，請稍後再試'
                                      : card.hasCompletedReviewSchedule
                                      ? '重新開始複習失敗，請稍後再試'
                                      : '標記已掌握失敗，請稍後再試';
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(message)),
                                  );
                                }
                              },
                              icon: Icon(
                                card.isMastered ||
                                        card.hasCompletedReviewSchedule
                                    ? Icons.restart_alt
                                    : Icons.school_outlined,
                              ),
                              label: Text(
                                card.isMastered
                                    ? '重新加入複習'
                                    : card.hasCompletedReviewSchedule
                                    ? '再複習一輪'
                                    : '標記已掌握',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                  const SizedBox(height: 16),
                  if (memoryHint.isNotEmpty) ...[
                    SectionCard(
                      title: '記憶聯想',
                      subtitle: '幫助你把單字和生活畫面連在一起',
                      child: Text(memoryHint),
                    ),
                    const SizedBox(height: 16),
                  ],
                  SectionCard(
                    title: '標籤',
                    subtitle: '共 ${tags.length} 個',
                    child: tags.isEmpty
                        ? const Text('尚未設定標籤')
                        : Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: tags
                                .map(
                                  (tag) => _InfoChip(
                                    icon: Icons.label_outline,
                                    label: tag,
                                  ),
                                )
                                .toList(growable: false),
                          ),
                  ),
                  const SizedBox(height: 16),
                  SectionCard(
                    title: '例句',
                    trailing: isPreview ? null : AiSentenceButton(card: card),
                    subtitle: '共 ${card.sentences.length} 句',
                    child: card.sentences.isEmpty
                        ? const Text('尚未填寫例句')
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: card.sentences
                                .map(
                                  (sentence) => Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: _SentenceRow(
                                      sentence: sentence,
                                      canSpeak: canSpeak,
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                  ),
                  const SizedBox(height: 16),
                  if (!isPreview &&
                      !kIsWeb &&
                      defaultTargetPlatform == TargetPlatform.iOS) ...[
                    OutlinedButton.icon(
                      icon: const Icon(Icons.record_voice_over_outlined),
                      label: const Text('AI 口說練習'),
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => VoicePracticePage(card: card),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  WordExtensionSection(key: ValueKey(card.id), card: card),
                  if (!isPreview) ...[
                    const SizedBox(height: 16),
                    SectionCard(
                      title: '複習紀錄',
                      subtitle: '完成 ${card.history.length} 次',
                      child: card.history.isEmpty
                          ? const Text('尚未完成任何複習')
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: List.generate(card.history.length, (
                                index,
                              ) {
                                final date = card.history[index];
                                final rating = card.alignedReviewRatings[index];
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    '• ${formatDate(date)} · ${rating.label}',
                                  ),
                                );
                              }, growable: false),
                            ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteWord(BuildContext context, String id) async {
    final notifier = context.read<WordsNotifier>();
    final card = notifier.findById(id);
    if (card == null) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('刪除單字'),
          content: Text('確定要刪除「${card.word}」嗎？這個動作無法直接復原。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.error,
                foregroundColor: colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('刪除'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !context.mounted) {
      return;
    }

    final latestCard = notifier.findById(id);
    if (latestCard == null) {
      return;
    }
    await notifier.deleteWord(latestCard);
    if (context.mounted) {
      Navigator.pop(context);
    }
  }
}

enum _WordDetailAction { delete }

class _WordPronunciationHeader extends StatelessWidget {
  const _WordPronunciationHeader({
    super.key,
    required this.word,
    required this.canSpeak,
  });

  final String word;
  final bool canSpeak;

  Future<void> _play(BuildContext context, {required bool slow}) async {
    final pronunciation = context.read<PronunciationService>();
    final ok = slow
        ? await pronunciation.speakSlowly(word)
        : await pronunciation.speak(word);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('發音失敗，請確認裝置語音可用')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      spacing: 12,
      overflowSpacing: 4,
      children: [
        Text(word, style: Theme.of(context).textTheme.headlineSmall),
        WordPronunciationControls(
          enabled: canSpeak,
          onPlay: () => _play(context, slow: false),
          onPlaySlow: () => _play(context, slow: true),
          playTooltip: canSpeak ? '播放發音' : '請先到設定啟用發音',
          slowTooltip: canSpeak ? '慢速播放發音' : '請先到設定啟用發音',
        ),
      ],
    );
  }
}

class _KkPronunciation extends StatefulWidget {
  const _KkPronunciation({super.key, required this.word});

  final String word;

  @override
  State<_KkPronunciation> createState() => _KkPronunciationState();
}

class _KkPronunciationState extends State<_KkPronunciation> {
  Future<List<KkReading>>? _readings;

  @override
  void initState() {
    super.initState();
    _readings = context.read<KkPronunciationRepository?>()?.lookup(widget.word);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<KkReading>>(
      future: _readings,
      builder: (context, snapshot) {
        final readings = snapshot.data;
        if (readings == null || readings.isEmpty) {
          return const SizedBox.shrink();
        }

        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final reading in readings)
                Text(
                  [
                    'KK（美式）',
                    PartOfSpeech.values
                        .where((part) => part.name == reading.partOfSpeech)
                        .firstOrNull
                        ?.label,
                    reading.form,
                    reading.usage,
                    '[${reading.kk}]',
                  ].nonNulls.join(' '),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0B6E99).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Icon(icon, size: 16, color: const Color(0xFF0B6E99)),
            ),
            const TextSpan(text: ' '),
            TextSpan(text: label),
          ],
        ),
        softWrap: true,
      ),
    );
  }
}

class _SentenceRow extends StatelessWidget {
  const _SentenceRow({required this.sentence, required this.canSpeak});

  final String sentence;
  final bool canSpeak;

  @override
  Widget build(BuildContext context) {
    final pronunciationService = context.read<PronunciationService>();
    final speakableText = pronunciationService.extractEnglishUtterance(
      sentence,
    );
    final canSpeakSentence = canSpeak && speakableText != null;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('• $sentence'),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          onPressed: canSpeakSentence
              ? () async {
                  final ok = await pronunciationService.speak(speakableText);
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('例句發音失敗，請確認裝置語音可用')),
                    );
                  }
                }
              : null,
          icon: const Icon(Icons.volume_up_outlined),
          tooltip: canSpeakSentence ? '播放例句發音' : '此句目前沒有可朗讀的英文內容',
        ),
      ],
    );
  }
}
