import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../domain/models/word_card.dart';
import '../state/settings_notifier.dart';
import '../state/words_notifier.dart';
import '../widgets/app_background.dart';
import '../widgets/section_card.dart';
import '../widgets/word_pronunciation_button.dart';

enum TagQuizMode {
  enToZhFlashcard,
  zhToEnFlashcard,
  enToZhMultipleChoice,
}

extension TagQuizModeInfo on TagQuizMode {
  String get label {
    switch (this) {
      case TagQuizMode.enToZhFlashcard:
        return '英 → 中（翻牌）';
      case TagQuizMode.zhToEnFlashcard:
        return '中 → 英（翻牌）';
      case TagQuizMode.enToZhMultipleChoice:
        return '英 → 中（4 選 1）';
    }
  }

  String get description {
    switch (this) {
      case TagQuizMode.enToZhFlashcard:
        return '看英文與發音回想中文意思，最快速掃完整批單字。';
      case TagQuizMode.zhToEnFlashcard:
        return '看中文與詞性回想英文單字，可點開首字母提示。';
      case TagQuizMode.enToZhMultipleChoice:
        return '從同詞性或同標籤的單字中選出正確中文意思。';
    }
  }

  IconData get icon {
    switch (this) {
      case TagQuizMode.enToZhFlashcard:
        return Icons.style_outlined;
      case TagQuizMode.zhToEnFlashcard:
        return Icons.translate_outlined;
      case TagQuizMode.enToZhMultipleChoice:
        return Icons.quiz_outlined;
    }
  }
}

class TagQuizConfig {
  const TagQuizConfig({
    required this.mode,
    required this.shuffle,
  });

  final TagQuizMode mode;
  final bool shuffle;
}

Future<TagQuizConfig?> showTagQuizStartSheet(
  BuildContext context, {
  required String scopeLabel,
  required int wordCount,
  TagQuizMode initialMode = TagQuizMode.enToZhFlashcard,
  bool initialShuffle = true,
}) {
  return showModalBottomSheet<TagQuizConfig>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      return _TagQuizStartSheet(
        scopeLabel: scopeLabel,
        wordCount: wordCount,
        initialMode: initialMode,
        initialShuffle: initialShuffle,
      );
    },
  );
}

class _TagQuizStartSheet extends StatefulWidget {
  const _TagQuizStartSheet({
    required this.scopeLabel,
    required this.wordCount,
    required this.initialMode,
    required this.initialShuffle,
  });

  final String scopeLabel;
  final int wordCount;
  final TagQuizMode initialMode;
  final bool initialShuffle;

  @override
  State<_TagQuizStartSheet> createState() => _TagQuizStartSheetState();
}

