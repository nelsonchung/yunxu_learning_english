import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:yunxu_learning_english/data/repositories/builtin_word_bank_repository.dart';
import 'package:yunxu_learning_english/data/repositories/settings_repository.dart';
import 'package:yunxu_learning_english/data/repositories/word_repository.dart';
import 'package:yunxu_learning_english/data/storage/image_storage.dart';
import 'package:yunxu_learning_english/domain/models/app_settings.dart';
import 'package:yunxu_learning_english/domain/models/builtin_word_entry.dart';
import 'package:yunxu_learning_english/domain/models/word_card.dart';
import 'package:yunxu_learning_english/domain/services/notification_service.dart';
import 'package:yunxu_learning_english/domain/services/online_picture_service.dart';
import 'package:yunxu_learning_english/domain/services/pronunciation_service.dart';
import 'package:yunxu_learning_english/domain/services/review_schedule_service.dart';
import 'package:yunxu_learning_english/domain/services/sort_service.dart';
import 'package:yunxu_learning_english/domain/services/word_bank_search_service.dart';
import 'package:yunxu_learning_english/domain/services/word_contribution_import_service.dart';
import 'package:yunxu_learning_english/domain/services/word_extension_service.dart';
import 'package:yunxu_learning_english/presentation/pages/word_bank_page.dart';
import 'package:yunxu_learning_english/presentation/pages/word_detail_page.dart';
import 'package:yunxu_learning_english/presentation/state/settings_notifier.dart';
import 'package:yunxu_learning_english/presentation/state/words_notifier.dart';
import 'package:yunxu_learning_english/presentation/widgets/image_preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('搜尋框在有輸入時顯示清除按鈕並可清空文字', (tester) async {
    final wordsNotifier = _buildWordsNotifier();
    final settingsNotifier = _buildSettingsNotifier();
    final pronunciationService = PronunciationService();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<PronunciationService>.value(value: pronunciationService),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: WordBankPage())),
      ),
    );

    await tester.pumpAndSettle();

    final searchField = find.byType(TextField);
    expect(searchField, findsOneWidget);
    expect(find.widgetWithIcon(IconButton, Icons.close), findsNothing);

    await tester.enterText(searchField, 'bread');
    await tester.pump();

    expect(find.widgetWithIcon(IconButton, Icons.close), findsOneWidget);
    expect(tester.widget<TextField>(searchField).controller?.text, 'bread');

    await tester.tap(find.widgetWithIcon(IconButton, Icons.close));
    await tester.pump();

    expect(tester.widget<TextField>(searchField).controller?.text, isEmpty);
    expect(find.widgetWithIcon(IconButton, Icons.close), findsNothing);
  });

  testWidgets('搜尋更新後，新結果以正常語速播放', (tester) async {
    final wordsNotifier = _buildWordsNotifier();
    final pronunciationService = _RecordingPronunciationService();
    final settingsNotifier = _buildSettingsNotifier(pronunciationService);
    await settingsNotifier.setPronunciationEnabled(true);
    await tester.binding.setSurfaceSize(const Size(375, 667));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<PronunciationService>.value(value: pronunciationService),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: WordBankPage())),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('bread'), findsOneWidget);
    expect(find.text('compensate'), findsOneWidget);

    await tester.tap(find.byTooltip('慢速播放「bread」的發音'));
    await tester.pumpAndSettle();
    expect(pronunciationService.slowWords, ['bread']);

    await tester.enterText(find.byType(TextField), 'co');
    await tester.pump();

    expect(find.text('bread'), findsOneWidget);
    expect(find.text('compensate'), findsOneWidget);
    expect(find.text('正在更新搜尋結果...'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 260));

    expect(find.text('bread'), findsNothing);
    expect(find.text('compensate'), findsOneWidget);
    expect(find.text('正在更新搜尋結果...'), findsNothing);
    await tester.tap(find.byTooltip('播放「compensate」的發音'));
    expect(pronunciationService.normalWords, ['compensate']);
    expect(pronunciationService.slowWords, ['bread']);
  });

  testWidgets('搜尋結果可先查看完整字庫內容，再選擇加入複習庫', (tester) async {
    final wordsNotifier = _buildWordsNotifier();
    final pictures = _PreviewPictures();
    addTearDown(pictures.dispose);
    var extensionLoads = 0;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 667);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<PronunciationService>.value(value: PronunciationService()),
          Provider<OnlinePictureService>.value(value: pictures),
          Provider<WordExtensionService>(
            create: (_) => WordExtensionService(
              loadEntries: () async {
                extensionLoads++;
                return [];
              },
            ),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>(
            create: (_) => _buildSettingsNotifier(),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: WordBankPage())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'bre');
    await tester.pumpAndSettle(const Duration(milliseconds: 260));

    final thirdSentence = find.text('• Here is a third example of bread.');
    expect(thirdSentence, findsNothing);

    await tester.tap(find.text('bread'));
    await tester.pumpAndSettle();

    final detailTitle = find.widgetWithText(AppBar, '單字詳情');
    expect(detailTitle, findsOne);
    expect(find.byType(WordDetailPage), findsOne);
    expect(find.byType(WordBankPage), findsNothing);
    expect(find.byType(ImagePreview), findsOne);
    expect(find.byTooltip('編輯單字'), findsNothing);
    await tester.scrollUntilVisible(thirdSentence, 150);
    expect(thirdSentence, findsOne);
    expect(find.text('A loaf of bread.'), findsOne);
    expect(find.text('標籤'), findsOne);
    expect(find.textContaining('高中參考詞彙'), findsOne);
    final extension = find.text('探索用法與相關字');
    await tester.scrollUntilVisible(
      extension.hitTestable(),
      150,
      duration: const Duration(milliseconds: 200),
    );
    await tester.tap(extension);
    await tester.pumpAndSettle();
    expect(extensionLoads, 1);
    await tester.scrollUntilVisible(
      find.text('用法例句').hitTestable(),
      150,
      duration: const Duration(milliseconds: 200),
    );
    expect(wordsNotifier.words, isEmpty);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(detailTitle, findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      'bre',
    );
    expect(wordsNotifier.words, isEmpty);

    await tester.tap(find.text('bread'));
    await tester.pumpAndSettle();
    final addButton = find.text('加入複習庫');
    await tester.scrollUntilVisible(
      addButton.hitTestable(),
      150,
      duration: const Duration(milliseconds: 200),
    );
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    expect(detailTitle, findsOne);
    expect(find.byTooltip('編輯單字'), findsOne);
    expect(wordsNotifier.words.single.word, 'bread');
    expect(wordsNotifier.words.single.sentences, hasLength(3));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byTooltip('已在複習庫'), findsOne);
  });

  testWidgets('加入字庫單字提示會在兩秒後自動消失', (tester) async {
    final wordsNotifier = _buildWordsNotifier();
    final settingsNotifier = _buildSettingsNotifier();
    final pronunciationService = PronunciationService();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<PronunciationService>.value(value: pronunciationService),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: WordBankPage())),
      ),
    );

    await tester.pumpAndSettle();

    final addButton = find.byIcon(Icons.add_circle_outline).first;
    expect(addButton, findsOneWidget);

    await tester.tap(addButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.textContaining('已加入「'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('已加入「'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 1));

    expect(find.textContaining('已加入「'), findsNothing);
  });
}

