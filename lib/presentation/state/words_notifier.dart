import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:uuid/uuid.dart';

import '../../data/repositories/sync_state_repository.dart';
import '../../data/repositories/word_repository.dart';
import '../../data/storage/image_storage.dart';
import '../../domain/models/picture_reference.dart';
import '../../domain/models/sync_state.dart';
import '../../domain/models/word_card.dart';
import '../../domain/services/cloud_sync_service.dart';
import '../../domain/services/online_picture_service.dart';
import '../../domain/services/review_schedule_service.dart';
import '../../domain/services/sort_service.dart';
import '../../domain/services/word_contribution_import_service.dart';
import '../../domain/services/word_bank_refresh_service.dart';

class WordsNotifier extends ChangeNotifier {
  WordsNotifier({
    required WordRepository repository,
    required ReviewScheduleService scheduleService,
    required SortService sortService,
    required ImageStorage imageStorage,
    required WordContributionImportService wordContributionImportService,
    SyncStateRepository? syncStateRepository,
    CloudSyncService? syncService,
    OnlinePictureService? onlinePictures,
    bool initialSyncEnabled = true,
    int initialSyncIntervalSeconds = 60,
  }) : _repository = repository,
       _scheduleService = scheduleService,
       _sortService = sortService,
       _imageStorage = imageStorage,
       _wordContributionImportService = wordContributionImportService,
       _syncStateRepository = syncStateRepository,
       _syncService = syncService,
       _onlinePictures = onlinePictures,
       _syncEnabled = initialSyncEnabled,
       _syncIntervalSeconds = initialSyncIntervalSeconds > 0
           ? initialSyncIntervalSeconds
           : 60;

  final WordRepository _repository;
  final ReviewScheduleService _scheduleService;
  final SortService _sortService;
  final ImageStorage _imageStorage;
  final WordContributionImportService _wordContributionImportService;
  final SyncStateRepository? _syncStateRepository;
  final CloudSyncService? _syncService;
  final OnlinePictureService? _onlinePictures;
  final _pictureRequests = <String, Future<void>>{};
  bool _prefetching = false;
  bool _disposed = false;
  final _uuid = const Uuid();

  final List<WordCard> _words = [];
  Future<void> _wordMutationQueue = Future<void>.value();
  int _pendingWordMutations = 0;
  static const int _autoSyncImageByteLimit = 20 * 1024 * 1024;
  SortMode _sortMode = SortMode.createdAtDesc;
  bool _isLoading = false;
  Completer<void>? _activeSync;
  bool get _isSyncing => _activeSync != null;
  bool _isUpdatingWordImage = false;
  bool _isRefreshingWordBank = false;
  bool _syncQueued = false;
  bool _isBackingUp = false;
  bool _isRestoring = false;
  Timer? _pollingTimer;
  int _syncIntervalSeconds;
  bool _syncEnabled;
  int _loadedImageBytes = 0;
  DateTime? _lastSyncAt;
  DateTime? _lastSyncAttemptAt;
  String? _lastSyncErrorCode;
  String? _lastSyncErrorMessage;
  RestoreStatus _restoreStatus = RestoreStatus.idle;

  List<WordCard> get words => _sortService.sort(_words, _sortMode);
  SortMode get sortMode => _sortMode;
  bool get isLoading => _isLoading;
  bool get isSyncing => _isSyncing;
  bool get isBackingUp => _isBackingUp;
  bool get isRestoring => _isRestoring;
  bool get isRefreshingWordBank => _isRefreshingWordBank;
  bool get syncSupported => _syncService != null;
  bool get syncEnabled => _syncEnabled;
  bool get canSync => syncSupported && syncEnabled;
  int get totalWords => _words.length;
  int get pendingWordsCount =>
      _words.where((card) => card.needsCompletion).length;
  int get dueWordsCount => dueToday().length;
  int get difficultWordsCount =>
      _words.where((card) => !card.isDeleted && card.isDifficult).length;
  int get manualWordsCount =>
      _words.where((card) => card.origin == WordOrigin.manual).length;
  int get unknownWordsCount =>
      _words.where((card) => card.origin == WordOrigin.unknown).length;
  Map<String, int> get customTagCounts {
    final counts = <String, int>{};
    for (final card in _words) {
      for (final tag in card.customTags) {
        counts[tag] = (counts[tag] ?? 0) + 1;
      }
    }

    final entries = counts.entries.toList(growable: false)
      ..sort((a, b) {
        final countCompare = b.value.compareTo(a.value);
        if (countCompare != 0) {
          return countCompare;
        }
        return a.key.toLowerCase().compareTo(b.key.toLowerCase());
      });

    return Map<String, int>.unmodifiable(Map<String, int>.fromEntries(entries));
  }