class _TagQuizStartSheetState extends State<_TagQuizStartSheet> {
  late TagQuizMode _mode = widget.initialMode;
  late bool _shuffle = widget.initialShuffle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + bottomPadding),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '開始測驗',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${widget.scopeLabel} · 共 ${widget.wordCount} 個單字',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Colors.black54,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '選擇題型',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: Colors.black87,
                ),
              ),
              const SizedBox(height: 8),
              for (final mode in TagQuizMode.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _ModeOptionTile(
                    mode: mode,
                    selected: _mode == mode,
                    onTap: () {
                      setState(() {
                        _mode = mode;
                      });
                    },
                  ),
                ),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('隨機打亂順序'),
                subtitle: const Text('避免記住單字在列表中的位置'),
                value: _shuffle,
                onChanged: (value) {
                  setState(() {
                    _shuffle = value;
                  });
                },
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 16,
                    color: Colors.black45,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '純練習模式：不會更動原本的複習排程。結算時可選擇把答錯的字排回今日複習。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.black54,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(
                    context,
                    TagQuizConfig(mode: _mode, shuffle: _shuffle),
                  );
                },
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text('開始測驗（${widget.wordCount} 題）'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeOptionTile extends StatelessWidget {
  const _ModeOptionTile({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final TagQuizMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return Material(
      color: selected ? primary.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.03),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? primary : Colors.black12,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                mode.icon,
                color: selected ? primary : Colors.black54,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mode.label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: selected ? primary : Colors.black87,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      mode.description,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: selected ? primary : Colors.black38,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TagQuizPage extends StatefulWidget {
  const TagQuizPage({
    super.key,
    required this.scopeLabel,
    required this.cards,
    required this.config,
    this.randomSeed,
  });

  final String scopeLabel;
  final List<WordCard> cards;
  final TagQuizConfig config;
  final int? randomSeed;

  @override
  State<TagQuizPage> createState() => _TagQuizPageState();
}

class _TagQuizPageState extends State<TagQuizPage> {
  late final math.Random _random = math.Random(widget.randomSeed);
  late List<WordCard> _fullPool;
  late List<WordCard> _roundCards;
  late int _roundNumber;
  int _currentIndex = 0;
  bool _answerRevealed = false;
  bool _showFirstLetterHint = false;
  bool _showExtraHint = false;
  String? _selectedChoice;
  final List<WordCard> _correctCards = <WordCard>[];
  final List<WordCard> _missedCards = <WordCard>[];
  final Map<String, List<String>> _choiceCache = <String, List<String>>{};
  bool _requeuedMissed = false;
  bool _isRequeuing = false;

  bool get _isRoundFinished => _currentIndex >= _roundCards.length;
  bool get _hasProgress => _correctCards.isNotEmpty || _missedCards.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _fullPool = List<WordCard>.unmodifiable(widget.cards);
    _roundNumber = 1;
    _startRound(_fullPool, resetRequeuedFlag: true);
  }

  void _startRound(
    List<WordCard> source, {
    required bool resetRequeuedFlag,
  }) {
    final nextCards = List<WordCard>.from(source);
    if (widget.config.shuffle && nextCards.length > 1) {
      nextCards.shuffle(_random);
    }
    _roundCards = nextCards;
    _currentIndex = 0;
    _answerRevealed = false;
    _showFirstLetterHint = false;
    _showExtraHint = false;
    _selectedChoice = null;
    _correctCards.clear();
    _missedCards.clear();
    _choiceCache.clear();
    if (resetRequeuedFlag) {
      _requeuedMissed = false;
    }
  }

  List<String> _optionsFor(WordCard target, List<WordCard> allWords) {
    return _choiceCache.putIfAbsent(target.id, () {
      final correctMeaning = _displayMeaning(target);
      final used = <String>{_meaningKey(correctMeaning)};
      final distractors = <String>[];

      bool tryAdd(WordCard candidate) {
        if (candidate.id == target.id || candidate.isDeleted) {
          return false;
        }
        final meaning = candidate.meaning.trim();
        if (meaning.isEmpty) {
          return false;
        }
        final key = _meaningKey(meaning);
        if (!used.add(key)) {
          return false;
        }
        distractors.add(meaning);
        return true;
      }

      final targetPos = target.partsOfSpeech.toSet();
      bool sharesPos(WordCard card) =>
          card.partsOfSpeech.any((pos) => targetPos.contains(pos));

      final samePoolSamePos = _fullPool.where(sharesPos).toList()
        ..shuffle(_random);
      final samePoolOtherPos = _fullPool.where((c) => !sharesPos(c)).toList()
        ..shuffle(_random);
      final globalSamePos = allWords.where(sharesPos).toList()
        ..shuffle(_random);
      final globalOtherPos = allWords.where((c) => !sharesPos(c)).toList()
        ..shuffle(_random);

      for (final group in [
        samePoolSamePos,
        samePoolOtherPos,
        globalSamePos,
        globalOtherPos,
      ]) {
        for (final candidate in group) {
          if (distractors.length >= 3) {
            break;
          }
          tryAdd(candidate);
        }
        if (distractors.length >= 3) {
          break;
        }
      }

      final options = <String>[correctMeaning, ...distractors];
      options.shuffle(_random);
      return List<String>.unmodifiable(options);
    });
  }

  String _displayMeaning(WordCard card) {
    final trimmed = card.meaning.trim();
    return trimmed.isEmpty ? '（未填中文意義）' : trimmed;
  }

  String _meaningKey(String value) {
    return value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  String _firstLetterHint(String word) {
    final trimmed = word.trim();
    if (trimmed.isEmpty) {
      return '';
    }
    if (trimmed.length == 1) {
      return trimmed;
    }
    final buffer = StringBuffer(trimmed[0]);
    for (var i = 1; i < trimmed.length; i++) {
      final ch = trimmed[i];
      if (ch == ' ' || ch == '-' || ch == '\'') {
        buffer.write(ch);
      } else {
        buffer.write(' _');
      }
    }
    return buffer.toString();
  }

  void _recordAnswer({required bool knewIt}) {
    final card = _roundCards[_currentIndex];
    setState(() {
      if (knewIt) {
        _correctCards.add(card);
      } else {
        _missedCards.add(card);
      }
      _currentIndex++;
      _answerRevealed = false;
      _showFirstLetterHint = false;
      _showExtraHint = false;
      _selectedChoice = null;
    });
  }

  void _selectChoice(WordCard card, String option) {
    if (_selectedChoice != null) {
      return;
    }
    setState(() {
      _selectedChoice = option;
      _answerRevealed = true;
    });
  }

  void _advanceAfterChoice(WordCard card) {
    final chosen = _selectedChoice;
    if (chosen == null) {
      return;
    }
    final isCorrect =
        _meaningKey(chosen) == _meaningKey(_displayMeaning(card));
    _recordAnswer(knewIt: isCorrect);
  }

  void _retryMissedOnly() {
    if (_missedCards.isEmpty) {
      return;
    }
    final missedSnapshot = List<WordCard>.from(_missedCards);
    setState(() {
      _roundNumber++;
      _startRound(missedSnapshot, resetRequeuedFlag: true);
    });
  }

  void _restartAll() {
    setState(() {
      _roundNumber++;
      _startRound(_fullPool, resetRequeuedFlag: true);
    });
  }

  Future<void> _requeueMissedIntoToday(WordsNotifier notifier) async {
    if (_missedCards.isEmpty || _requeuedMissed || _isRequeuing) {
      return;
    }
    setState(() {
      _isRequeuing = true;
    });
    try {
      for (final card in _missedCards) {
        final latest = notifier.findById(card.id) ?? card;
        await notifier.restartReviewCycle(latest);
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _requeuedMissed = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已將 ${_missedCards.length} 個答錯的單字排回今日複習'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isRequeuing = false;
        });
      }
    }
  }

  Future<bool> _confirmExit() async {
    if (_isRoundFinished || !_hasProgress) {
      return true;
    }
    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('離開測驗？'),
        content: const Text('目前這一輪還沒測完，離開後將不會保留本次作答進度。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('繼續測驗'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('離開'),
          ),
        ],
      ),
    );
    return shouldExit ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final notifier = context.watch<WordsNotifier>();
    final showImages = context.watch<SettingsNotifier>().showImages;

    return PopScope(
      canPop: _isRoundFinished || !_hasProgress,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) {
          return;
        }
        final exit = await _confirmExit();
        if (exit && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _roundNumber > 1
                ? '${widget.scopeLabel}（第 $_roundNumber 輪）'
                : widget.scopeLabel,
          ),
        ),
        body: AppBackground(
          child: SafeArea(
            child: _roundCards.isEmpty
                ? const Center(child: Text('沒有可以測驗的單字'))
                : _isRoundFinished
                ? _buildSummary(context, notifier)
                : _buildQuizBody(
                    context,
                    card: _roundCards[_currentIndex],
                    allWords: notifier.words,
                    showImages: showImages,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuizBody(
    BuildContext context, {
    required WordCard card,
    required List<WordCard> allWords,
    required bool showImages,
  }) {
    final theme = Theme.of(context);
    final total = _roundCards.length;
    final progressValue = (_currentIndex + 1) / total;
    final mode = widget.config.mode;
    final isMultipleChoice = mode == TagQuizMode.enToZhMultipleChoice;
    final isZhToEn = mode == TagQuizMode.zhToEnFlashcard;
    final hasImage =
        showImages &&
        ((card.imageBytes != null && card.imageBytes!.isNotEmpty) ||
            (card.imagePath != null && File(card.imagePath!).existsSync()));
    final hasSentence = card.sentences.any((s) => s.trim().isNotEmpty);
    final hasMemoryHint = card.memoryHint.trim().isNotEmpty;
    final options = isMultipleChoice ? _optionsFor(card, allWords) : const <String>[];
    final correctMeaning = _displayMeaning(card);
    final choiceSelected = _selectedChoice != null;
    final choiceIsCorrect =
        choiceSelected &&
        _meaningKey(_selectedChoice!) == _meaningKey(correctMeaning);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            children: [
              Row(
                children: [
                  Text(
                    '第 ${_currentIndex + 1} / $total 題',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      mode.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '對 ${_correctCards.length}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: const Color(0xFF1B7F4B),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '錯 ${_missedCards.length}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: const Color(0xFFB42318),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progressValue,
                  minHeight: 6,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            children: [
              _QuizCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isZhToEn) ...[
                      Text(
                        card.partsOfSpeechLabel,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        correctMeaning,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      if (!_answerRevealed && _showFirstLetterHint) ...[
                        const SizedBox(height: 14),
                        Text(
                          _firstLetterHint(card.word),
                          style: theme.textTheme.titleMedium?.copyWith(
                            letterSpacing: 1.5,
                            color: Colors.black54,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ] else ...[
                      Text(
                        card.partsOfSpeechLabel,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              card.word,
                              style: theme.textTheme.headlineLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          const SizedBox(width: 8),
                          WordPronunciationButton(
                            word: card.word,
                            showSlowToggle: true,
                          ),
                        ],
                      ),
                    ],
                    if (!_answerRevealed &&
                        (hasMemoryHint || (isZhToEn && card.word.isNotEmpty))) ...[
                      const SizedBox(height: 14),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (isZhToEn && !_showFirstLetterHint)
                            ActionChip(
                              avatar: const Icon(Icons.text_fields, size: 16),
                              label: const Text('首字母提示'),
                              onPressed: () {
                                setState(() {
                                  _showFirstLetterHint = true;
                                });
                              },
                            ),
                          if (hasMemoryHint && !_showExtraHint)
                            ActionChip(
                              avatar: const Icon(Icons.lightbulb_outline, size: 16),
                              label: const Text('記憶提示'),
                              onPressed: () {
                                setState(() {
                                  _showExtraHint = true;
                                });
                              },
                            ),
                        ],
                      ),
                    ],
                    if (!_answerRevealed && _showExtraHint && hasMemoryHint) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF8E1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          card.memoryHint.trim(),
                          style: theme.textTheme.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                    if (_answerRevealed) ...[
                      const SizedBox(height: 18),
                      const Divider(),
                      const SizedBox(height: 14),
                      if (isZhToEn)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                card.word,
                                style: theme.textTheme.headlineMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.primary,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                            const SizedBox(width: 8),
                            WordPronunciationButton(
                              word: card.word,
                              showSlowToggle: true,
                            ),
                          ],
                        )
                      else
                        Text(
                          correctMeaning,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: choiceSelected
                                ? (choiceIsCorrect
                                      ? const Color(0xFF1B7F4B)
                                      : const Color(0xFFB42318))
                                : theme.colorScheme.primary,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      if (hasMemoryHint) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF8E1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '提示：${card.memoryHint.trim()}',
                            style: theme.textTheme.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                      if (hasSentence) ...[
                        const SizedBox(height: 12),
                        Text(
                          card.sentences
                              .firstWhere((s) => s.trim().isNotEmpty)
                              .trim(),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: Colors.black87,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                      if (hasImage) ...[
                        const SizedBox(height: 14),
                        Center(child: _QuizImage(card: card)),
                      ],
                    ],
                  ],
                ),
              ),
              if (isMultipleChoice) ...[
                const SizedBox(height: 14),
                if (options.length < 2)
                  _QuizCard(
                    child: Text(
                      '目前單字庫中的中文意義太少，無法組成選擇題，請直接點擊下方判斷是否熟悉。',
                      style: theme.textTheme.bodyMedium,
                    ),
                  )
                else
                  for (var i = 0; i < options.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ChoiceButton(
                        indexLabel: String.fromCharCode(65 + i),
                        label: options[i],
                        state: _choiceStateFor(
                          option: options[i],
                          correctMeaning: correctMeaning,
                        ),
                        onTap: choiceSelected
                            ? null
                            : () => _selectChoice(card, options[i]),
                      ),
                    ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: isMultipleChoice
              ? (choiceSelected
                    ? SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () => _advanceAfterChoice(card),
                          icon: Icon(
                            _currentIndex + 1 >= total
                                ? Icons.flag_outlined
                                : Icons.arrow_forward,
                          ),
                          label: Text(
                            _currentIndex + 1 >= total ? '看結果' : '下一題',
                          ),
                        ),
                      )
                    : (options.length < 2
                          ? _buildFlashcardJudgeRow()
                          : const SizedBox.shrink()))
              : (_answerRevealed
                    ? _buildFlashcardJudgeRow()
                    : SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () {
                            setState(() {
                              _answerRevealed = true;
                            });
                          },
                          icon: const Icon(Icons.visibility_outlined),
                          label: const Text('顯示答案'),
                        ),
                      )),
        ),
      ],
    );
  }

  _ChoiceState _choiceStateFor({
    required String option,
    required String correctMeaning,
  }) {
    final selected = _selectedChoice;
    if (selected == null) {
      return _ChoiceState.idle;
    }
    final isCorrect = _meaningKey(option) == _meaningKey(correctMeaning);
    final isChosen = _meaningKey(option) == _meaningKey(selected);
    if (isCorrect) {
      return _ChoiceState.correct;
    }
    if (isChosen) {
      return _ChoiceState.wrong;
    }
    return _ChoiceState.dimmed;
  }

  Widget _buildFlashcardJudgeRow() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFB42318),
              side: const BorderSide(color: Color(0xFFB42318)),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: () => _recordAnswer(knewIt: false),
            icon: const Icon(Icons.close_rounded),
            label: const Text('不會'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF1B7F4B),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: () => _recordAnswer(knewIt: true),
            icon: const Icon(Icons.check_rounded),
            label: const Text('會了'),
          ),
        ),
      ],
    );
  }

  Widget _buildSummary(BuildContext context, WordsNotifier notifier) {
    final theme = Theme.of(context);
    final total = _roundCards.length;
    final correct = _correctCards.length;
    final missed = _missedCards.length;
    final accuracy = total == 0 ? 0 : ((correct / total) * 100).round();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      children: [
        _QuizCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Icon(
                missed == 0
                    ? Icons.celebration_outlined
                    : Icons.fact_check_outlined,
                size: 44,
                color: missed == 0
                    ? const Color(0xFF1B7F4B)
                    : theme.colorScheme.primary,
              ),
              const SizedBox(height: 10),
              Text(
                missed == 0 ? '全部答對！' : '這一輪完成了',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$correct / $total 答對（$accuracy%）',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: Colors.black87,
                ),
              ),
              const SizedBox(height: 16),
              if (missed > 0) ...[
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _retryMissedOnly,
                    icon: const Icon(Icons.replay_rounded),
                    label: Text('只重測答錯的 $missed 個字'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _requeuedMissed || _isRequeuing
                        ? null
                        : () => _requeueMissedIntoToday(notifier),
                    icon: _isRequeuing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            _requeuedMissed
                                ? Icons.check_circle_outline
                                : Icons.event_repeat_outlined,
                          ),
                    label: Text(
                      _requeuedMissed
                          ? '已排回今日複習'
                          : '把答錯的字排回今日複習',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _restartAll,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text('全部再測一次（${_fullPool.length} 題）'),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('回到單字列表'),
              ),
            ],
          ),
        ),
        if (missed > 0) ...[
          const SizedBox(height: 16),
          SectionCard(
            title: '答錯的單字（$missed）',
            child: Column(
              children: [
                for (var i = 0; i < _missedCards.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_missedCards[i].word),
                    subtitle: Text(
                      '${_displayMeaning(_missedCards[i])} · ${_missedCards[i].partsOfSpeechLabel}',
                    ),
                    trailing: WordPronunciationButton(
                      word: _missedCards[i].word,
                    ),
                    onTap: () => Navigator.pushNamed(
                      context,
                      '/detail',
                      arguments: _missedCards[i].id,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

enum _ChoiceState { idle, correct, wrong, dimmed }

class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({
    required this.indexLabel,
    required this.label,
    required this.state,
    required this.onTap,
  });

  final String indexLabel;
  final String label;
  final _ChoiceState state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Color background;
    final Color borderColor;
    final Color textColor;
    IconData? trailingIcon;

    switch (state) {
      case _ChoiceState.idle:
        background = Colors.white;
        borderColor = Colors.black12;
        textColor = Colors.black87;
      case _ChoiceState.correct:
        background = const Color(0xFFE6F4EA);
        borderColor = const Color(0xFF1B7F4B);
        textColor = const Color(0xFF1B7F4B);
        trailingIcon = Icons.check_circle_rounded;
      case _ChoiceState.wrong:
        background = const Color(0xFFFEE4E2);
        borderColor = const Color(0xFFB42318);
        textColor = const Color(0xFFB42318);
        trailingIcon = Icons.cancel_rounded;
      case _ChoiceState.dimmed:
        background = Colors.white.withValues(alpha: 0.7);
        borderColor = Colors.black12;
        textColor = Colors.black45;
    }

    return Material(
      color: background,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: borderColor,
              width:
                  state == _ChoiceState.correct || state == _ChoiceState.wrong
                  ? 1.6
                  : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: borderColor.withValues(alpha: 0.14),
                ),
                child: Text(
                  indexLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: textColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: textColor,
                    fontWeight:
                        state == _ChoiceState.correct ||
                            state == _ChoiceState.wrong
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
              if (trailingIcon != null) ...[
                const SizedBox(width: 8),
                Icon(trailingIcon, color: textColor, size: 22),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _QuizCard extends StatelessWidget {
  const _QuizCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _QuizImage extends StatelessWidget {
  const _QuizImage({required this.card});

  final WordCard card;

  @override
  Widget build(BuildContext context) {
    final bytes = card.imageBytes;
    Widget? image;
    if (bytes != null && bytes.isNotEmpty) {
      final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
      image = Image.memory(
        data,
        height: 160,
        fit: BoxFit.contain,
      );
    } else if (card.imagePath != null && File(card.imagePath!).existsSync()) {
      image = Image.file(
        File(card.imagePath!),
        height: 160,
        fit: BoxFit.contain,
      );
    }
    if (image == null) {
      return const SizedBox.shrink();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: image,
    );
  }
}