WordsNotifier _buildWordsNotifier() {
  final scheduleService = ReviewScheduleService();
  return WordsNotifier(
    repository: _FakeWordRepository(),
    scheduleService: scheduleService,
    sortService: SortService(),
    imageStorage: ImageStorage(),
    wordContributionImportService: WordContributionImportService(
      scheduleService: scheduleService,
    ),
    initialSyncEnabled: false,
  );
}

SettingsNotifier _buildSettingsNotifier([
  PronunciationService? pronunciationService,
]) {
  return SettingsNotifier(
    repository: _FakeSettingsRepository(
      initialSettings: AppSettings.defaults(),
    ),
    notificationService: NotificationService(),
    pronunciationService: pronunciationService ?? PronunciationService(),
  );
}

class _RecordingPronunciationService extends PronunciationService {
  final normalWords = <String>[];
  final slowWords = <String>[];

  @override
  bool get isSupported => true;

  @override
  Future<void> applySettings(AppSettings settings) async {}

  @override
  Future<bool> speak(String text) async {
    normalWords.add(text);
    return true;
  }

  @override
  Future<bool> speakSlowly(String text) async {
    slowWords.add(text);
    return true;
  }
}

class _FakeBuiltinWordBankRepository extends BuiltinWordBankRepository {
  _FakeBuiltinWordBankRepository()
    : _entries = [
        _BuiltinWordBankFixture.entry(
          word: 'bread',
          partOfSpeech: PartOfSpeech.noun,
          meaning: '麵包',
          difficultyLevel: 1,
        ),
        _BuiltinWordBankFixture.entry(
          word: 'compensate',
          partOfSpeech: PartOfSpeech.verb,
          meaning: '補償',
          difficultyLevel: 3,
        ),
      ],
      _searchService = const WordBankSearchService(),
      super(assetBundle: _UnusedAssetBundle());

