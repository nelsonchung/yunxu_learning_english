import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../data/storage/learning_image_store.dart';
import '../../data/storage/word_extension_cache.dart';
import '../../domain/models/learning_image.dart';
import '../../domain/models/ai_provider.dart';
import '../../domain/models/word_card.dart';
import '../../domain/models/word_extension.dart';
import '../../domain/models/sentence_level.dart';
import '../../domain/services/learning_image_service.dart';
import '../../domain/services/chatgpt_connection.dart';
import 'package:flutter/services.dart';

class LearningImageNotifier extends ChangeNotifier {
  LearningImageNotifier({
    required LearningImageService service,
    required LearningImageStore store,
    required LearningImageCredentials credentials,
    LearningImageCredentials? claudeCredentials,
    ChatGptConnection? chatGptConnection,
    WordExtensionCache? wordExtensionCache,
  }) : _service = service,
       _store = store,
       _credentials = credentials,
       _chatGptConnection = chatGptConnection,
       _wordExtensionCache =
           wordExtensionCache ??
           (store is HiveLearningImageStore
               ? HiveWordExtensionCache()
               : MemoryWordExtensionCache()),
       _claudeCredentials =
           claudeCredentials ??
           SecureLearningImageCredentials(provider: AiProvider.claude);
  final LearningImageService _service;
  final LearningImageStore _store;
  final LearningImageCredentials _credentials;
  final LearningImageCredentials _claudeCredentials;
  final ChatGptConnection? _chatGptConnection;
  final WordExtensionCache _wordExtensionCache;
  final Map<String, AiWordExtension> _extensionMemoryCache = {};
  bool chatGptSupported = false;
  String? chatGptAccount;
  String? chatGptError;
  AiProvider provider = AiProvider.openai;
  LearningImageCredentials get _selectedCredentials =>
      provider == AiProvider.openai ? _credentials : _claudeCredentials;
  bool hasOpenAiKey = false;
  bool get canGenerateImage => hasKey && hasOpenAiKey;
  LearningImageMode mode = LearningImageMode.precise;
  LearningImageStage stage = LearningImageStage.idle;
  String? error;
  WordCard? sourceWord;
  LearningImageContent? content;
  Uint8List? imageBytes;
  bool hasKey = false;
  bool _active = false,
      _draining = false,
      _cancelled = false,
      _disposed = false;
  final List<LearningImageAttempt> _attempts = [];
  final Set<String> _currentIds = {};
  int _sequence = 0;
  String? _generatedModel;
  String? _generationId, _runningAttemptId;
  bool historyReady = false;
  String? historyError;
  bool isApplying = false;
  bool _settingsBusy = false;
  bool get isBusy => _active || _draining || isApplying || _settingsBusy;
  bool beginApply() {
    if (isBusy ||
        stage != LearningImageStage.ready ||
        imageBytes == null ||
        sourceWord == null) {
      return false;
    }
    isApplying = true;
    _notify();
    return true;
  }

  void endApply() {
    isApplying = false;
    _notify();
  }

  List<LearningImageSource> get sources => content?.sources ?? const [];
  List<LearningImageAttempt> get attempts => List.unmodifiable(_attempts);
  double get knownCostUsd => _attempts.fold(0, (sum, a) => sum + a.cost.usd);
  bool get hasUnknownCost => _attempts.any((a) => a.cost.unknown);
  double get currentCostUsd => _attempts
      .where((a) => _currentIds.contains(a.id))
      .fold(0, (sum, a) => sum + a.cost.usd);
  bool get currentHasUnknownCost => _attempts
      .where((a) => _currentIds.contains(a.id))
      .any((a) => a.cost.unknown);
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void>? _initialization;
  Future<void> initialize() => _initialization ??= _initialize();
  Future<void> _initialize() async {
    await refreshHistory();
    final connection = _chatGptConnection;
    if (connection != null) {
      try {
        chatGptSupported = await connection.isSupported();
        if (chatGptSupported) {
          chatGptAccount = await connection.connectedAccount();
        }
      } catch (_) {
        chatGptError = '無法讀取 ChatGPT 連線。';
      }
    }
    try {
      mode = await _store.loadMode();
      provider = await _store.loadProvider();
      hasOpenAiKey = (await _credentials.load())?.trim().isNotEmpty ?? false;
      hasKey = provider == AiProvider.openai
          ? hasOpenAiKey
          : (await _claudeCredentials.load())?.trim().isNotEmpty ?? false;
    } catch (_) {
      error = '無法讀取 AI 設定，請檢查裝置安全儲存。';
    }
    _notify();
  }

