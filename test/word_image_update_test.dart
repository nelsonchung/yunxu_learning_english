import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:yunxu_learning_english/data/repositories/local_word_repository.dart';
import 'package:yunxu_learning_english/data/sources/word_local_db.dart';
import 'package:yunxu_learning_english/data/repositories/settings_repository.dart';
import 'package:yunxu_learning_english/data/repositories/sync_state_repository.dart';
import 'package:yunxu_learning_english/domain/models/app_settings.dart';
import 'package:yunxu_learning_english/domain/models/sync_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunxu_learning_english/data/repositories/word_repository.dart';
import 'package:yunxu_learning_english/data/storage/image_storage.dart';
import 'package:yunxu_learning_english/domain/models/picture_reference.dart';
import 'package:yunxu_learning_english/domain/services/online_picture_service.dart';
import 'package:yunxu_learning_english/domain/models/word_card.dart';
import 'package:yunxu_learning_english/domain/services/cloud_sync_service.dart';
import 'package:yunxu_learning_english/domain/services/review_schedule_service.dart';
import 'package:yunxu_learning_english/domain/services/sort_service.dart';
import 'package:yunxu_learning_english/domain/services/word_contribution_import_service.dart';
import 'package:yunxu_learning_english/presentation/state/words_notifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _Storage storage;
  late _Repository repository;
  late WordsNotifier notifier;
  late WordCard original;

  Future<void> initialize({
    CloudSyncService? cloud,
    OnlinePictureService? pictures,
  }) async {
    final schedule = ReviewScheduleService();
    notifier = WordsNotifier(
      repository: repository,
      scheduleService: schedule,
      sortService: SortService(),
      imageStorage: storage,
      syncService: cloud,
      onlinePictures: pictures,
      wordContributionImportService: WordContributionImportService(
        scheduleService: schedule,
      ),
    );
    await notifier.load();
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('word_image_test');
    storage = _Storage(directory);
    final now = DateTime(2026, 10, 4);
    original = WordCard(
      id: 'chirp',
      word: 'chirp',
      meaning: '啾啾叫',
      sentences: ['Birds chirp.'],
      partsOfSpeech: const [PartOfSpeech.verb],
      memoryHint: '小鳥叫聲',
      customTags: const ['動物'],
      origin: WordOrigin.manual,
      createdAt: now,
      updatedAt: now,
      reviewSchedule: const [1, 3, 7],
      nextReviewIndex: 0,
      nextReviewDate: now,
      history: const [],
      isDeleted: false,
      imagePath: '${directory.path}/old.png',
    );
    await File(original.imagePath!).writeAsBytes([1, 2, 3]);
    repository = _Repository(original);
    await initialize();
  });

  for (final changed in [false, true]) {
    test('download during add sync rechecks card (changed=$changed)', () async {
      notifier.dispose();
      final cloud = _Cloud();
      await initialize(cloud: cloud);
      await notifier.addWord(word: 'apple', meaning: '蘋果', sentences: []);
      final added = repository.card;
      expect(notifier.isSyncing, isTrue);
      final save = notifier.updateWordImage(added.id, [
        4,
        5,
      ], expectedCard: added);
      await Future<void>.delayed(Duration.zero);
      expect(storage.started.isCompleted, isFalse);
      if (changed) repository.card = added.copyWith(meaning: '已修改');
      cloud.gate.complete(true);
      if (changed) {
        await expectLater(save, throwsStateError);
        expect(storage.started.isCompleted, isFalse);
        expect(cloud.calls, 1);
      } else {
        await save;
        expect(await File(repository.card.imagePath!).readAsBytes(), [4, 5]);
        expect(cloud.calls, 2);
      }
      await Future<void>.delayed(Duration.zero);
    });
  }

  const ref = (word: 'chirp', etag: '"v1"');

  test(
    'iOS catalog cache is separate and sends no file in sync or backup',
    () async {
      notifier.dispose();
      final cache = Directory(
        '${directory.path}/Library/Caches/catalog-images',
      );
      storage = _Storage(directory, catalogCache: cache);
      await initialize();
      await notifier.updateWordImage(original.id, [
        8,
        9,
      ], pictureReference: ref);
      final file = File(repository.card.imagePath!);
      expect(file.parent.path, cache.path);
      expect(await file.readAsBytes(), [8, 9]);
      final db = _MemoryDb();
      final local = LocalWordRepository(
        localDb: db,
        scheduleService: ReviewScheduleService(),
        catalogCache: cache,
      );
      await local.update(repository.card);
      expect(db.data['imagePath'], startsWith('catalog-images/'));
      expect(db.data['imageBytes'], isNull);
      expect((await local.fetchAll()).single.imagePath, file.path);
      const channel = MethodChannel('cloud_sync');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final pushes = <Map>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'pushChanges') {
          pushes.add((call.arguments['records'] as List).single as Map);
        }
        return null;
      });
      final cloud = CloudSyncService(
        wordRepository: local,
        settingsRepository: _Settings(),
        syncStateRepository: _State(),
        containerId: 'test',
        imageStorage: storage,
      );
      expect(await cloud.sync(), true);
      expect(await cloud.backupNow(), true);
      expect(pushes, hasLength(2));
      for (final upload in pushes) {
        expect(upload.containsKey('imagePath'), false);
        expect(upload['imageBytes'], isNull);
        expect(decodePictureReference(upload['pictureReference']), ref);
      }
      await file.delete();
      final evicted = (await local.fetchAll()).single;
      expect(evicted.imagePath, isNull);
      expect(evicted.pictureReference, ref);
    },
  );

  test(
    'verified old catalog photo moves out of Documents only after a successful write',
    () async {
      notifier.dispose();
      final cache = Directory('${directory.path}/Caches/catalog-images');
      storage = _Storage(directory, catalogCache: cache);
      final pictures = _Pictures();
      addTearDown(pictures.dispose);
      await initialize(pictures: pictures);
      pictures.result.complete(
        OnlinePicture(Uint8List.fromList([1, 2, 3]), null, reference: ref),
      );
      repository.onUpdate = (_) async => throw StateError('write failed');
      await notifier.refreshCatalogPicture(original);
      expect(await File(original.imagePath!).exists(), true);
      expect(await cache.list().length, 0);
      repository.onUpdate = null;
      await notifier.refreshCatalogPicture(original);
      expect(repository.card.retainCloudImage, true);
      expect(repository.card.updatedAt, original.updatedAt);
      expect(File(repository.card.imagePath!).parent.path, cache.path);
      expect(await File(original.imagePath!).exists(), false);
      await notifier.updateWordImage(original.id, [3, 4]);
      expect(File(repository.card.imagePath!).parent.path, directory.path);
      expect(repository.card.pictureReference, isNull);
    },
  );

  for (final matches in [true, false]) {
    test(
      'legacy file is classified only after content verification (matches=$matches)',
      () async {
        notifier.dispose();
        final pictures = _Pictures();
        addTearDown(pictures.dispose);
        await initialize(pictures: pictures);
        pictures.result.complete(
          OnlinePicture(
            Uint8List.fromList([1, 2, matches ? 3 : 4]),
            null,
            reference: ref,
          ),
        );
        await notifier.refreshCatalogPicture(original);
        expect(repository.card.pictureReference, matches ? ref : null);
        expect(repository.card.retainCloudImage, matches);
        expect(repository.card.imagePath, original.imagePath);
        expect(repository.card.updatedAt, original.updatedAt);
        expect(await File(original.imagePath!).readAsBytes(), [1, 2, 3]);
      },
    );
  }

  test(
    'catalog backup omits files, preserves cached copies and clears references for private photos',
    () async {
      const channel = MethodChannel('cloud_sync');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      late Map uploaded;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'pushChanges') {
          uploaded = (call.arguments['records'] as List).single as Map;
        }
        if (call.method == 'fetchChanges') {
          return [
            {
              ...uploaded,
              'updatedAt':
                  repository.card.updatedAt.millisecondsSinceEpoch + 1000,
            },
          ];
        }
        return null;
      });
      final cloud = CloudSyncService(
        wordRepository: repository,
        settingsRepository: _Settings(),
        syncStateRepository: _State(),
        containerId: 'test',
      );
      await notifier.updateWordImage(original.id, [
        8,
        9,
      ], pictureReference: ref);
      final path = repository.card.imagePath!;
      expect(WordCard.fromMap(repository.card.toMap()).pictureReference, ref);
      expect(await cloud.backupNow(), true);
      expect(uploaded.containsKey('imagePath'), false);
      expect(uploaded['imageBytes'], isNull);
      expect(decodePictureReference(uploaded['pictureReference']), ref);
      repository.card = repository.card.copyWith(retainCloudImage: true);
      expect(await cloud.backupNow(), true);
      expect(uploaded.containsKey('imageBytes'), false);
      expect(uploaded.containsKey('imagePath'), false);
      expect(await cloud.restoreNow(), true);
      expect(repository.card.imagePath, path);
      repository.card = original.copyWith(imagePath: null);
      expect(await cloud.restoreNow(), true);
      expect(repository.card.pictureReference, ref);
      expect(repository.card.imagePath, isNull);
      await notifier.load();
      await notifier.updateWordImage(original.id, [2, 3]);
      expect(repository.card.pictureReference, isNull);
      expect(await cloud.backupNow(), true);
      expect(uploaded.containsKey('pictureReference'), true);
      expect(uploaded['pictureReference'], isNull);
      expect(uploaded['imageBytes'], [2, 3]);
      await notifier.updateWord(
        card: repository.card,
        word: 'chirp',
        meaning: '叫',
        sentences: [],
        removeImage: true,
      );
      expect(await cloud.backupNow(), true);
      expect(uploaded['pictureReference'], 'none');
      expect(await cloud.restoreNow(), true);
      expect(repository.card.imageCleared, true);
    },
  );

  test(
    'due picture is restored once and cache-only writes keep the original date',
    () async {
      notifier.dispose();
      repository.card = original.copyWith(
        imagePath: null,
        pictureReference: ref,
        nextReviewDate: DateTime(2000),
      );
      final pictures = _Pictures();
      addTearDown(pictures.dispose);
      await initialize(pictures: pictures);
      await pictures.started.future;
      final concurrent = notifier.refreshCatalogPicture(repository.card);
      pictures.result.complete(
        OnlinePicture(Uint8List.fromList([1, 2]), null, reference: ref),
      );
      await concurrent;
      expect(pictures.requests, 1);
      expect(pictures.cached, false);
      expect(repository.card.updatedAt, original.updatedAt);
      expect(await File(repository.card.imagePath!).readAsBytes(), [1, 2]);
    },
  );

  test('personal replacement wins over an in-flight catalog refresh', () async {
    notifier.dispose();
    repository.card = original.copyWith(pictureReference: ref);
    final pictures = _Pictures();
    addTearDown(pictures.dispose);
    await initialize(pictures: pictures);
    final pending = notifier.refreshCatalogPicture(repository.card);
    await pictures.started.future;
    expect(pictures.cached, true);
    await notifier.updateWordImage(original.id, [9]);
    pictures.result.complete(
      OnlinePicture(
        Uint8List.fromList([2]),
        null,
        reference: (word: 'chirp', etag: '"v2"'),
      ),
    );
    await pending;
    await notifier.refreshCatalogPicture(repository.card);
    expect(pictures.requests, 1);
    expect(repository.card.pictureReference, isNull);
    expect(await File(repository.card.imagePath!).readAsBytes(), [9]);
  });

  test('offline catalog refresh retains cached file', () async {
    notifier.dispose();
    repository.card = original.copyWith(pictureReference: ref);
    final pictures = _Pictures();
    addTearDown(pictures.dispose);
    await initialize(pictures: pictures);
    final pending = notifier.refreshCatalogPicture(repository.card);
    await pictures.started.future;
    pictures.result.completeError(const OnlinePictureException('offline'));
    await pending;
    expect(repository.card.imagePath, original.imagePath);
    expect(await File(original.imagePath!).exists(), true);
  });

  test('cloud assets survive staging cleanup and upload by path', () async {
    const channel = MethodChannel('cloud_sync');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    late Directory staging;
    late Map uploaded;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'fetchChanges') {
        staging = Directory(call.arguments['imageDirectory'] as String);
        final file = await File(
          '${staging.path}/cloud.jpg',
        ).writeAsBytes([7, 8]);
        return [
          {
            'id': original.id,
            'word': original.word,
            'updatedAt': original.updatedAt.millisecondsSinceEpoch + 1000,
            'imagePath': file.path,
          },
        ];
      }
      if (call.method == 'pushChanges') {
        uploaded = (call.arguments['records'] as List).single as Map;
      }
      return null;
    });
    final cloud = CloudSyncService(
      wordRepository: repository,
      settingsRepository: _Settings(),
      syncStateRepository: _State(),
      containerId: 'test',
      imageStorage: storage,
    );
    expect(await cloud.restoreNow(), isTrue);
    expect(await staging.exists(), isFalse);
    final path = repository.card.imagePath!;
    expect(await File(path).readAsBytes(), [7, 8]);
    expect(repository.card.imageBytes, isNull);
    expect(await cloud.sync(), isTrue);
    expect(await staging.exists(), isFalse);
    expect(repository.card.imagePath, path);
    expect(await cloud.backupNow(), isTrue);
    expect(uploaded['imagePath'], path);
    expect(uploaded.containsKey('imageBytes'), isFalse);
  });

  tearDown(() async {
    notifier.dispose();
    await directory.delete(recursive: true);
  });

  test(
    'image-only commit preserves latest review state and deletes old image after commit',
    () async {
      await notifier.markReviewed(original);
      final before = notifier.findById(original.id)!;
      repository.onUpdate = (_) async {
        expect(await File(original.imagePath!).exists(), isTrue);
      };
      await notifier.updateWordImage(original.id, [
        4,
        5,
      ], expectedCard: original);
      final updated = notifier.findById(original.id)!;
      expect(updated.history, before.history);
      expect(updated.nextReviewIndex, before.nextReviewIndex);
      expect(updated.meaning, original.meaning);
      expect(updated.customTags, original.customTags);
      expect(updated.imagePath, endsWith('.png'));
      expect(updated.imageCleared, isFalse);
      expect(await File(original.imagePath!).exists(), isFalse);
    },
  );

  test(
    'repository failure retains old image and removes uncommitted file',
    () async {
      repository.onUpdate = (_) async => throw StateError('disk full');
      await expectLater(
        notifier.updateWordImage(original.id, [4, 5]),
        throwsStateError,
      );
      expect(notifier.findById(original.id)!.imagePath, original.imagePath);
      expect(await File(original.imagePath!).exists(), isTrue);
      expect(await directory.list().length, 1);
    },
  );

  test(
    'text edits during generation reject stale image even after replacement confirmation',
    () async {
      await notifier.updateWord(
        card: original,
        word: original.word,
        meaning: '新的意思',
        sentences: original.sentences,
        partsOfSpeech: original.partsOfSpeech,
      );
      await expectLater(
        notifier.updateWordImage(
          original.id,
          [4, 5],
          expectedCard: original,
          allowImageReplacement: true,
        ),
        throwsStateError,
      );
      expect(notifier.findById(original.id)!.meaning, '新的意思');
      expect(await directory.list().length, 1);
    },
  );

  test('changed image requires explicit replacement confirmation', () async {
    await notifier.updateWordImage(original.id, [4, 5]);
    await expectLater(
      notifier.updateWordImage(original.id, [6], expectedCard: original),
      throwsStateError,
    );
    await notifier.updateWordImage(
      original.id,
      [6],
      expectedCard: original,
      allowImageReplacement: true,
    );
    expect(
      await File(notifier.findById(original.id)!.imagePath!).readAsBytes(),
      [6],
    );
  });

  test('deleted words cannot receive generated images', () async {
    await notifier.deleteWord(original);
    await expectLater(
      notifier.updateWordImage(original.id, [4, 5]),
      throwsStateError,
    );
    expect(notifier.findById(original.id), isNull);
  });

  test(
    'queued text edit retains newly committed image and latest review data',
    () async {
      storage.saveGate = Completer<void>();
      final imageUpdate = notifier.updateWordImage(original.id, [4, 5]);
      await storage.started.future;
      final textUpdate = notifier.updateWord(
        card: original,
        word: original.word,
        meaning: '改寫意思',
        sentences: original.sentences,
        partsOfSpeech: original.partsOfSpeech,
      );
      storage.saveGate!.complete();
      await imageUpdate;
      final imagePath = notifier.findById(original.id)!.imagePath;
      await textUpdate;
      expect(notifier.findById(original.id)!.imagePath, imagePath);
      expect(notifier.findById(original.id)!.meaning, '改寫意思');
      expect(await File(imagePath!).exists(), isTrue);
    },
  );

  test(
    'old-file cleanup failure does not turn successful commit into failure',
    () async {
      storage.failOldDelete = original.imagePath;
      await notifier.updateWordImage(original.id, [4, 5]);
      expect(
        notifier.findById(original.id)!.imagePath,
        isNot(original.imagePath),
      );
    },
  );
}

