import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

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
import 'package:yunxu_learning_english/presentation/pages/tag_quiz_page.dart';
import 'package:yunxu_learning_english/presentation/pages/words_list_page.dart';
import 'package:yunxu_learning_english/presentation/state/settings_notifier.dart';
import 'package:yunxu_learning_english/presentation/state/words_notifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('可從單字列表依標籤啟動測驗，並只測該標籤的單字', (tester) async {
    await _pumpApp(
      tester,
      home: const Scaffold(body: WordsListPage()),
      initialCards: [
        _wordCard(id: '1', word: 'apple', meaning: '蘋果', customTags: ['期中考']),
        _wordCard(id: '2', word: 'banana', meaning: '香蕉', customTags: ['期中考']),
        _wordCard(id: '3', word: 'carrot', meaning: '胡蘿蔔', customTags: ['期末考']),
      ],
    );

    await tester.tap(find.text('期中考 2'));
    await tester.pumpAndSettle();

    expect(find.text('開始測驗這 2 個單字'), findsOneWidget);
    await tester.tap(find.text('開始測驗這 2 個單字'));
    await tester.pumpAndSettle();

    expect(find.text('開始測驗'), findsOneWidget);
    expect(find.text('標籤「期中考」 · 共 2 個單字'), findsOneWidget);

    await tester.tap(find.text('開始測驗（2 題）'));
    await tester.pumpAndSettle();

    expect(find.byType(TagQuizPage), findsOneWidget);
    expect(find.text('第 1 / 2 題'), findsOneWidget);
    expect(find.text('carrot'), findsNothing);
  });

  testWidgets('翻牌測驗可結算錯題、只重測錯題，且預設不改動排程', (tester) async {
    final futureDate = DateTime.now().add(const Duration(days: 10));
    final cards = [
      _wordCard(
        id: '1',
        word: 'apple',
        meaning: '蘋果',
        nextReviewIndex: 3,
        nextReviewDate: futureDate,
        customTags: ['Unit 1'],
      ),
      _wordCard(
        id: '2',
        word: 'bread',
        meaning: '麵包',
        nextReviewIndex: 2,
        nextReviewDate: futureDate,
        customTags: ['Unit 1'],
      ),
    ];

    final notifier = await _pumpApp(
      tester,
      initialCards: cards,
      home: TagQuizPage(
        scopeLabel: '標籤「Unit 1」',
        cards: cards,
        config: const TagQuizConfig(
          mode: TagQuizMode.enToZhFlashcard,
          shuffle: false,
        ),
        randomSeed: 42,
      ),
    );

    // 第 1 題：apple -> 不會
    expect(find.text('apple'), findsOneWidget);
    expect(find.text('蘋果'), findsNothing);
    await tester.tap(find.text('顯示答案'));
    await tester.pumpAndSettle();
    expect(find.text('蘋果'), findsOneWidget);
    await tester.tap(find.text('不會'));
    await tester.pumpAndSettle();

    // 第 2 題：bread -> 會了
    expect(find.text('bread'), findsOneWidget);
    await tester.tap(find.text('顯示答案'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('會了'));
    await tester.pumpAndSettle();

    // 結算頁
    expect(find.text('這一輪完成了'), findsOneWidget);
    expect(find.text('1 / 2 答對（50%）'), findsOneWidget);
    expect(find.text('答錯的單字（1）'), findsOneWidget);
    expect(find.text('apple'), findsOneWidget);

    // 預設純練習不改動 SRS 排程
    expect(notifier.findById('1')!.nextReviewIndex, 3);
    expect(notifier.findById('1')!.history, isEmpty);
    expect(notifier.findById('2')!.nextReviewIndex, 2);

    // 按下「把答錯的字排回今日複習」後，apple 排程歸零，bread 不變
    await tester.tap(find.text('把答錯的字排回今日複習'));
    await tester.pumpAndSettle();
    expect(find.text('已排回今日複習'), findsOneWidget);
    expect(notifier.findById('1')!.nextReviewIndex, 0);
    expect(notifier.findById('2')!.nextReviewIndex, 2);

    // 只重測答錯的 1 個字
    await tester.tap(find.text('只重測答錯的 1 個字'));
    await tester.pumpAndSettle();
    expect(find.text('第 1 / 1 題'), findsOneWidget);
    expect(find.text('apple'), findsOneWidget);

    ScaffoldMessenger.of(
      tester.element(find.byType(TagQuizPage)),
    ).clearSnackBars();
    await tester.pumpAndSettle();

    await tester.tap(find.text('顯示答案'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('會了'));
    await tester.pumpAndSettle();

    expect(find.text('全部答對！'), findsOneWidget);
    expect(find.text('1 / 1 答對（100%）'), findsOneWidget);
  });

  testWidgets('4 選 1 模式可作答並在答錯後列入結算錯題', (tester) async {
    final cards = [
      _wordCard(id: '1', word: 'apple', meaning: '蘋果'),
      _wordCard(id: '2', word: 'banana', meaning: '香蕉'),
      _wordCard(id: '3', word: 'cherry', meaning: '櫻桃'),
      _wordCard(id: '4', word: 'date', meaning: '椰棗'),
    ];

    await _pumpApp(
      tester,
      initialCards: cards,
      home: TagQuizPage(
        scopeLabel: '標籤「水果」',
        cards: cards,
        config: const TagQuizConfig(
          mode: TagQuizMode.enToZhMultipleChoice,
          shuffle: false,
        ),
        randomSeed: 7,
      ),
    );

    expect(find.text('第 1 / 4 題'), findsOneWidget);
    expect(find.text('apple'), findsOneWidget);
    // 應該顯示四個選項
    expect(find.text('蘋果'), findsOneWidget);
    expect(find.text('香蕉'), findsOneWidget);
    expect(find.text('櫻桃'), findsOneWidget);
    expect(find.text('椰棗'), findsOneWidget);

    // 刻意選錯的「香蕉」
    await tester.tap(find.text('香蕉'));
    await tester.pumpAndSettle();

    expect(find.text('下一題'), findsOneWidget);
    await tester.tap(find.text('下一題'));
    await tester.pumpAndSettle();

    // 剩餘 3 題都答對
    for (final answer in ['香蕉', '櫻桃', '椰棗']) {
      await tester.tap(find.text(answer));
      await tester.pumpAndSettle();
      final nextLabel = answer == '椰棗' ? '看結果' : '下一題';
      await tester.tap(find.text(nextLabel));
      await tester.pumpAndSettle();
    }

    expect(find.text('3 / 4 答對（75%）'), findsOneWidget);
    expect(find.text('答錯的單字（1）'), findsOneWidget);
    expect(find.text('apple'), findsOneWidget);
  });

  testWidgets('中 → 英翻牌支援首字母提示', (tester) async {
    final cards = [
      _wordCard(id: '1', word: 'apple', meaning: '蘋果'),
    ];

    await _pumpApp(
      tester,
      initialCards: cards,
      home: TagQuizPage(
        scopeLabel: '標籤「基礎」',
        cards: cards,
        config: const TagQuizConfig(
          mode: TagQuizMode.zhToEnFlashcard,
          shuffle: false,
        ),
      ),
    );

    expect(find.text('蘋果'), findsOneWidget);
    expect(find.text('apple'), findsNothing);

    await tester.tap(find.text('首字母提示'));
    await tester.pumpAndSettle();
    expect(find.text('a _ _ _ _'), findsOneWidget);

    await tester.tap(find.text('顯示答案'));
    await tester.pumpAndSettle();
    expect(find.text('apple'), findsOneWidget);
  });
}

Future<WordsNotifier> _pumpApp(
  WidgetTester tester, {
  required Widget home,
  required List<WordCard> initialCards,
}) async {
  final scheduleService = ReviewScheduleService();
  final wordsNotifier = WordsNotifier(
    repository: _FakeWordRepository(initialCards: initialCards),
    scheduleService: scheduleService,
    sortService: SortService(),
    imageStorage: ImageStorage(),
    wordContributionImportService: WordContributionImportService(
      scheduleService: scheduleService,
    ),
  );
  await wordsNotifier.load();

  final settingsNotifier = SettingsNotifier(
    repository: _FakeSettingsRepository(
      initialSettings: AppSettings.defaults().copyWith(
        pronunciationEnabled: false,
        showImages: false,
      ),
    ),
    notificationService: NotificationService(),
    pronunciationService: _FakePronunciationService(),
  );

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
        ChangeNotifierProvider<SettingsNotifier>.value(value: settingsNotifier),
        Provider<PronunciationService>.value(
          value: _FakePronunciationService(),
        ),
      ],
      child: MaterialApp(home: home),
    ),
  );
  await tester.pumpAndSettle();
  return wordsNotifier;
}