  Future<void> refreshHistory() async {
    try {
      final loaded = await _store.attempts();
      final merged = {for (final attempt in loaded) attempt.id: attempt};
      for (final attempt in _attempts) {
        // In-memory records may be ahead of an in-flight persistence write.
        merged[attempt.id] = attempt;
      }
      _attempts
        ..clear()
        ..addAll(merged.values);
      historyError = null;
    } catch (_) {
      historyError = '無法讀取 AI 費用紀錄，請稍後再試。';
    } finally {
      historyReady = true;
      _notify();
    }
  }

  Future<void> _changeSettings(Future<void> Function() action) async {
    await initialize();
    if (isBusy || _disposed) return;
    _settingsBusy = true;
    _notify();
    try {
      await action();
    } finally {
      _settingsBusy = false;
      _notify();
    }
  }

  Future<void> saveApiKey(String key) => _changeSettings(() async {
    if (key.trim().isEmpty) throw const LearningImageException('請輸入 API Key。');
    await _selectedCredentials.save(key);
    hasKey = true;
    if (provider == AiProvider.openai) hasOpenAiKey = true;
  });

  Future<void> deleteApiKey() => _changeSettings(() async {
    await _selectedCredentials.delete();
    hasKey = false;
    if (provider == AiProvider.openai) hasOpenAiKey = false;
  });

  Future<void> setProvider(AiProvider value) => _changeSettings(() async {
    if (provider == value) return;
    final credentials = value == AiProvider.openai
        ? _credentials
        : _claudeCredentials;
    final configured = (await credentials.load())?.trim().isNotEmpty ?? false;
    await _store.saveProvider(value);
    provider = value;
    hasKey = configured;
    if (value == AiProvider.openai) hasOpenAiKey = configured;
  });

  Future<void> setMode(LearningImageMode value) => _changeSettings(() async {
    await _store.saveMode(value);
    mode = value;
  });

  Future<void> _run(
    Future<void> Function(String key) action, {
    bool updateStage = true,
  }) async {
    if (isBusy || _disposed) return;
    _active = true;
    _cancelled = false;
    error = null;
    _notify();
    try {
      await initialize();
      final key = await _selectedCredentials.load();
      if (key == null || key.trim().isEmpty) {
        throw LearningImageException('請先設定 ${provider.label} API Key。');
      }
      if (_cancelled) return;
      await action(key);
    } on TimeoutException {
      if (!_cancelled) {
        await _finishAttempt('timedOut');
        error = '請求逾時，費用可能仍已產生。請手動重試。';
        if (updateStage) stage = LearningImageStage.failed;
        _cancelled = true;
      }
    } on LearningImageException catch (e) {
      if (!_cancelled) {
        await _finishAttempt('failed');
        error = e.message;
        if (updateStage) stage = LearningImageStage.failed;
      }
    } catch (_) {
      if (!_cancelled) {
        await _finishAttempt('failed');
        error = '無法完成生成，請檢查網路與本機儲存後手動重試。費用可能已產生。';
        if (updateStage) stage = LearningImageStage.failed;
      }
    } finally {
      _runningAttemptId = null;
      _active = false;
      _notify();
    }
  }

  Future<T> _phase<T>(Future<T> response) {
    _draining = true;
    return response
        .whenComplete(() {
          _draining = false;
          _notify();
        })
        .timeout(_service.timeout);
  }