class _Storage extends ImageStorage {
  _Storage(this.directory, {super.catalogCache});
  final Directory directory;
  final started = Completer<void>();
  Completer<void>? saveGate;
  String? failOldDelete;
  int serial = 0;

  @override
  Future<String> saveImage(File source) async =>
      (await source.copy('${directory.path}/restored${serial++}.jpg')).path;

  @override
  Future<String> saveBytes(List<int> bytes, {String extension = '.jpg'}) async {
    if (!started.isCompleted) started.complete();
    if (saveGate != null) await saveGate!.future;
    final file = File('${directory.path}/new${serial++}$extension');
    await file.writeAsBytes(bytes);
    return file.path;
  }

  @override
  Future<void> deleteImage(String pathValue) async {
    if (pathValue == failOldDelete) throw FileSystemException('cleanup failed');
    await super.deleteImage(pathValue);
  }
}

class _Repository implements WordRepository {
  _Repository(this.card);
  WordCard card;
  Future<void> Function(WordCard)? onUpdate;
  @override
  Future<void> update(WordCard value) async {
    await onUpdate?.call(value);
    card = value;
  }

  @override
  Future<List<WordCard>> fetchAll({bool includeDeleted = false}) async => [
    card,
  ];
  @override
  Future<List<WordCard>> fetchDue(DateTime day) async => [];
  @override
  Future<void> add(WordCard value) async => card = value;
  @override
  Future<void> delete(String id) async {}
  @override
  Future<int> migrateImageBytesToPaths({
    required Future<String> Function(List<int>) saveBytes,
  }) async => 0;
}