  List<String> get availableCustomTags =>
      customTagCounts.keys.toList(growable: false);
  DateTime? get lastSyncAt => _lastSyncAt;
  DateTime? get lastSyncAttemptAt => _lastSyncAttemptAt;
  String? get lastSyncErrorCode => _lastSyncErrorCode;
  String? get lastSyncErrorMessage => _lastSyncErrorMessage;
  RestoreStatus get restoreStatus => _restoreStatus;
  bool get hasSyncError => _lastSyncErrorCode != null;

  WordCard? findById(String id) {
    for (final card in _words) {
      if (card.id == id) {
        return card;
      }
    }
    return null;
  }

  List<WordCard> dueToday() {
    return dueOnOrBefore(DateTime.now());
  }

  List<WordCard> dueOnOrBefore(DateTime day) {
    final due = _words
        .where((card) => _scheduleService.isDueOnOrBefore(card, day))
        .toList();
    due.sort((a, b) => a.nextReviewDate.compareTo(b.nextReviewDate));
    return due;
  }

  List<WordCard> reviewQueueFor(DateTime day) {
    return dueOnOrBefore(
      day,
    ).where((card) => !_wasHandledOn(card, day)).toList(growable: false);
  }

  List<WordCard> difficultPracticeQueueFor(DateTime day) {
    final difficult = _words
        .where(
          (card) =>
              !card.isDeleted && card.isDifficult && !_wasHandledOn(card, day),
        )
        .toList();
    difficult.sort((first, second) {
      final recencyCompare = _latestStrugglingReviewAt(
        second,
      ).compareTo(_latestStrugglingReviewAt(first));
      if (recencyCompare != 0) {
        return recencyCompare;
      }

      final severityCompare = _latestStrugglingSeverity(
        second,
      ).compareTo(_latestStrugglingSeverity(first));
      if (severityCompare != 0) {
        return severityCompare;
      }

      return first.word.toLowerCase().compareTo(second.word.toLowerCase());
    });
    return List<WordCard>.unmodifiable(difficult);
  }

  int handledReviewCountOn(DateTime day) {
    return _words.where((card) => _wasHandledOn(card, day)).length;
  }

  bool _wasHandledOn(WordCard card, DateTime day) {
    if (card.history.any((reviewedAt) => _isSameLocalDay(reviewedAt, day))) {
      return true;
    }

    final masteredAt = card.masteredAt;
    return card.isMastered &&
        masteredAt != null &&
        _isSameLocalDay(masteredAt, day) &&
        _scheduleService.isDueOnOrBefore(
          card.copyWith(reviewState: WordReviewState.active),
          day,
        );
  }

  bool _isSameLocalDay(DateTime first, DateTime second) {
    final firstLocal = first.toLocal();
    final secondLocal = second.toLocal();
    return firstLocal.year == secondLocal.year &&
        firstLocal.month == secondLocal.month &&
        firstLocal.day == secondLocal.day;
  }