  Future<LearningImageUsageCallback> _beginAttempt(
    String model, {
    WordCard? word,
  }) async {
    final attempt = LearningImageAttempt(
      id: '${DateTime.now().microsecondsSinceEpoch}-${_sequence++}',
      model: model,
      createdAt: DateTime.now(),
      wordId: (word ?? sourceWord)?.id,
      word: (word ?? sourceWord)?.word,
      generationId: word == null ? _generationId : null,
      outcome: 'inProgress',
    );
    await _store.putAttempt(
      attempt,
    ); // Durably account for unknown charges before paid dispatch.
    final existing = _attempts.indexWhere((a) => a.id == attempt.id);
    if (existing < 0) {
      _attempts.add(attempt);
    } else {
      _attempts[existing] = attempt;
    }
    _runningAttemptId = attempt.id;
    if (word == null) _currentIds.add(attempt.id);
    _notify();
    return (requestId, usage, searches) async {
      final latest = _attempts.firstWhere((a) => a.id == attempt.id);
      final completed = LearningImageAttempt(
        id: attempt.id,
        model: model,
        createdAt: attempt.createdAt,
        wordId: attempt.wordId,
        word: attempt.word,
        generationId: attempt.generationId,
        outcome: latest.outcome,
        requestId: requestId,
        usage: usage,
        searches: searches,
        status: usage == null ? 'unknown' : 'completed',
      );
      final index = _attempts.indexWhere((a) => a.id == attempt.id);
      if (index >= 0) _attempts[index] = completed;
      await _store.putAttempt(completed);
      // Cancellation during persistence must win over the earlier snapshot.
      final current = _attempts.firstWhere((a) => a.id == attempt.id);
      if (!identical(current, completed)) await _store.putAttempt(current);
      _notify();
    };
  }

  Future<void> _finishAttempt(String outcome) async {
    final index = _attempts.indexWhere((a) => a.id == _runningAttemptId);
    if (index < 0 || _attempts[index].outcome != 'inProgress') return;
    final updated = _attempts[index].withOutcome(outcome);
    _attempts[index] = updated;
    try {
      await _store.putAttempt(updated);
    } catch (_) {
      historyError = '無法保存 AI 費用紀錄的結果。';
    }
    _notify();
  }

  Future<void> _markNotSent() async {
    final pending = _attempts.firstWhere((a) => a.id == _runningAttemptId);
    final skipped = LearningImageAttempt(
      id: pending.id,
      model: pending.model,
      createdAt: pending.createdAt,
      wordId: pending.wordId,
      word: pending.word,
      generationId: pending.generationId,
      outcome: 'notSent',
      status: 'not_sent',
      rateDate: pending.rateDate,
      savedCost: const LearningImageCost(usd: 0, unknown: false),
    );
    final index = _attempts.indexWhere((a) => a.id == pending.id);
    _attempts[index] = skipped;
    await _store.putAttempt(skipped);
    _notify();
  }

  Future<void> connectChatGpt() async {
    final connection = _chatGptConnection;
    if (!chatGptSupported || connection == null || isBusy) return;
    await _changeSettings(() async {
      chatGptError = null;
      try {
        chatGptAccount = await connection.connect();
      } on ChatGptConnectionException catch (error) {
        chatGptError = error.message;
      } on PlatformException catch (error) {
        if (error.code != 'cancelled') {
          chatGptError = '無法完成 ChatGPT 登入。';
        }
      } catch (_) {
        chatGptError = '無法完成 ChatGPT 登入，請再試一次。';
      }
    });
  }

  Future<void> disconnectChatGpt() async {
    final connection = _chatGptConnection;
    if (connection == null || isBusy) return;
    await _changeSettings(() async {
      chatGptError = null;
      try {
        await connection.disconnect();
        chatGptAccount = null;
      } catch (_) {
        chatGptAccount = await connection.connectedAccount();
        chatGptError = chatGptAccount == null
            ? '已在此裝置登出。請到 ChatGPT 設定確認授權狀態。'
            : '無法清除此裝置上的 ChatGPT 連線。';
      }
    });
  }

