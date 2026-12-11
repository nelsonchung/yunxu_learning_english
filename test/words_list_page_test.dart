import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:yunxu_learning_english/data/repositories/kk_pronunciation_repository.dart';
import 'package:yunxu_learning_english/data/repositories/settings_repository.dart';
import 'package:yunxu_learning_english/data/repositories/word_repository.dart';
import 'package:yunxu_learning_english/data/storage/image_storage.dart';
import 'package:yunxu_learning_english/domain/models/app_settings.dart';
import 'package:yunxu_learning_english/domain/models/word_card.dart';
import 'package:yunxu_learning_english/domain/services/notification_service.dart';
import 'package:yunxu_learning_english/domain/services/pronunciation_service.dart';
import 'package:yunxu_learning_english/domain/services/review_schedule_service.dart';
import 'package:yunxu_learning_english/domain/services/sort_service.dart';
import 'package:yunxu_learning_english/domain/services/word_contribution_import_service.dart';
import 'package:yunxu_learning_english/presentation/pages/words_list_page.dart';
import 'package:yunxu_learning_english/presentation/state/settings_notifier.dart';
import 'package:yunxu_learning_english/presentation/state/words_notifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('單字列表在發音控制換行時仍將單字對齊例句左緣', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const examples = {
      'internationalization': 'Internationalization takes planning.',
      'cabbage': 'I bought a cabbage at the market.',
      'sore': 'I have a sore throat.',
    };
    await _pumpWordsListPage(
      tester,
      pronunciationService: _FakePronunciationService(),
      showImages: true,
      initialCards: [
        for (final MapEntry(key: word, value: sentence) in examples.entries)
          _wordCard(id: word, word: word, meaning: '詞義', sentences: [sentence]),
      ],
    );

    final listScroll = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );
    for (final MapEntry(key: word, value: sentence) in examples.entries) {
      await tester.scrollUntilVisible(
        find.text(sentence),
        120,
        scrollable: listScroll,
      );
      final title = tester.getRect(find.text(word));
      final example = tester.getRect(find.text(sentence));
      final playback = tester.getRect(find.byTooltip('播放「$word」的發音'));
      expect(title.left, example.left, reason: word);
      if (word == 'internationalization') {
        expect(playback.top, greaterThan(title.bottom));
      }
      if (word == 'sore') {
        expect(playback.center.dy, title.center.dy);
      }
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('單字列表可以逐張播放正常與慢速發音', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final pronunciationService = _FakePronunciationService();
    await _pumpWordsListPage(
      tester,
      pronunciationService: pronunciationService,
      initialCards: [
        _wordCard(id: '1', word: 'apple', meaning: '蘋果'),
        _wordCard(id: '2', word: 'bread', meaning: '麵包'),
      ],
    );

    final listScroll = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );
    for (final word in ['apple', 'bread']) {
      final playButton = find.byTooltip('播放「$word」的發音');
      final slowButton = find.byTooltip('慢速播放「$word」的發音');
      await tester.scrollUntilVisible(playButton, 150, scrollable: listScroll);
      await tester.tap(playButton);
      await tester.pumpAndSettle();
      expect(find.byType(WordsListPage), findsOneWidget);

      if (word == 'apple') {
        await tester.tap(slowButton);
        await tester.pumpAndSettle();
        expect(find.byType(WordsListPage), findsOneWidget);
      }
    }
    expect(pronunciationService.spokenWords, ['apple', 'bread']);
    expect(pronunciationService.slowSpokenWords, ['apple']);

    final settings = tester
        .element(find.byType(WordsListPage))
        .read<SettingsNotifier>();
    await settings.setPronunciationEnabled(false);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.volume_up_outlined), findsNothing);
    expect(find.text('慢'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('bread'),
      150,
      scrollable: listScroll,
    );
    await tester.tap(find.text('bread'));
    await tester.pumpAndSettle();
    expect(find.text('單字詳情 2'), findsOneWidget);
  });

  testWidgets('單字列表預設依建立時間由新到舊，仍可切換為字母排序', (tester) async {
    final notifier = await _pumpWordsListPage(
      tester,
      initialCards: [
        _wordCard(
          id: '1',
          word: 'apple',
          meaning: '蘋果',
        ).copyWith(createdAt: DateTime(2026, 10, 1)),
        _wordCard(
          id: '2',
          word: 'zebra',
          meaning: '斑馬',
        ).copyWith(createdAt: DateTime(2026, 10, 2)),
      ],
    );

    expect(notifier.sortMode, SortMode.createdAtDesc);
    expect(
      tester.getTopLeft(find.text('zebra')).dy,
      lessThan(tester.getTopLeft(find.text('apple')).dy),
    );

    await tester.tap(find.text('A → Z'));
    await tester.pumpAndSettle();

    expect(notifier.sortMode, SortMode.alphabetAsc);
    expect(
      tester.getTopLeft(find.text('apple')).dy,
      lessThan(tester.getTopLeft(find.text('zebra')).dy),
    );
  });

  testWidgets('搜尋英文單字會只顯示符合 word 的卡片', (tester) async {
    await _pumpWordsListPage(
      tester,
      initialCards: [
        _wordCard(id: '1', word: 'apple', meaning: '蘋果'),
        _wordCard(id: '2', word: 'bread', meaning: '麵包'),
      ],
    );

    await tester.enterText(find.byType(TextField), 'app');
    await tester.pump();

    expect(find.text('apple'), findsOneWidget);
    expect(find.text('bread'), findsNothing);
  });

  testWidgets('搜尋中文意思會顯示符合 meaning 的卡片', (tester) async {
    await _pumpWordsListPage(
      tester,
      initialCards: [
        _wordCard(id: '1', word: 'apple', meaning: '蘋果'),
        _wordCard(id: '2', word: 'bread', meaning: '麵包'),
      ],
    );

    await tester.enterText(find.byType(TextField), '蘋果');
    await tester.pump();

    expect(find.text('apple'), findsOneWidget);
    expect(find.text('bread'), findsNothing);
  });

  testWidgets('搜尋不會比對例句內容', (tester) async {
    await _pumpWordsListPage(
      tester,
      initialCards: [
        _wordCard(
          id: '1',
          word: 'comet',
          meaning: '彗星',
          sentences: const ['The comet crossed the quiet orbit.'],
        ),
      ],
    );

    await tester.enterText(find.byType(TextField), 'orbit');
    await tester.pump();

    expect(find.text('comet'), findsNothing);
    expect(find.text('找不到符合搜尋的單字'), findsOneWidget);
  });

  testWidgets('清除搜尋後恢復目前列表', (tester) async {
    await _pumpWordsListPage(
      tester,
      initialCards: [
        _wordCard(id: '1', word: 'apple', meaning: '蘋果'),
        _wordCard(id: '2', word: 'bread', meaning: '麵包'),
      ],
    );

    await tester.enterText(find.byType(TextField), 'app');
    await tester.pump();

    expect(find.text('apple'), findsOneWidget);
    expect(find.text('bread'), findsNothing);

    await tester.tap(find.widgetWithIcon(IconButton, Icons.close));
    await tester.pump();

    expect(find.text('apple'), findsOneWidget);
    expect(find.text('bread'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      isEmpty,
    );
  });

  testWidgets('搜尋可以和待補篩選疊加', (tester) async {
    await _pumpWordsListPage(
      tester,
      initialCards: [
        _wordCard(id: '1', word: 'apple', meaning: '蘋果', sentences: const []),
        _wordCard(id: '2', word: 'application', meaning: '應用'),
        _wordCard(id: '3', word: 'bread', meaning: '麵包'),
      ],
    );

    await tester.enterText(find.byType(TextField), 'app');
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, '只看待補 1'));
    await tester.pump();

    expect(find.text('apple'), findsOneWidget);
    expect(find.text('application'), findsNothing);
    expect(find.text('bread'), findsNothing);
  });

  testWidgets('點選自訂標籤可以篩選單字', (tester) async {
    await _pumpWordsListPage(
      tester,
      initialCards: [
        _wordCard(
          id: '1',
          word: 'apple',
          meaning: '蘋果',
          customTags: const ['水果'],
        ),
        _wordCard(
          id: '2',
          word: 'bread',
          meaning: '麵包',
          customTags: const ['早餐'],
        ),
      ],
    );

    await tester.tap(find.text('水果 1'));
    await tester.pump();

    expect(find.text('apple'), findsOneWidget);
    expect(find.text('bread'), findsNothing);
  });

  testWidgets('可以從所有單字刪除自訂標籤', (tester) async {
    final wordsNotifier = await _pumpWordsListPage(
      tester,
      initialCards: [
        _wordCard(
          id: '1',
          word: 'apple',
          meaning: '蘋果',
          customTags: const ['期中考', '課本A'],
        ),
        _wordCard(
          id: '2',
          word: 'bread',
          meaning: '麵包',
          customTags: const ['期中考'],
        ),
      ],
    );

    expect(find.text('期中考 2'), findsOneWidget);
    expect(find.text('課本A 1'), findsOneWidget);

    await tester.tap(find.byTooltip('刪除標籤 期中考'));
    await tester.pumpAndSettle();

    expect(find.text('刪除標籤'), findsWidgets);
    expect(find.textContaining('這會從 2 個單字移除此標籤'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '刪除標籤'));
    await tester.pumpAndSettle();

    expect(find.text('期中考 2'), findsNothing);
    expect(find.text('課本A 1'), findsOneWidget);
    expect(
      wordsNotifier.words.any((card) => card.customTags.contains('期中考')),
      isFalse,
    );
    expect(wordsNotifier.findById('1')?.customTags, contains('課本A'));
  });

  testWidgets('困難單字篩選只顯示最近反覆卡住的單字', (tester) async {
    final now = DateTime(2026, 8, 2, 10);
    await _pumpWordsListPage(
      tester,
      initialCards: [
        _wordCard(
          id: '1',
          word: 'subtle',
          meaning: '細微的',
          history: [
            now.subtract(const Duration(days: 2)),
            now.subtract(const Duration(days: 1)),
            now,
          ],
          reviewRatings: const [
            ReviewRating.forgot,
            ReviewRating.hard,
            ReviewRating.good,
          ],
        ),
        _wordCard(
          id: '2',
          word: 'steady',
          meaning: '穩定的',
          history: [now],
          reviewRatings: const [ReviewRating.good],
        ),
      ],
    );

    expect(find.text('困難單字 1'), findsOneWidget);
    expect(find.text('需要加強'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, '困難單字 1'));
    await tester.pump();

    expect(find.text('subtle'), findsOneWidget);
    expect(find.text('steady'), findsNothing);
  });

  testWidgets('單字列表顯示精簡 KK 音標，並依單一詞性優先挑選代表讀音', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final kkRepository = KkPronunciationRepository();
    await tester.runAsync(kkRepository.ensureLoaded);
    expect(kkRepository.isLoaded, isTrue);

    final appleReadings = kkRepository.lookupSync('apple');
    final recordReadings = kkRepository.lookupSync('record');
    expect(appleReadings, isNotEmpty);
    expect(recordReadings.length, greaterThan(1));

    final recordVerbReading = recordReadings.firstWhere(
      (reading) => reading.partOfSpeech == PartOfSpeech.verb.name,
    );
    final recordNounReading = recordReadings.firstWhere(
      (reading) => reading.partOfSpeech == PartOfSpeech.noun.name,
    );

    await _pumpWordsListPage(
      tester,
      kkRepository: kkRepository,
      initialCards: [
        _wordCard(
          id: 'apple',
          word: 'apple',
          meaning: '蘋果',
          sentences: const ['An apple a day.'],
        ),
        _wordCard(
          id: 'record-v',
          word: 'record',
          meaning: '記錄；錄音',
          partOfSpeech: PartOfSpeech.verb,
          sentences: const ['Please record the meeting.'],
        ),
        _wordCard(
          id: 'record-n',
          word: 'record',
          meaning: '紀錄；唱片',
          partOfSpeech: PartOfSpeech.noun,
          sentences: const ['He broke the record.'],
        ),
        _wordCard(
          id: 'custom',
          word: 'customword',
          meaning: '自訂字',
          sentences: const ['A custom word sentence.'],
        ),
      ],
    );

    final listScroll = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );

    // 1. 單一讀音詞條：顯示 [kk]，不顯示 KK（美式）前綴，且左緣與單字對齊
    final appleKkText = '[${appleReadings.first.kk}]';
    await tester.scrollUntilVisible(
      find.text(appleKkText),
      120,
      scrollable: listScroll,
    );
    expect(find.textContaining('KK（美式）'), findsNothing);
    final appleTitleRect = tester.getRect(find.text('apple'));
    final appleKkRect = tester.getRect(find.text(appleKkText));
    expect(appleKkRect.left, appleTitleRect.left);
    expect(appleKkRect.top, greaterThanOrEqualTo(appleTitleRect.bottom));

    // 2. 多讀音詞條：依單一詞性挑選代表讀音，後方加上 +N 提示
    final extraSuffix = ' +${recordReadings.length - 1}';
    final verbKkText = '[${recordVerbReading.kk}]$extraSuffix';
    await tester.scrollUntilVisible(
      find.text(verbKkText),
      120,
      scrollable: listScroll,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('record-v')),
        matching: find.text(verbKkText),
      ),
      findsOneWidget,
    );

    final nounKkText = '[${recordNounReading.kk}]$extraSuffix';
    await tester.scrollUntilVisible(
      find.text(nounKkText),
      120,
      scrollable: listScroll,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('record-n')),
        matching: find.text(nounKkText),
      ),
      findsOneWidget,
    );

    // 3. 查無 KK 音標的自建單字：不顯示音標
    await tester.scrollUntilVisible(
      find.text('customword'),
      120,
      scrollable: listScroll,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('custom')),
        matching: find.textContaining('['),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}