  final List<BuiltinWordEntry> _entries;
  final WordBankSearchService _searchService;

  @override
  Future<List<BuiltinWordEntry>> fetchAll() {
    throw StateError('WordBankPage should not call fetchAll() in Phase 2');
  }

  @override
  Future<Map<BuiltinWordBankAudienceFilter, int>> fetchFilterCounts() async {
    return {
      BuiltinWordBankAudienceFilter.all: _entries.length,
      BuiltinWordBankAudienceFilter.general: 0,
      BuiltinWordBankAudienceFilter.elementary: 0,
      BuiltinWordBankAudienceFilter.juniorHigh: 0,
      BuiltinWordBankAudienceFilter.seniorHigh: _entries.length,
      BuiltinWordBankAudienceFilter.college: 0,
      BuiltinWordBankAudienceFilter.toeic: 0,
    };
  }

  @override
  Future<BuiltinWordBankSearchResult> search({
    required String query,
    required BuiltinWordBankAudienceFilter filter,
    int emptyQueryLimit = 100,
    int queryLimit = 200,
  }) async {
    final entries = _entries.where((entry) {
      switch (filter) {
        case BuiltinWordBankAudienceFilter.all:
          return true;
        case BuiltinWordBankAudienceFilter.general:
          return entry.audienceTags.contains(BuiltinAudienceTag.general);
        case BuiltinWordBankAudienceFilter.elementary:
          return entry.schoolLevels.contains(BuiltinSchoolLevel.elementary);
        case BuiltinWordBankAudienceFilter.juniorHigh:
          return entry.schoolLevels.contains(BuiltinSchoolLevel.juniorHigh);
        case BuiltinWordBankAudienceFilter.seniorHigh:
          return entry.schoolLevels.contains(BuiltinSchoolLevel.seniorHigh);
        case BuiltinWordBankAudienceFilter.college:
          return entry.schoolLevels.contains(BuiltinSchoolLevel.college);
        case BuiltinWordBankAudienceFilter.toeic:
          return entry.examTags.contains(BuiltinExamTag.toeic);
      }
    });

    final results = _searchService.search(
      entries: entries,
      query: query,
      emptyQueryLimit: emptyQueryLimit,
      queryLimit: queryLimit,
    );

    return BuiltinWordBankSearchResult(entries: results);
  }
}

class _BuiltinWordBankFixture {
  static BuiltinWordEntry entry({
    required String word,
    required PartOfSpeech partOfSpeech,
    required String meaning,
    required int difficultyLevel,
  }) {
    return BuiltinWordEntry(
      word: word,
      meaning: meaning,
      memoryHint: 'A loaf of $word.',
      partOfSpeech: partOfSpeech,
      sentences: [
        'This is a sample sentence for $word.（這是 $word 的例句。）',
        'We use $word again in a second sentence.',
        'Here is a third example of $word.',
      ],
      sourcePage: 1,
      schoolLevels: const [BuiltinSchoolLevel.seniorHigh],
      examTags: const [],
      audienceTags: const [],
      sourceTags: const [BuiltinSourceTag.twCeec],
      difficultyLevel: difficultyLevel,
    );
  }
}

class _PreviewPictures extends OnlinePictureService {
  @override
  Future<OnlinePicture?> download(
    String word, {
    void Function()? onDownloadStarted,
  }) async {
    // The saved-card path is verified separately in word_detail_page_test.dart.
    if (word != 'bread') return null;
    return OnlinePicture(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a2ioAAAAASUVORK5CYII=',
      ),
      Uri.https('example.test', '/bread.png'),
    );
  }
}

class _UnusedAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) {
    throw UnsupportedError('Unused in fake query-based repository');
  }
}

class _FakeWordRepository implements WordRepository {
  final List<WordCard> _cards = <WordCard>[];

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