WordCard _wordCard({
  required String id,
  required String word,
  required String meaning,
  PartOfSpeech partOfSpeech = PartOfSpeech.noun,
  List<String> sentences = const ['This is a sample sentence.'],
  List<String> customTags = const [],
  int nextReviewIndex = 0,
  DateTime? nextReviewDate,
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
    reviewSchedule: const [1, 2, 3, 5, 8],
    nextReviewIndex: nextReviewIndex,
    nextReviewDate: nextReviewDate ?? now,
    history: const [],
    reviewRatings: const [],
    isDeleted: false,
    customTags: customTags,
  );
}

class _FakePronunciationService extends PronunciationService {
  @override
  bool get isSupported => true;

  @override
  Future<void> applySettings(AppSettings settings) async {}

  @override
  Future<bool> speak(String text) async => true;

  @override
  Future<bool> speakSlowly(String text) async => true;
}

class _FakeWordRepository implements WordRepository {
  _FakeWordRepository({required List<WordCard> initialCards})
    : _cards = List<WordCard>.from(initialCards);

  final List<WordCard> _cards;

  @override
  Future<void> add(WordCard card) async => _cards.add(card);

  @override
  Future<void> delete(String id) async =>
      _cards.removeWhere((card) => card.id == id);

  @override
  Future<List<WordCard>> fetchAll({bool includeDeleted = false}) async =>
      List<WordCard>.unmodifiable(_cards);

  @override
  Future<List<WordCard>> fetchDue(DateTime day) async => const <WordCard>[];

  @override
  Future<int> migrateImageBytesToPaths({
    required Future<String> Function(List<int> bytes) saveBytes,
  }) async => 0;

  @override
  Future<void> update(WordCard card) async {
    final index = _cards.indexWhere((item) => item.id == card.id);
    if (index != -1) {
      _cards[index] = card;
    }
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
  Future<void> save(AppSettings settings) async => _settings = settings;
}