  Future<List<String>?> _generateChatGptSentences(
    ChatGptConnection connection,
    WordCard word,
    SentenceLevel level,
  ) async {
    _active = true;
    _cancelled = false;
    error = null;
    _notify();
    try {
      final credentials = await connection.sentenceCredentials();
      if (_cancelled) return null;
      final sentences = await _phase(
        _service.generateChatGptSentences(
          word,
          level,
          accessToken: credentials.accessToken,
          model: credentials.model,
        ),
      );
      return !_cancelled && connection.isCurrent(credentials.sessionVersion)
          ? sentences
          : null;
    } on ChatGptConnectionException catch (failure) {
      if (!_cancelled) error = failure.message;
    } on LearningImageException catch (failure) {
      if (!_cancelled) error = failure.message;
    } catch (_) {
      if (!_cancelled) error = '無法透過 ChatGPT 生成例句，請稍後重試。';
    } finally {
      _active = false;
      _notify();
    }
    return null;
  }

  Future<List<String>?> generateSentences(
    WordCard word,
    SentenceLevel level,
  ) async {
    if (isBusy) return null;
    await initialize();
    if (isBusy || _disposed) return null;
    final connection = _chatGptConnection;
    if (connection != null && chatGptAccount != null) {
      return _generateChatGptSentences(connection, word, level);
    }
    List<String>? sentences;
    await _run((key) async {
      final record = await _beginAttempt(provider.textModel, word: word);
      if (_cancelled) {
        await _markNotSent();
        return;
      }
      final result = await _phase(
        _service.generateSentences(
          word,
          level,
          key,
          record,
          provider: provider,
        ),
      );
      if (_cancelled) return;
      await _finishAttempt('succeeded');
      if (!_cancelled) sentences = result;
    }, updateStage: false);
    return sentences;
  }

  Future<AiWordExtension?> cachedWordExtension(String wordId) async {
    final cached = _extensionMemoryCache[wordId];
    if (cached != null) return cached;
    try {
      final loaded = await _wordExtensionCache.load(wordId);
      if (loaded != null) _extensionMemoryCache[wordId] = loaded;
      return loaded;
    } catch (_) {
      return null;
    }
  }

  Future<AiWordExtension?> _generateChatGptWordExtension(
    ChatGptConnection connection,
    WordCard word,
  ) async {
    _active = true;
    _cancelled = false;
    error = null;
    _notify();
    try {
      final credentials = await connection.sentenceCredentials();
      if (_cancelled) return null;
      final extension = await _phase(
        _service.generateChatGptWordExtension(
          word,
          accessToken: credentials.accessToken,
          model: credentials.model,
        ),
      );
      if (_cancelled || !connection.isCurrent(credentials.sessionVersion)) {
        return null;
      }
      _extensionMemoryCache[word.id] = extension;
      try {
        await _wordExtensionCache.save(word.id, extension);
      } catch (_) {}
      return extension;
    } on ChatGptConnectionException catch (failure) {
      if (!_cancelled) error = failure.message;
    } on LearningImageException catch (failure) {
      if (!_cancelled) error = failure.message;
    } catch (_) {
      if (!_cancelled) error = '無法透過 ChatGPT 生成延伸學習，請稍後重試。';
    } finally {
      _active = false;
      _notify();
    }
    return null;
  }

  Future<AiWordExtension?> generateWordExtension(WordCard word) async {
    if (isBusy) return null;
    await initialize();
    if (isBusy || _disposed) return null;
    final connection = _chatGptConnection;
    if (connection != null && chatGptAccount != null) {
      return _generateChatGptWordExtension(connection, word);
    }
    AiWordExtension? extension;
    await _run((key) async {
      final record = await _beginAttempt(AiProvider.openai.textModel, word: word);
      if (_cancelled) {
        await _markNotSent();
        return;
      }
      final result = await _phase(
        _service.generateWordExtension(
          word,
          key,
          record,
          provider: AiProvider.openai,
        ),
      );
      if (_cancelled) return;
      await _finishAttempt('succeeded');
      if (!_cancelled) {
        extension = result;
        _extensionMemoryCache[word.id] = result;
        try {
          await _wordExtensionCache.save(word.id, result);
        } catch (_) {}
      }
    }, updateStage: false);
    return extension;
  }

