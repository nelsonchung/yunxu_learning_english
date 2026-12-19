import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:yunxu_learning_english/data/repositories/builtin_word_bank_repository.dart';
import 'package:yunxu_learning_english/data/repositories/settings_repository.dart';
import 'package:yunxu_learning_english/data/repositories/word_repository.dart';
import 'package:yunxu_learning_english/data/storage/image_storage.dart';
import 'package:yunxu_learning_english/domain/models/app_settings.dart';
import 'package:yunxu_learning_english/domain/models/builtin_word_entry.dart';
import 'package:yunxu_learning_english/domain/models/word_card.dart';
import 'package:yunxu_learning_english/domain/services/daily_word_recommendation_service.dart';
import 'package:yunxu_learning_english/domain/services/notification_service.dart';
import 'package:yunxu_learning_english/domain/services/pronunciation_service.dart';
import 'package:yunxu_learning_english/domain/services/review_schedule_service.dart';
import 'package:yunxu_learning_english/domain/services/sort_service.dart';
import 'package:yunxu_learning_english/domain/services/word_contribution_import_service.dart';
import 'package:yunxu_learning_english/domain/services/word_contribution_share_service.dart';
import 'package:yunxu_learning_english/presentation/pages/home_page.dart';
import 'package:yunxu_learning_english/presentation/pages/records_page.dart';
import 'package:yunxu_learning_english/presentation/pages/settings_page.dart';
import 'package:yunxu_learning_english/presentation/pages/today_page.dart';
import 'package:yunxu_learning_english/presentation/state/settings_notifier.dart';
import 'package:yunxu_learning_english/presentation/state/words_notifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('從右上角開啟設定並返回原本的紀錄分頁', (tester) async {
    final wordsNotifier = _buildWordsNotifier();
    final settingsNotifier = SettingsNotifier(
      repository: _FakeSettingsRepository(
        initialSettings: AppSettings.defaults().copyWith(
          reminderEnabled: false,
        ),
      ),
      notificationService: _FakeNotificationService(),
      pronunciationService: _FakePronunciationService(),
    );
    final builtinRepository = _FakeBuiltinWordBankRepository();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider(create: (_) => WordContributionShareService()),
          Provider<BuiltinWordBankRepository>.value(value: builtinRepository),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(NavigationDestination), findsNWidgets(5));
    await tester.tap(find.text('紀錄'));
    await tester.pumpAndSettle();
    expect(find.byType(RecordsPage), findsOneWidget);
    final bar = find.byType(AppBar);
    final gear = find.descendant(of: bar, matching: find.byTooltip('設定'));
    expect(
      tester.getTopRight(bar).dx - tester.getCenter(gear).dx,
      lessThan(48),
    );
    await tester.tap(gear);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.text('提醒功能'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(RecordsPage), findsOneWidget);
  });

  testWidgets('換一個提示會在兩秒後自動消失', (tester) async {
    final wordsNotifier = _buildWordsNotifier();
    final settingsNotifier = _buildSettingsNotifier();
    final builtinRepository = _FakeBuiltinWordBankRepository();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(value: builtinRepository),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );

    await tester.pumpAndSettle();

    final changeOneButton = find.widgetWithText(TextButton, '換一個').first;
    expect(changeOneButton, findsOneWidget);
    expect(builtinRepository.recommendationRequestCount, 1);

    await tester.tap(changeOneButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.textContaining('已略過'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('已略過'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(find.textContaining('已略過'), findsNothing);
  });

  testWidgets('換一批會排除目前推薦並顯示下一批', (tester) async {
    final wordsNotifier = _buildWordsNotifier();
    final settingsNotifier = _buildSettingsNotifier();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );

    await tester.pumpAndSettle();

    const candidateWords = ['anchor', 'balance', 'curious', 'daily'];
    final firstBatch = candidateWords
        .where((word) => find.text(word).evaluate().isNotEmpty)
        .toList(growable: false);
    expect(firstBatch, hasLength(3));

    await tester.tap(find.widgetWithText(TextButton, '換一批'));
    await tester.pump();

    for (final word in firstBatch) {
      expect(find.text(word), findsNothing);
    }
    expect(find.textContaining('已換一批推薦字'), findsOneWidget);
    expect(
      candidateWords.where((word) => find.text(word).evaluate().isNotEmpty),
      hasLength(1),
    );
  });

  testWidgets('推薦會在背景準備完成後才顯示，不會先出現 loading spinner', (tester) async {
    final wordsNotifier = _buildWordsNotifier();
    final settingsNotifier = _buildSettingsNotifier();
    final builtinRepository = _FakeBuiltinWordBankRepository(
      delay: const Duration(milliseconds: 300),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(value: builtinRepository),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );

    await tester.pump();

    expect(find.text('今日補新字'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('今日補新字'), findsOneWidget);
    expect(find.byIcon(Icons.add_circle_outline), findsWidgets);
  });

  testWidgets('加入新字提示會在兩秒後自動消失', (tester) async {
    final wordsNotifier = _buildWordsNotifier();
    final settingsNotifier = _buildSettingsNotifier();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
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

  testWidgets('每日推薦關閉時不會載入推薦候選', (tester) async {
    final wordsNotifier = _buildWordsNotifier();
    final settingsNotifier = _buildSettingsNotifier();
    await settingsNotifier.setDailyNewWordsEnabled(false);
    final builtinRepository = _FakeBuiltinWordBankRepository();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(value: builtinRepository),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('今日補新字'), findsNothing);
    expect(builtinRepository.recommendationRequestCount, 0);
  });

  testWidgets('待複習超過門檻時會在完成後顯示推薦新字', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final wordsNotifier = _buildWordsNotifier(
      initialCards: List.generate(
        6,
        (index) => _reviewWordCard(
          id: 'recommend-after-review-$index',
          word: 'reviewword$index',
          nextReviewDate: now.subtract(Duration(days: 6 - index)),
        ),
      ),
    );
    await wordsNotifier.load();
    final settingsNotifier = _buildSettingsNotifier();
    await settingsNotifier.setDailyNewWordsReviewThreshold(5);
    final builtinRepository = _FakeBuiltinWordBankRepository();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(value: builtinRepository),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('今天待複習 6 個'), findsOneWidget);
    expect(builtinRepository.recommendationRequestCount, 0);

    for (var index = 0; index < 3; index++) {
      await tester.tap(find.widgetWithText(FilledButton, '記得').first);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.widgetWithText(FilledButton, '再複習 3 個'));
    await tester.pumpAndSettle();
    for (var index = 0; index < 3; index++) {
      await tester.tap(find.widgetWithText(FilledButton, '記得').first);
      await tester.pumpAndSettle();
    }

    expect(wordsNotifier.reviewQueueFor(DateTime.now()), isEmpty);
    expect(builtinRepository.recommendationRequestCount, 1);
    expect(find.byIcon(Icons.add_circle_outline), findsWidgets);
    expect(find.textContaining('今天待複習 0 個'), findsOneWidget);
  });

  testWidgets('今日複習可逐張切換慢速並遵循發音設定', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 850);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final now = DateTime.now();
    final wordsNotifier = _buildWordsNotifier(
      initialCards: [
        _reviewWordCard(
          id: 'spoken-word',
          word: 'brisk',
          nextReviewDate: now.subtract(const Duration(days: 1)),
        ),
        _reviewWordCard(
          id: 'long-spoken-word',
          word: 'electroencephalography',
          nextReviewDate: now,
        ),
      ],
    );
    await wordsNotifier.load();
    final pronunciationService = _FakePronunciationService();
    final settingsNotifier = _buildSettingsNotifier(
      pronunciationService: pronunciationService,
    );
    await settingsNotifier.setDailyNewWordsEnabled(false);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
          Provider<PronunciationService>.value(value: pronunciationService),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );
    await tester.pumpAndSettle();

    final playButton = find.byTooltip('播放「brisk」的發音');
    final slowButton = find.byTooltip('慢速播放「brisk」的發音');
    await tester.scrollUntilVisible(playButton, 200);
    expect(tester.getCenter(slowButton).dy, tester.getCenter(playButton).dy);
    expect(
      tester.getCenter(find.text('brisk')).dy,
      tester.getCenter(playButton).dy,
    );
    await tester.tap(playButton);
    await tester.pumpAndSettle();
    await tester.tap(slowButton);
    await tester.pumpAndSettle();

    expect(pronunciationService.spokenWords, ['brisk']);
    expect(pronunciationService.slowSpokenWords, ['brisk']);
    expect(wordsNotifier.findById('spoken-word')?.reviewRatings, isEmpty);

    tester.view.physicalSize = const Size(320, 850);
    await tester.pumpAndSettle();
    final otherPlay = find.byTooltip('播放「electroencephalography」的發音');
    final otherSlow = find.byTooltip('慢速播放「electroencephalography」的發音');
    await tester.scrollUntilVisible(otherPlay, 200);
    expect(
      tester.getTopLeft(otherSlow).dy,
      greaterThan(tester.getBottomLeft(find.text('electroencephalography')).dy),
    );
    await tester.tap(otherPlay);
    await tester.pumpAndSettle();
    expect(pronunciationService.spokenWords, [
      'brisk',
      'electroencephalography',
    ]);
    expect(pronunciationService.slowSpokenWords, ['brisk']);
    expect(tester.takeException(), isNull);

    await settingsNotifier.setPronunciationEnabled(false);
    await tester.pumpAndSettle();

    expect(playButton, findsNothing);
    expect(slowButton, findsNothing);
    expect(otherPlay, findsNothing);
    expect(otherSlow, findsNothing);
    expect(find.text('brisk'), findsOneWidget);
  });

  testWidgets('可將今日複習單字標記為已掌握', (tester) async {
    final now = DateTime.now();
    final wordsNotifier = _buildWordsNotifier(
      initialCards: [
        _reviewWordCard(
          id: 'word-mastered',
          word: 'brisk',
          nextReviewDate: now.subtract(const Duration(days: 1)),
        ),
      ],
    );
    await wordsNotifier.load();
    final settingsNotifier = _buildSettingsNotifier();

    expect(
      wordsNotifier.dueToday().map((card) => card.word),
      contains('brisk'),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );

    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.widgetWithText(TextButton, '已掌握'),
      300,
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, '已掌握'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '已掌握').first);
    await tester.pumpAndSettle();

    expect(find.text('標記為已掌握'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '確認'));
    await tester.pumpAndSettle();

    expect(wordsNotifier.dueToday(), isEmpty);
    expect(find.text('今天沒有需要複習的單字，做得很好！'), findsOneWidget);
    expect(wordsNotifier.findById('word-mastered')?.isMastered, isTrue);
  });

  testWidgets('可用四級記憶回饋記錄複習結果', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final wordsNotifier = _buildWordsNotifier(
      initialCards: [
        _reviewWordCard(
          id: 'rated-word',
          word: 'resilient',
          nextReviewDate: now.subtract(const Duration(days: 1)),
        ),
      ],
    );
    await wordsNotifier.load();
    final settingsNotifier = _buildSettingsNotifier();
    await settingsNotifier.setDailyNewWordsEnabled(false);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.widgetWithText(OutlinedButton, '忘記了'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '有點困難'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '記得'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '太簡單'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, '忘記了'));
    await tester.pumpAndSettle();

    final updated = wordsNotifier.findById('rated-word');
    expect(updated?.reviewRatings, [ReviewRating.forgot]);
    expect(updated?.nextReviewIndex, 0);
    expect(updated?.nextReviewDate.isAfter(now), isTrue);
  });

  testWidgets('送出記憶回饋期間會停用其他評級按鈕', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final wordsNotifier = _buildWordsNotifier(
      initialCards: [
        _reviewWordCard(
          id: 'slow-review',
          word: 'deliberate',
          nextReviewDate: now.subtract(const Duration(days: 1)),
        ),
      ],
      updateDelay: const Duration(milliseconds: 300),
    );
    await wordsNotifier.load();
    final settingsNotifier = _buildSettingsNotifier();
    await settingsNotifier.setDailyNewWordsEnabled(false);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(OutlinedButton, '忘記了'));
    await tester.pump();

    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '有點困難'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '記得'))
          .onPressed,
      isNull,
    );

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(wordsNotifier.findById('slow-review')?.reviewRatings, [
      ReviewRating.forgot,
    ]);
  });

  testWidgets('先只顯示三個快速複習，完成後可再繼續五個', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final wordsNotifier = _buildWordsNotifier(
      initialCards: List.generate(
        8,
        (index) => _reviewWordCard(
          id: 'quick-$index',
          word: 'quickword$index',
          nextReviewDate: now.subtract(Duration(days: 8 - index)),
        ),
      ),
    );
    await wordsNotifier.load();
    final settingsNotifier = _buildSettingsNotifier();
    await settingsNotifier.setDailyNewWordsEnabled(false);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('先完成兩分鐘任務'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '記得'), findsNWidgets(3));

    for (var index = 0; index < 3; index++) {
      await tester.tap(find.widgetWithText(FilledButton, '記得').first);
      await tester.pumpAndSettle();
    }

    expect(find.text('兩分鐘任務完成'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '記得'), findsNothing);
    expect(wordsNotifier.findById('quick-0')?.reviewRatings, [
      ReviewRating.good,
    ]);
    expect(find.widgetWithText(FilledButton, '再複習 5 個'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '再複習 5 個'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(FilledButton, '記得'), findsNWidgets(5));
  });

  testWidgets('待複習內容過多時提供建議量並允許繼續學習', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final wordsNotifier = _buildWordsNotifier(
      initialCards: List.generate(
        13,
        (index) => _reviewWordCard(
          id: 'comeback-$index',
          word: 'comebackword$index',
          nextReviewDate: now.subtract(Duration(days: 13 - index)),
        ),
      ),
    );
    await wordsNotifier.load();
    final settingsNotifier = _buildSettingsNotifier();
    await settingsNotifier.setDailyNewWordsEnabled(false);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('歡迎回來'), findsOneWidget);
    expect(find.textContaining('今天先安排 8 個'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '記得'), findsNWidgets(3));

    for (var index = 0; index < 3; index++) {
      await tester.tap(find.widgetWithText(FilledButton, '記得').first);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.widgetWithText(FilledButton, '再複習 5 個'));
    await tester.pumpAndSettle();

    for (var index = 0; index < 5; index++) {
      await tester.tap(find.widgetWithText(FilledButton, '記得').first);
      await tester.pumpAndSettle();
    }

    expect(find.text('今天的建議任務完成了'), findsOneWidget);
    expect(find.textContaining('如果還有時間，也可以繼續'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '記得'), findsNothing);
    expect(find.widgetWithText(FilledButton, '我還有時間，再複習 5 個'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '我還有時間，再複習 5 個'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(FilledButton, '記得'), findsNWidgets(5));
    expect(find.textContaining('我還有時間'), findsNothing);

    for (var index = 0; index < 5; index++) {
      await tester.tap(find.widgetWithText(FilledButton, '記得').first);
      await tester.pumpAndSettle();
    }

    expect(find.text('今天的任務完成了'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '記得'), findsNothing);
    expect(find.textContaining('我還有時間'), findsNothing);
  });

  testWidgets('可從首頁開始兩分鐘困難單字專項練習', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final wordsNotifier = _buildWordsNotifier(
      initialCards: List.generate(4, (index) {
        final reviewedAt = now.subtract(Duration(days: index + 1));
        return _reviewWordCard(
          id: 'difficult-$index',
          word: 'difficultword$index',
          nextReviewDate: now.add(const Duration(days: 7)),
          history: [reviewedAt.subtract(const Duration(days: 1)), reviewedAt],
          reviewRatings: const [ReviewRating.hard, ReviewRating.forgot],
        );
      }),
    );
    await wordsNotifier.load();
    final settingsNotifier = _buildSettingsNotifier();
    await settingsNotifier.setDailyNewWordsEnabled(false);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('困難單字專項練習'), findsOneWidget);
    expect(find.textContaining('有 4 個單字需要加強'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, '2 分鐘（3 個）'));
    await tester.pumpAndSettle();

    expect(find.text('正在加強困難單字'), findsOneWidget);
    expect(find.text('difficultword0'), findsOneWidget);
    expect(find.text('difficultword1'), findsOneWidget);
    expect(find.text('difficultword2'), findsOneWidget);
    expect(find.text('difficultword3'), findsNothing);
    expect(find.widgetWithText(FilledButton, '記得'), findsNWidgets(3));

    await tester.tap(find.widgetWithText(FilledButton, '記得').first);
    await tester.pumpAndSettle();

    expect(find.textContaining('已完成 1／3 個'), findsOneWidget);
    expect(
      wordsNotifier.findById('difficult-0')?.reviewRatings.last,
      ReviewRating.good,
    );
  });

  testWidgets('困難單字專項練習完成後可回到今日複習', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final wordsNotifier = _buildWordsNotifier(
      initialCards: [
        _reviewWordCard(
          id: 'only-difficult',
          word: 'tenacious',
          nextReviewDate: now.add(const Duration(days: 5)),
          history: [
            now.subtract(const Duration(days: 2)),
            now.subtract(const Duration(days: 1)),
          ],
          reviewRatings: const [ReviewRating.forgot, ReviewRating.hard],
        ),
      ],
    );
    await wordsNotifier.load();
    final settingsNotifier = _buildSettingsNotifier();
    await settingsNotifier.setDailyNewWordsEnabled(false);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '練 1 個'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '記得'));
    await tester.pumpAndSettle();

    expect(find.text('專項練習完成'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '回到今日複習'));
    await tester.pumpAndSettle();

    expect(find.text('正在加強困難單字'), findsNothing);
    expect(find.text('今日複習'), findsOneWidget);
  });

  testWidgets('完成今日學習後會顯示已連續學習天數回饋', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1, 10);
    final twoDaysAgo = DateTime(now.year, now.month, now.day - 2, 10);
    final wordsNotifier = _buildWordsNotifier(
      initialCards: [
        _reviewWordCard(
          id: 'streak-due',
          word: 'consistent',
          nextReviewDate: yesterday,
          history: [twoDaysAgo, yesterday],
          reviewRatings: const [ReviewRating.good, ReviewRating.good],
        ),
      ],
    );
    await wordsNotifier.load();
    final settingsNotifier = _buildSettingsNotifier();
    await settingsNotifier.setDailyNewWordsEnabled(false);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BuiltinWordBankRepository>.value(
            value: _FakeBuiltinWordBankRepository(),
          ),
          Provider<DailyWordRecommendationService>.value(
            value: DailyWordRecommendationService(),
          ),
          ChangeNotifierProvider<WordsNotifier>.value(value: wordsNotifier),
          ChangeNotifierProvider<SettingsNotifier>.value(
            value: settingsNotifier,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TodayPage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('連續 3 天・今日學習即可延續'), findsOneWidget);
    expect(find.byKey(const ValueKey('streakAchievementBanner')), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, '記得'));
    await tester.pumpAndSettle();

    expect(find.text('🔥 已連續學習 4 天'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('streakAchievementBanner')),
      findsOneWidget,
    );
    expect(find.text('已連續學習 4 天'), findsOneWidget);
  });
}