Future<WordsNotifier> _pumpWordsListPage(
  WidgetTester tester, {
  required List<WordCard> initialCards,
  PronunciationService? pronunciationService,
  KkPronunciationRepository? kkRepository,
  bool showImages = false,
}) async {
  final wordsNotifier = _buildWordsNotifier(initialCards: initialCards);
  await wordsNotifier.load();
  final service = pronunciationService ?? PronunciationService();
  final settingsNotifier = _buildSettingsNotifier(
    initialSettings: AppSettings.defaults().copyWith(showImages: showImages),
    pronunciationService: service,
  );

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
        ChangeNotifierProvider<SettingsNotifier>.value(value: settingsNotifier),
        Provider<PronunciationService>.value(value: service),
        if (kkRepository != null)
          Provider<KkPronunciationRepository>.value(value: kkRepository),
      ],
      child: MaterialApp(
        home: const Scaffold(body: WordsListPage()),
        routes: {
          '/detail': (context) {
            final wordId = ModalRoute.of(context)?.settings.arguments;
            return Scaffold(body: Text('單字詳情 $wordId'));
          },
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return wordsNotifier;
}

WordsNotifier _buildWordsNotifier({required List<WordCard> initialCards}) {
  final scheduleService = ReviewScheduleService();
  return WordsNotifier(
    repository: _FakeWordRepository(initialCards: initialCards),
    scheduleService: scheduleService,
    sortService: SortService(),
    imageStorage: ImageStorage(),
    wordContributionImportService: WordContributionImportService(
      scheduleService: scheduleService,
    ),
    initialSyncEnabled: false,
  );
}

SettingsNotifier _buildSettingsNotifier({
  required AppSettings initialSettings,
  required PronunciationService pronunciationService,
}) {
  return SettingsNotifier(
    repository: _FakeSettingsRepository(initialSettings: initialSettings),
    notificationService: NotificationService(),
    pronunciationService: pronunciationService,
  );
}

WordCard _wordCard({
  required String id,
  required String word,
  required String meaning,
  PartOfSpeech partOfSpeech = PartOfSpeech.noun,
  List<String> sentences = const ['This is a sample sentence.'],
  List<String> customTags = const [],
  List<DateTime> history = const [],
  List<ReviewRating> reviewRatings = const [],
}) {
  final now = DateTime.fromMillisecondsSinceEpoch(1_700_000_000_000);
  return WordCard(
    id: id,
    word: word,
    meaning: meaning,
    partOfSpeech: partOfSpeech,
    sentences: sentences,
    origin: WordOrigin.manual,
    createdAt: now.add(Duration(minutes: id.hashCode.abs() % 1000)),
    updatedAt: now,
    reviewSchedule: const [1, 2, 3],
    nextReviewIndex: 0,
    nextReviewDate: now,
    history: history,
    reviewRatings: reviewRatings,
    isDeleted: false,
    customTags: customTags,
  );
}

class _FakePronunciationService extends PronunciationService {
  final spokenWords = <String>[];
  final slowSpokenWords = <String>[];

  @override
  bool get isSupported => true;

  @override
  Future<void> applySettings(AppSettings settings) async {}

  @override
  Future<bool> speak(String text) async {
    spokenWords.add(text);
    return true;
  }

  @override
  Future<bool> speakSlowly(String text) async {
    slowSpokenWords.add(text);
    return true;
  }
}

class _FakeWordRepository implements WordRepository {
  _FakeWordRepository({required List<WordCard> initialCards})
    : _cards = List<WordCard>.from(initialCards);

  final List<WordCard> _cards;

  @override
  Future<void> add(WordCard card) async {
    _cards.add(card);
  }

  @override
  Future<void> delete(String id) async {
    _cards.removeWhere((card) => card.id == id);
  }

  @override
  Future<List<WordCard>> fetchAll({bool includeDeleted = false}) async {
    return List<WordCard>.unmodifiable(_cards);
  }

  @override
  Future<List<WordCard>> fetchDue(DateTime day) async {
    return const <WordCard>[];
  }

  @override
  Future<int> migrateImageBytesToPaths({
    required Future<String> Function(List<int> bytes) saveBytes,
  }) async {
    return 0;
  }

  @override
  Future<void> update(WordCard card) async {
    final index = _cards.indexWhere((item) => item.id == card.id);
    if (index == -1) {
      return;
    }
    _cards[index] = card;
  }
}

class _FakeSettingsRepository implements SettingsRepository {
  _FakeSettingsRepository({required AppSettings initialSettings})
    : _settings = initialSettings;

  AppSettings _settings;

  @override
  Future<AppSettings> fetch() async => _settings;

  @override
  Future<bool> hasSavedSettings() async => true;

  @override
  Future<void> save(AppSettings settings) async {
    _settings = settings;
  }
}
