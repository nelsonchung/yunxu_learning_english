import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import 'data/repositories/builtin_word_bank_repository.dart';
import 'data/repositories/local_word_repository.dart';
import 'data/repositories/kk_pronunciation_repository.dart';
import 'data/sources/word_local_db.dart';
import 'data/storage/image_storage.dart';
import 'data/storage/learning_image_store.dart';
import 'domain/services/chatgpt_connection.dart';
import 'domain/services/learning_image_service.dart';
import 'domain/models/ai_provider.dart';
import 'presentation/state/learning_image_notifier.dart';
import 'data/repositories/local_settings_repository.dart';
import 'data/sources/settings_local_db.dart';
import 'data/repositories/local_sync_state_repository.dart';
import 'data/sources/sync_state_local_db.dart';
import 'domain/services/review_schedule_service.dart';
import 'domain/services/word_bank_refresh_service.dart';
import 'domain/services/sort_service.dart';
import 'domain/services/notification_service.dart';
import 'domain/services/cloud_sync_service.dart';
import 'domain/services/daily_word_recommendation_service.dart';
import 'domain/services/install_state_service.dart';
import 'domain/services/pronunciation_service.dart';
import 'domain/services/voice_practice_service.dart';
import 'domain/services/word_contribution_import_service.dart';
import 'domain/services/word_contribution_share_service.dart';
import 'data/storage/picture_catalog_store.dart';
import 'domain/services/online_picture_service.dart';
import 'presentation/theme/app_theme.dart';
import 'presentation/pages/add_word_page.dart';
import 'presentation/pages/edit_word_page.dart';
import 'presentation/pages/home_page.dart';
import 'presentation/pages/word_detail_page.dart';
import 'presentation/state/settings_notifier.dart';
import 'presentation/state/words_notifier.dart';

const bool _enableIOSCloudSync = bool.fromEnvironment(
  'ENABLE_IOS_CLOUD_SYNC',
  defaultValue: true,
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    final notice = await rootBundle.loadString(
      'assets/pronunciation/CMUdict-LICENSE.txt',
    );
    yield LicenseEntryWithLineBreaks(['CMU Pronouncing Dictionary'], notice);
  });
  PaintingBinding.instance.imageCache.maximumSize = 80;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 40 << 20;
  await Hive.initFlutter();

  final scheduleService = ReviewScheduleService();
  final catalogCache = Platform.isIOS
      ? Directory('${(await getApplicationCacheDirectory()).path}/catalog-images')
      : null;
  final repository = LocalWordRepository(
    catalogCache: catalogCache,
    localDb: WordLocalDb(),
    scheduleService: scheduleService,
  );
  final settingsRepository = LocalSettingsRepository(
    localDb: SettingsLocalDb(),
  );
  final builtinWordBankRepository = BuiltinWordBankRepository();
  final dailyWordRecommendationService = DailyWordRecommendationService();
  final initialSettings = await settingsRepository.fetch();
  final syncStateRepository = LocalSyncStateRepository(
    localDb: SyncStateLocalDb(),
  );
  final notificationService = NotificationService();
  await notificationService.initialize();
  final pronunciationService = PronunciationService();
  await pronunciationService.initialize(initialSettings);
  final openAiCredentials = SecureLearningImageCredentials();
  final aiHistoryStore = HiveLearningImageStore();
  final wordContributionImportService = WordContributionImportService(
    scheduleService: scheduleService,
  );
  final installStateService = InstallStateService();
  var allowAutoRestoreWhenLocalEmpty = true;
  if (Platform.isIOS) {
    allowAutoRestoreWhenLocalEmpty = await installStateService
        .shouldAutoRestoreOnEmptyData();
  }
  final imageStorage = ImageStorage(catalogCache: catalogCache);
  CloudSyncService? cloudSyncService;
  final cloudSyncAvailable =
      Platform.isMacOS || (Platform.isIOS && _enableIOSCloudSync);
  if (cloudSyncAvailable) {
    cloudSyncService = CloudSyncService(
      wordRepository: repository,
      imageStorage: Platform.isIOS ? imageStorage : null,
      settingsRepository: settingsRepository,
      syncStateRepository: syncStateRepository,
      containerId: 'iCloud.com.yunxu.yunxulearn',
      allowAutoRestoreWhenLocalEmpty: allowAutoRestoreWhenLocalEmpty,
    );
  }

  runApp(
    MultiProvider(
      providers: [
        Provider<OnlinePictureService>(
          create: (_) {
            final store = PictureCatalogStore();
            return OnlinePictureService(
              readCache: store.read,
              writeCache: store.write,
              saveSource: store.saveSource,
              readSource: store.readSource,
            );
          },
          dispose: (_, service) => service.dispose(),
        ),
        ChangeNotifierProvider<LearningImageNotifier>(
          create: (_) => LearningImageNotifier(
            service: LearningImageService(),
            store: aiHistoryStore,
            credentials: openAiCredentials,
            chatGptConnection:
                !kIsWeb &&
                    (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)
                ? ChatGptConnection()
                : null,
            claudeCredentials: SecureLearningImageCredentials(
              provider: AiProvider.claude,
            ),
          )..initialize(),
        ),
        Provider<PronunciationService>.value(value: pronunciationService),
        Provider<KkPronunciationRepository>(
          create: (_) => KkPronunciationRepository(),
        ),
        if (Platform.isIOS)
          Provider<VoicePracticeService>(
            create: (_) => VoicePracticeService(
              loadOpenAiKey: openAiCredentials.load,
              saveAttempt: aiHistoryStore.putAttempt,
            ),
            dispose: (_, service) => service.dispose(),
          ),
        Provider<BuiltinWordBankRepository>.value(
          value: builtinWordBankRepository,
        ),
        Provider<WordBankRefreshService>(
          create: (_) => WordBankRefreshService(
            lookup: builtinWordBankRepository.findExact,
          ),
        ),
        Provider<DailyWordRecommendationService>.value(
          value: dailyWordRecommendationService,
        ),
        Provider<WordContributionShareService>(
          create: (_) => WordContributionShareService(),
        ),
        ChangeNotifierProvider(
          create: (context) => WordsNotifier(
            onlinePictures: context.read<OnlinePictureService>(),
            repository: repository,
            scheduleService: scheduleService,
            sortService: SortService(),
            imageStorage: imageStorage,
            wordContributionImportService: wordContributionImportService,
            syncStateRepository: syncStateRepository,
            syncService: cloudSyncService,
            initialSyncEnabled: initialSettings.syncEnabled,
            initialSyncIntervalSeconds: initialSettings.syncIntervalSeconds,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => SettingsNotifier(
            repository: settingsRepository,
            notificationService: notificationService,
            pronunciationService: pronunciationService,
          ),
        ),
      ],
      child: const EnglishLearningApp(),
    ),
  );
}

class EnglishLearningApp extends StatelessWidget {
  const EnglishLearningApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '英文學習',
      theme: AppTheme.light(),
      routes: {
        '/': (context) => const HomePage(),
        '/add': (context) => const AddWordPage(),
        '/edit': (context) => const EditWordPage(),
        '/detail': (context) => const WordDetailPage(),
      },
    );
  }
}