WordsNotifier _buildWordsNotifier({
  List<WordCard> initialCards = const [],
  Duration updateDelay = Duration.zero,
}) {
  final scheduleService = ReviewScheduleService();
  return WordsNotifier(
    repository: _FakeWordRepository(
      initialCards: initialCards,
      updateDelay: updateDelay,
    ),
    scheduleService: scheduleService,
    sortService: SortService(),
    imageStorage: ImageStorage(),
    wordContributionImportService: WordContributionImportService(
      scheduleService: scheduleService,
    ),
    initialSyncEnabled: false,
  );
}

WordCard _reviewWordCard({
  required String id,
  required String word,
  required DateTime nextReviewDate,
  List<DateTime> history = const [],
  List<ReviewRating> reviewRatings = const [],
}) {
  final createdAt = nextReviewDate.subtract(const Duration(days: 2));
  return WordCard(
    id: id,
    word: word,
    meaning: '$word 的意思',
    partOfSpeech: PartOfSpeech.adjective,
    sentences: ['We learned $word yesterday.'],
    origin: WordOrigin.manual,
    createdAt: createdAt,
    updatedAt: createdAt,
    reviewSchedule: const [1, 2, 3],
    nextReviewIndex: 0,
    nextReviewDate: nextReviewDate,
    history: history,
    reviewRatings: reviewRatings,
    isDeleted: false,
  );
}