  DateTime _latestStrugglingReviewAt(WordCard card) {
    final ratings = card.alignedReviewRatings;
    for (var index = ratings.length - 1; index >= 0; index--) {
      if (ratings[index].isStruggling) {
        return card.history[index];
      }
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  int _latestStrugglingSeverity(WordCard card) {
    for (final rating in card.alignedReviewRatings.reversed) {
      if (rating == ReviewRating.forgot) {
        return 2;
      }
      if (rating == ReviewRating.hard) {
        return 1;
      }
    }
    return 0;
  }

  List<WordCard> developerContributionWords({bool includeUnknown = false}) {
    final selectedOrigins = <WordOrigin>{
      WordOrigin.manual,
      if (includeUnknown) WordOrigin.unknown,
    };
    return _words
        .where((card) => selectedOrigins.contains(card.origin))
        .toList(growable: false);
  }

  Future<void> load() async {
    if (_isLoading || _isRefreshingWordBank) {
      return;
    }

    _isLoading = true;
    notifyListeners();

    try {
      final migratedCount = await _repository.migrateImageBytesToPaths(
        saveBytes: _imageStorage.saveBytes,
      );
      if (kDebugMode && migratedCount > 0) {
        debugPrint(
          'WordsNotifier migrated $migratedCount image records to path',
        );
      }
      final all = await _repository.fetchAll();
      _words
        ..clear()
        ..addAll(all);
      _logImageStats(_words);
      unawaited(_prefetchDuePictures());

      if (_syncService != null) {
        await _refreshSyncState(notify: false);
        if (_shouldAutoSyncInBackground) {
          _startPolling();
        } else {
          _stopPolling();
        }
      }
    } catch (error, stackTrace) {
      debugPrint('WordsNotifier load failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> syncNow() async {
    final syncService = _syncService;
    if (syncService == null || !_syncEnabled) {
      return false;
    }
    if (_isSyncing ||
        _isBackingUp ||
        _pendingWordMutations > 0 ||
        _isUpdatingWordImage ||
        _isRefreshingWordBank ||
        _isRestoring) {
      _syncQueued = true;
      return false;
    }
    _activeSync = Completer<void>();
    notifyListeners();
    var success = false;
    var shouldRunQueuedSync = false;
    try {
      success = await syncService.sync();
      final refreshed = await _repository.fetchAll();
      _words
        ..clear()
        ..addAll(refreshed);
      await _refreshSyncState(notify: false);
    } finally {
      shouldRunQueuedSync = _syncQueued && canSync;
      _syncQueued = false;
      _activeSync!.complete();
      _activeSync = null;
      notifyListeners();
      if (shouldRunQueuedSync) {
        unawaited(syncNow());
      }
    }
    if (success) unawaited(_prefetchDuePictures());
    return success;
  }

  Future<bool> backupNow() async {
    final syncService = _syncService;
    if (syncService == null ||
        _isBackingUp ||
        _isRestoring ||
        _isSyncing ||
        _isRefreshingWordBank) {
      return false;
    }
    _isBackingUp = true;
    notifyListeners();
    var success = false;
    try {
      success = await syncService.backupNow();
      await _refreshSyncState(notify: false);
    } finally {
      _isBackingUp = false;
      notifyListeners();
      if (_syncQueued && canSync) {
        _syncQueued = false;
        unawaited(syncNow());
      }
    }
    return success;
  }

  Future<bool> restoreNow() async {
    final syncService = _syncService;
    if (syncService == null ||
        _isRestoring ||
        _isBackingUp ||
        _isSyncing ||
        _isRefreshingWordBank ||
        _isUpdatingWordImage) {
      return false;
    }
    _isRestoring = true;
    notifyListeners();
    var success = false;
    try {
      success = await syncService.restoreNow();
      final refreshed = await _repository.fetchAll();
      _words
        ..clear()
        ..addAll(refreshed);
      await _refreshSyncState(notify: false);
    } finally {
      _isRestoring = false;
      notifyListeners();
      if (_syncQueued && canSync) {
        _syncQueued = false;
        unawaited(syncNow());
      }
    }
    if (success) unawaited(_prefetchDuePictures());
    return success;
  }

  void setSyncIntervalSeconds(int seconds) {
    if (seconds <= 0 || _syncIntervalSeconds == seconds) {
      return;
    }
    _syncIntervalSeconds = seconds;
    if (canSync) {
      _stopPolling();
      _startPolling();
    }
  }

  void setSyncEnabled(bool value) {
    if (_syncEnabled == value) {
      return;
    }
    _syncEnabled = value;
    if (!_syncEnabled) {
      _syncQueued = false;
      _stopPolling();
      notifyListeners();
      return;
    }

    if (_syncService != null) {
      if (_shouldAutoSyncInBackground) {
        _startPolling();
      } else {
        _stopPolling();
      }
    }
    notifyListeners();
  }

  void _startPolling() {
    if (!canSync || !_shouldAutoSyncInBackground) {
      return;
    }
    if (_pollingTimer?.isActive == true) {
      return;
    }
    _pollingTimer = Timer.periodic(
      Duration(seconds: _syncIntervalSeconds),
      (_) => unawaited(syncNow()),
    );
  }

  void _stopPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
  }

  Future<void> _refreshSyncState({bool notify = true}) async {
    final repository = _syncStateRepository;
    final syncService = _syncService;
    if (repository == null || syncService == null) {
      return;
    }

    final state = await repository.fetch();
    _lastSyncAt = state.lastSyncAt;
    _lastSyncAttemptAt = state.lastAttemptAt;
    _lastSyncErrorCode = state.lastErrorCode;
    _lastSyncErrorMessage = state.lastErrorMessage;
    _restoreStatus = state.restoreStatus;

    if (notify) {
      notifyListeners();
    }
  }

  void _logImageStats(List<WordCard> cards) {
    if (!kDebugMode) {
      return;
    }
    var images = 0;
    var totalBytes = 0;
    var maxBytes = 0;
    for (final card in cards) {
      if (card.pictureReference != null) continue;
      var size = 0;
      final bytes = card.imageBytes;
      if (bytes != null && bytes.isNotEmpty) {
        size = bytes is Uint8List ? bytes.lengthInBytes : bytes.length;
      } else if (card.imagePath != null) {
        final file = File(card.imagePath!);
        if (file.existsSync()) {
          try {
            size = file.lengthSync();
          } catch (_) {
            size = 0;
          }
        }
      }

      if (size <= 0) {
        continue;
      }
      images++;
      totalBytes += size;
      if (size > maxBytes) {
        maxBytes = size;
      }
    }
    _loadedImageBytes = totalBytes;
    debugPrint(
      'WordsNotifier image stats: cards=${cards.length}, images=$images, '
      'total=${(totalBytes / (1024 * 1024)).toStringAsFixed(2)}MB, '
      'max=${(maxBytes / (1024 * 1024)).toStringAsFixed(2)}MB',
    );
    if (!_shouldAutoSyncInBackground) {
      debugPrint(
        'WordsNotifier: auto sync disabled because image data is '
        '${(totalBytes / (1024 * 1024)).toStringAsFixed(2)}MB '
        '(limit ${(_autoSyncImageByteLimit / (1024 * 1024)).toStringAsFixed(0)}MB).',
      );
    }
  }

  bool get _shouldAutoSyncInBackground =>
      _syncEnabled && _loadedImageBytes <= _autoSyncImageByteLimit;

  @override
  void dispose() {
    _disposed = true;
    _stopPolling();
    super.dispose();
  }

  void setSortMode(SortMode mode) {
    _sortMode = mode;
    notifyListeners();
  }

  Future<void> addWord({
    required String word,
    required String meaning,
    required List<String> sentences,
    List<PartOfSpeech> partsOfSpeech = const [],
    @Deprecated('Use partsOfSpeech') PartOfSpeech? partOfSpeech,
    String memoryHint = '',
    List<String> customTags = const [],
    WordOrigin origin = WordOrigin.manual,
    File? imageFile,
  }) async {
    final normalizedParts = WordCard.normalizePartsOfSpeech(
      partsOfSpeech.isNotEmpty
          ? partsOfSpeech
          : (partOfSpeech != null ? [partOfSpeech] : const <PartOfSpeech>[]),
    );
    final trimmedWord = word.trim();
    if (trimmedWord.isEmpty) {
      throw ArgumentError('word cannot be empty');
    }

    final cleanedSentences = sentences
        .map((sentence) => sentence.trim())
        .where((sentence) => sentence.isNotEmpty)
        .toList();

    final trimmedMeaning = meaning.trim();
    final trimmedMemoryHint = memoryHint.trim();
    final cleanedCustomTags = WordCard.normalizeCustomTags(customTags);

    final now = DateTime.now();
    final schedule = ReviewScheduleService.defaultSchedule;
    final imagePath = imageFile == null
        ? null
        : await _imageStorage.saveImage(imageFile);

    final card = WordCard(
      id: _uuid.v4(),
      word: trimmedWord,
      meaning: trimmedMeaning,
      memoryHint: trimmedMemoryHint,
      partsOfSpeech: normalizedParts,
      sentences: cleanedSentences,
      origin: origin,
      imageCleared: false,
      imagePath: imagePath,
      imageBytes: null,
      createdAt: now,
      updatedAt: now,
      reviewSchedule: schedule,
      nextReviewIndex: 0,
      nextReviewDate: _scheduleService.initialNextDate(now),
      history: [],
      isDeleted: false,
      customTags: cleanedCustomTags,
    );

    await _repository.add(card);
    _words.add(card);
    notifyListeners();
    if (canSync) {
      unawaited(syncNow());
    }
  }

  Future<WordContributionImportResult> importSharedWordsFromJson(
    String jsonText,
  ) async {
    final existingWords = _words
        .map(
          (card) => WordContributionImportService.normalizeWordKey(card.word),
        )
        .where((word) => word.isNotEmpty)
        .toSet();
    final result = _wordContributionImportService.parseJson(
      jsonText: jsonText,
      existingWords: existingWords,
    );

    if (result.importedWords.isEmpty) {
      return result;
    }

    for (final card in result.importedWords) {
      await _repository.add(card);
    }

    _words.addAll(result.importedWords);
    notifyListeners();
    if (canSync) {
      unawaited(syncNow());
    }
    return result;
  }

  Future<void> updateWord({
    required WordCard card,
    required String word,
    required String meaning,
    required List<String> sentences,
    List<PartOfSpeech> partsOfSpeech = const [],
    @Deprecated('Use partsOfSpeech') PartOfSpeech? partOfSpeech,
    String memoryHint = '',
    List<String> customTags = const [],
    File? imageFile,
    bool removeImage = false,
  }) async {
    return _serializeWordMutation(() async {
      card = _requireCurrentWord(card.id);
      final normalizedParts = WordCard.normalizePartsOfSpeech(
        partsOfSpeech.isNotEmpty
            ? partsOfSpeech
            : (partOfSpeech != null ? [partOfSpeech] : const <PartOfSpeech>[]),
      );
      final trimmedWord = word.trim();
      if (trimmedWord.isEmpty) {
        throw ArgumentError('word cannot be empty');
      }

      final cleanedSentences = sentences
          .map((sentence) => sentence.trim())
          .where((sentence) => sentence.isNotEmpty)
          .toList();

      final trimmedMeaning = meaning.trim();
      final trimmedMemoryHint = memoryHint.trim();
      final cleanedCustomTags = WordCard.normalizeCustomTags(customTags);

      var legacyPath = card.imagePath;
      var imageCleared = card.imageCleared;

      if (removeImage) {
        if (legacyPath != null) {
          await _imageStorage.deleteImage(legacyPath);
        }
        legacyPath = null;
        imageCleared = true;
      }

      if (imageFile != null) {
        final newPath = await _imageStorage.saveImage(imageFile);
        if (legacyPath != null) {
          await _imageStorage.deleteImage(legacyPath);
        }
        legacyPath = newPath;
        imageCleared = false;
      } else if (!removeImage &&
          legacyPath == null &&
          card.imageBytes != null &&
          card.imageBytes!.isNotEmpty) {
        legacyPath = await _imageStorage.saveBytes(card.imageBytes!);
        imageCleared = false;
      }

      final updated = card.copyWith(
        word: trimmedWord,
        meaning: trimmedMeaning,
        memoryHint: trimmedMemoryHint,
        partsOfSpeech: normalizedParts,
        sentences: cleanedSentences,
        customTags: cleanedCustomTags,
        imageCleared: imageCleared,
        pictureReference: removeImage || imageFile != null
            ? null
            : card.pictureReference,
        retainCloudImage:
            !removeImage && imageFile == null && card.retainCloudImage,
        imagePath: legacyPath,
        imageBytes: null,
        updatedAt: DateTime.now(),
      );

      await _repository.update(updated);

      final index = _words.indexWhere((item) => item.id == card.id);
      if (index != -1) {
        _words[index] = updated;
      }

      notifyListeners();
      if (canSync) {
        unawaited(syncNow());
      }
    });
  }

  /// Applies only selected text fields to the latest card, retaining its progress.
  Future<bool> applyWordBankRefresh({
    required WordBankComparison comparison,
    String? meaning,
    List<String>? sentences,
    List<PartOfSpeech>? partsOfSpeech,
  }) {
    final selectedSentences = sentences == null
        ? null
        : WordBankRefreshService.cleanSentences(sentences);
    final selectedParts = partsOfSpeech == null
        ? null
        : WordCard.normalizePartsOfSpeech(partsOfSpeech);
    return _serializeWordMutation(() async {
      if (_isSyncing || _isRestoring || _isBackingUp || _isLoading) {
        throw StateError('正在載入、同步或還原單字，請完成後再套用');
      }
      final current = _requireCurrentWord(comparison.card.id);
      final entry = comparison.entry;
      if (comparison.status != WordBankMatchStatus.matched ||
          entry == null ||
          current.origin != WordOrigin.builtinWordBank ||
          WordBankRefreshService.wordKey(entry.word) !=
              WordBankRefreshService.wordKey(current.word)) {
        throw StateError('找不到唯一對應的內建字庫內容');
      }
      if (!comparison.matchesContent(current)) {
        throw StateError('這張卡片的內容已變更，請重新比對');
      }
      final nextMeaning = meaning?.trim() ?? current.meaning;
      final nextSentences = selectedSentences ?? current.sentences;
      final nextParts = selectedParts ?? current.partsOfSpeech;
      if (meaning != null && nextMeaning.isEmpty) {
        throw ArgumentError('中文意思不能為空');
      }
      if (sentences != null && nextSentences.isEmpty) {
        throw ArgumentError('請至少保留一句例句');
      }
      if (nextMeaning == current.meaning &&
          listEquals(nextSentences, current.sentences) &&
          listEquals(nextParts, current.partsOfSpeech)) {
        return false;
      }
      _isRefreshingWordBank = true;
      notifyListeners();
      try {
        final updated = current.copyWith(
          meaning: nextMeaning,
          sentences: nextSentences,
          partsOfSpeech: nextParts,
          updatedAt: DateTime.now(),
        );
        await _repository.update(updated);
        _words[_words.indexWhere((card) => card.id == current.id)] = updated;
        notifyListeners();
        if (canSync) _syncQueued = true;
        return true;
      } finally {
        _isRefreshingWordBank = false;
        notifyListeners();
      }
    });
  }

  Future<void> appendGeneratedSentences(
    WordCard expected,
    List<String> sentences,
  ) {
    return _serializeWordMutation(() async {
      final current = _requireCurrentWord(expected.id);
      if (current.word != expected.word ||
          current.meaning != expected.meaning ||
          !listEquals(current.partsOfSpeech, expected.partsOfSpeech)) {
        throw StateError('單字詞義已變更，請重新生成例句');
      }
      final combined = {
        ...current.sentences,
        ...sentences.map((s) => s.trim()).where((s) => s.isNotEmpty),
      }.toList();
      final updated = current.copyWith(
        sentences: combined,
        updatedAt: DateTime.now(),
      );
      await _repository.update(updated);
      _words[_words.indexWhere((item) => item.id == current.id)] = updated;
      notifyListeners();
      if (canSync) unawaited(syncNow());
    });
  }

  Future<T> _serializeWordMutation<T>(Future<T> Function() action) async {
    _pendingWordMutations++;
    final previous = _wordMutationQueue;
    final completion = Completer<void>();
    _wordMutationQueue = completion.future;
    await previous;
    try {
      return await action();
    } finally {
      _pendingWordMutations--;
      completion.complete();
      if (_pendingWordMutations == 0 && _syncQueued && canSync && !_isSyncing) {
        _syncQueued = false;
        unawaited(syncNow());
      }
    }
  }

  WordCard _requireCurrentWord(String id) {
    final card = findById(id);
    if (card == null || card.isDeleted) {
      throw StateError('單字已刪除，無法套用或儲存');
    }
    return card;
  }

  // Limit background traffic after restore. Other cards load when opened.
  Future<void> _prefetchDuePictures() async {
    if (_onlinePictures == null || _prefetching || _disposed) return;
    _prefetching = true;
    try {
      final pending = reviewQueueFor(DateTime.now())
          .where(
            (card) =>
                card.pictureReference != null &&
                card.imagePath == null &&
                card.imageBytes == null,
          )
          .take(5);
      for (final card in pending) {
        if (_disposed) break;
        await refreshCatalogPicture(card);
      }
    } finally {
      _prefetching = false;
    }
  }

  Future<void> refreshCatalogPicture(WordCard card) {
    final service = _onlinePictures;
    final reference = card.pictureReference;
    if (service == null || card.imageCleared || card.isDeleted || _disposed) {
      return Future.value();
    }
    return _pictureRequests.putIfAbsent(card.id, () async {
      try {
        if (reference == null) {
          await _verifyLegacyPicture(service, card);
          return;
        }
        final cached =
            card.imageBytes?.isNotEmpty == true ||
            (card.imagePath != null && await File(card.imagePath!).exists());
        final picture = await service.refresh(reference, cached: cached);
        if (picture == null || picture.reference == null || _disposed) return;
        await updateWordImage(
          card.id,
          picture.bytes,
          expectedCard: card,
          pictureReference: picture.reference,
        );
      } catch (error) {
        // Offline, stale snapshot or a failed write: retain the last good file.
        debugPrint('Catalog picture refresh skipped: ${error.runtimeType}');
      } finally {
        _pictureRequests.remove(card.id);
      }
    });
  }

  Future<void> _verifyLegacyPicture(
    OnlinePictureService service,
    WordCard card,
  ) async {
    final file = card.imagePath;
    if (file == null || card.imageBytes != null) return;
    final verified = await service.verifyLegacySource(
      card.word,
      path.basename(file),
    );
    if (verified == null || verified.reference == null || _disposed) {
      return;
    }
    final local = File(file);
    if (await local.length() != verified.bytes.length ||
        !listEquals(await local.readAsBytes(), verified.bytes)) {
      return;
    }
    if (_imageStorage.catalogCache != null) {
      if (_disposed) return;
      await updateWordImage(
        card.id,
        verified.bytes,
        expectedCard: card,
        pictureReference: verified.reference,
        retainCloudImage: true,
      );
      return;
    }
    // Keep the original path, timestamp and cloud asset. Only attach
    // provenance if the same card still owns this exact file.
    if (_disposed || _isSyncing || _isRestoring) return;
    await _serializeWordMutation(() async {
      final current = findById(card.id);
      if (current == null ||
          current.isDeleted ||
          current.imageCleared ||
          current.imagePath != file ||
          current.word != card.word ||
          current.pictureReference != null ||
          _isRestoring ||
          _disposed) {
        return;
      }
      final updated = current.copyWith(
        pictureReference: verified.reference,
        retainCloudImage: true,
      );
      await _repository.update(updated);
      final index = _words.indexWhere((word) => word.id == card.id);
      if (index >= 0) _words[index] = updated;
    });
  }

  /// Commit only the image, retaining the latest text and review state.
  Future<void> updateWordImage(
    String id,
    List<int> bytes, {
    WordCard? expectedCard,
    PictureReference? pictureReference,
    bool retainCloudImage = false,
    bool allowImageReplacement = false,
  }) async {
    // Adding a word starts sync immediately. Wait outside the mutation queue
    // so a slow network does not block unrelated local edits.
    while (_activeSync != null) {
      await _activeSync!.future;
    }
    return _serializeWordMutation(() async {
      if (_isRestoring) {
        throw StateError('正在還原單字，請完成後再套用圖片');
      }
      _isUpdatingWordImage = true;
      try {
        if (bytes.isEmpty) {
          throw ArgumentError('圖片內容為空');
        }
        void checkSnapshot(WordCard current) {
          final expected = expectedCard;
          if (expected == null) return;
          if (current.word != expected.word ||
              current.meaning != expected.meaning ||
              current.memoryHint != expected.memoryHint ||
              !listEquals(current.partsOfSpeech, expected.partsOfSpeech) ||
              !listEquals(current.sentences, expected.sentences)) {
            throw StateError('單字內容已變更，請重新生成圖片');
          }
          if (!allowImageReplacement &&
              (current.pictureReference != expected.pictureReference ||
                  current.imagePath != expected.imagePath ||
                  current.imageCleared != expected.imageCleared ||
                  !listEquals(current.imageBytes, expected.imageBytes))) {
            throw StateError('單字圖片已變更，請確認後再替換');
          }
        }

        checkSnapshot(_requireCurrentWord(id));
        final newPath = pictureReference == null
            ? await _imageStorage.saveBytes(bytes, extension: '.png')
            : await _imageStorage.saveCatalogBytes(bytes);
        WordCard current;
        WordCard updated;
        final bool cacheOnly;
        try {
          current = _requireCurrentWord(id);
          checkSnapshot(current);
          cacheOnly =
              retainCloudImage ||
              (pictureReference != null &&
                  current.pictureReference == pictureReference);
          updated = current.copyWith(
            pictureReference: pictureReference,
            retainCloudImage:
                retainCloudImage ||
                (current.retainCloudImage &&
                    pictureReference == current.pictureReference),
            imagePath: newPath,
            imageBytes: null,
            imageCleared: false,
            // Rebuilding a local cache is not an edit to the cloud record.
            updatedAt: cacheOnly ? current.updatedAt : DateTime.now(),
          );
          await _repository.update(updated);
        } catch (_) {
          try {
            await _imageStorage.deleteImage(newPath);
          } catch (_) {
            // The original image and repository remain authoritative.
          }
          rethrow;
        }
        final index = _words.indexWhere((item) => item.id == id);
        if (index != -1) _words[index] = updated;
        notifyListeners();
        if (canSync && !cacheOnly) _syncQueued = true;
        final previousPath = current.imagePath;
        if (previousPath != null && previousPath != newPath) {
          try {
            await _imageStorage.deleteImage(previousPath);
          } catch (_) {
            // A cleanup failure must not report a committed image as unsaved.
          }
        }
      } finally {
        _isUpdatingWordImage = false;
      }
    });
  }

  Future<int> removeCustomTag(String tag) async {
    return _serializeWordMutation(() async {
      final targetTag = tag.trim();
      if (targetTag.isEmpty) {
        return 0;
      }

      final now = DateTime.now();
      final affectedCards = _words
          .where((card) => card.customTags.contains(targetTag))
          .toList(growable: false);

      if (affectedCards.isEmpty) {
        return 0;
      }

      for (final card in affectedCards) {
        final updated = card.copyWith(
          customTags: card.customTags
              .where((item) => item != targetTag)
              .toList(growable: false),
          updatedAt: now,
        );
        await _repository.update(updated);

        final index = _words.indexWhere((item) => item.id == card.id);
        if (index != -1) {
          _words[index] = updated;
        }
      }

      notifyListeners();
      if (canSync) {
        unawaited(syncNow());
      }

      return affectedCards.length;
    });
  }

  Future<void> markReviewed(
    WordCard card, {
    ReviewRating rating = ReviewRating.good,
  }) async {
    return _serializeWordMutation(() async {
      card = _requireCurrentWord(card.id);
      final now = DateTime.now();
      final updated = _scheduleService
          .recordReview(card, rating, now)
          .copyWith(updatedAt: now);
      await _repository.update(updated);

      final index = _words.indexWhere((item) => item.id == card.id);
      if (index != -1) {
        _words[index] = updated;
      }

      notifyListeners();
      if (canSync) {
        unawaited(syncNow());
      }
    });
  }

  Future<void> markMastered(WordCard card) async {
    return _serializeWordMutation(() async {
      card = _requireCurrentWord(card.id);
      final updated = _scheduleService
          .markMastered(card, DateTime.now())
          .copyWith(updatedAt: DateTime.now());
      await _repository.update(updated);

      final index = _words.indexWhere((item) => item.id == card.id);
      if (index != -1) {
        _words[index] = updated;
      }

      notifyListeners();
      if (canSync) {
        unawaited(syncNow());
      }
    });
  }

  Future<void> resumeReview(WordCard card) async {
    return _serializeWordMutation(() async {
      card = _requireCurrentWord(card.id);
      final updated = _scheduleService
          .resumeReview(card)
          .copyWith(updatedAt: DateTime.now());
      await _repository.update(updated);

      final index = _words.indexWhere((item) => item.id == card.id);
      if (index != -1) {
        _words[index] = updated;
      }

      notifyListeners();
      if (canSync) {
        unawaited(syncNow());
      }
    });
  }

  Future<void> restartReviewCycle(WordCard card) async {
    return _serializeWordMutation(() async {
      card = _requireCurrentWord(card.id);
      final now = DateTime.now();
      final updated = _scheduleService
          .restartReviewCycle(card, now)
          .copyWith(updatedAt: now);
      await _repository.update(updated);

      final index = _words.indexWhere((item) => item.id == card.id);
      if (index != -1) {
        _words[index] = updated;
      }

      notifyListeners();
      if (canSync) {
        unawaited(syncNow());
      }
    });
  }

  Future<void> deleteWord(WordCard card) async {
    return _serializeWordMutation(() async {
      card = _requireCurrentWord(card.id);
      final updated = card.copyWith(isDeleted: true, updatedAt: DateTime.now());
      await _repository.update(updated);
      _words.removeWhere((item) => item.id == card.id);
      notifyListeners();
      if (canSync) {
        unawaited(syncNow());
      }
    });
  }
}