class _Cloud implements CloudSyncService {
  final gate = Completer<bool>();
  int calls = 0;
  @override
  Future<bool> sync() {
    calls++;
    return gate.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _State implements SyncStateRepository {
  SyncState state = SyncState();
  @override
  Future<SyncState> fetch() async => state;
  @override
  Future<void> save(SyncState value) async => state = value;
}

class _Settings implements SettingsRepository {
  @override
  Future<AppSettings> fetch() async => AppSettings.defaults();
  @override
  Future<void> save(AppSettings settings) async {}
  @override
  Future<bool> hasSavedSettings() async => true;
}

class _Pictures extends OnlinePictureService {
  final started = Completer<void>();
  final result = Completer<OnlinePicture?>();
  int requests = 0;
  bool? cached;
  @override
  Future<OnlinePicture?> verifyLegacySource(String word, String filename) =>
      result.future;
  @override
  Future<OnlinePicture?> refresh(
    PictureReference reference, {
    required bool cached,
  }) {
    this.cached = cached;
    requests++;
    if (!started.isCompleted) started.complete();
    return result.future;
  }
}

class _MemoryDb extends WordLocalDb {
  late Map<String, Object?> data;
  @override
  Future<void> put(String id, Map<String, Object?> value) async => data = value;
  @override
  Future<void> forEach(
    FutureOr<void> Function(String id, Map data) action,
  ) async {
    await action(data['id'] as String, data);
  }
}