SettingsNotifier _buildSettingsNotifier({
  AppSettings? initialSettings,
  PronunciationService? pronunciationService,
}) {
  return SettingsNotifier(
    repository: _FakeSettingsRepository(
      initialSettings: initialSettings ?? AppSettings.defaults(),
    ),
    notificationService: NotificationService(),
    pronunciationService: pronunciationService ?? PronunciationService(),
  );
}

class _FakeNotificationService extends NotificationService {
  @override
  Future<void> cancelDailyReminder() async {}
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

class _FakeBuiltinWordBankRepository extends BuiltinWordBankRepository {
  _FakeBuiltinWordBankRepository({this.delay = Duration.zero})
    : _entries = [
        _BuiltinWordBankFixture.entry(
          word: 'anchor',
          partOfSpeech: PartOfSpeech.noun,
          meaning: '錨；支點',
          difficultyLevel: 2,
        ),
        _BuiltinWordBankFixture.entry(
          word: 'balance',
          partOfSpeech: PartOfSpeech.verb,
          meaning: '使平衡',
          difficultyLevel: 2,
        ),
        _BuiltinWordBankFixture.entry(
          word: 'curious',
          partOfSpeech: PartOfSpeech.adjective,
          meaning: '好奇的',
          difficultyLevel: 2,
        ),
        _BuiltinWordBankFixture.entry(
          word: 'daily',
          partOfSpeech: PartOfSpeech.adverb,
          meaning: '每天地',
          difficultyLevel: 2,
        ),
      ];

  final Duration delay;
  final List<BuiltinWordEntry> _entries;
  int recommendationRequestCount = 0;

  @override
  Future<List<BuiltinWordEntry>> fetchAll() {
    throw StateError('TodayPage should not call fetchAll() after optimization');
  }

  @override
  Future<List<BuiltinWordEntry>> fetchRecommendationCandidates({
    required List<WordCard> existingWords,
    required DateTime now,
    required int desiredCount,
    int minimumShardCount = 6,
    int? candidateLimit,
  }) async {
    recommendationRequestCount += 1;
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    return List<BuiltinWordEntry>.unmodifiable(_entries);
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
      partOfSpeech: partOfSpeech,
      sentences: [
        'This is a sample sentence for $word.',
        'We use $word again in a second sentence.',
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

class _FakeWordRepository implements WordRepository {
  _FakeWordRepository({
    List<WordCard> initialCards = const [],
    this.updateDelay = Duration.zero,
  }) : _cards = List<WordCard>.from(initialCards);

  final List<WordCard> _cards;
  final Duration updateDelay;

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
    if (updateDelay > Duration.zero) {
      await Future<void>.delayed(updateDelay);
    }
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