  Future<void> start(WordCard word) async {
    if (isBusy) return;
    _generationId = '${DateTime.now().microsecondsSinceEpoch}-${_sequence++}';
    sourceWord = word;
    content = null;
    imageBytes = null;
    _currentIds.clear();
    await _run((key) async {
      await _imageKey();
      stage = LearningImageStage.researching;
      _notify();
      final record = await _beginAttempt(provider.textModel);
      if (_cancelled) {
        await _markNotSent();
        return;
      }
      final researched = await _phase(
        _service.research(word, key, record, provider: provider),
      );
      if (_cancelled) return;
      await _finishAttempt('succeeded');
      if (_cancelled) return;
      content = researched;
      if (researched.conflict.isNotEmpty) {
        stage = LearningImageStage.conflict;
        _notify();
        return;
      }
      await _generate(key);
    });
  }

  Future<void> resolveConflict({required bool useExisting}) async {
    if (isBusy || content == null || sourceWord == null) return;
    if (useExisting) {
      final word = sourceWord!;
      content = LearningImageContent(
        word: word.word,
        meaning: word.meaning,
        partsOfSpeech: word.partsOfSpeechLabel,
        sentences: word.sentences.take(3).toList(),
        memoryHint: word.memoryHint,
        diagram: '以情境插圖呈現使用者提供的詞義。',
        sources: content!.sources,
      );
    }
    await _run(_generate);
  }

  Future<void> regenerate() async {
    if (isBusy || content == null) return;
    imageBytes = null;
    await _run(_generate);
  }

  Future<void> _generate(String key) async {
    if (_cancelled || content == null) return;
    final imageKey = await _imageKey();
    if (_cancelled) return;
    stage = LearningImageStage.generating;
    _notify();
    final selectedMode = mode;
    final record = await _beginAttempt(selectedMode.model);
    if (_cancelled) {
      await _markNotSent();
      return;
    }
    final bytes = await _phase(
      _service.generate(content!, selectedMode, imageKey, record),
    );
    if (_cancelled) return;
    await _finishAttempt('succeeded');
    if (_cancelled) return;
    _generatedModel = selectedMode.model;
    imageBytes = bytes;
    stage = LearningImageStage.ready;
    _notify();
  }

  Future<String> _imageKey() async {
    final key = await _credentials.load();
    if (key == null || key.trim().isEmpty) {
      throw const LearningImageException('圖片生成需要 OpenAI API Key，請先至設定填入。');
    }
    return key;
  }

  void cancel() {
    if (isApplying) return;
    _cancelled = true;
    unawaited(_finishAttempt('cancelled'));
    imageBytes = null;
    stage = LearningImageStage.cancelled;
    error = '已取消；已送出的請求仍可能計費。等待請求結束後才能再次生成。';
    _notify();
  }

  void discard() {
    if (isApplying) return;
    if (_active) {
      cancel();
      return;
    }
    imageBytes = null;
    content = null;
    sourceWord = null;
    stage = LearningImageStage.idle;
    error = null;
    _notify();
  }

  Future<void> saveMetadata({
    required String wordId,
    required String imageIdentity,
  }) async {
    if (content == null || imageBytes == null) return;
    await _store.putMetadata(
      LearningImageMetadata(
        wordId: wordId,
        imageIdentity: imageIdentity,
        content: content!,
        model: _generatedModel ?? mode.model,
        createdAt: DateTime.now(),
      ),
    );
  }

  Future<LearningImageMetadata?> metadataFor(String wordId) =>
      _store.metadataFor(wordId);
  @override
  void dispose() {
    _disposed = true;
    _chatGptConnection?.dispose();
    _cancelled = true;
    _service.dispose();
    super.dispose();
  }
}
