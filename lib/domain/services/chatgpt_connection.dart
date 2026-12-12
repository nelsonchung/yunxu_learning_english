import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

class ChatGptConnectionException implements Exception {
  const ChatGptConnectionException(this.message);

  final String message;
}

class ChatGptConnection {
  ChatGptConnection({
    this.agentNameHint = 'YunxuLearn',
    http.Client? client,
    MethodChannel? channel,
    FlutterSecureStorage? storage,
  }) : _client = client ?? http.Client(),
       _channel = channel ?? const MethodChannel('chatgpt_oauth'),
       _storage =
           storage ??
           const FlutterSecureStorage(
             iOptions: IOSOptions(
               accessibility: KeychainAccessibility.first_unlock_this_device,
               synchronizable: false,
             ),
           );

  static const _host = 'auth.openai.com';
  static const _resource = 'https://api.openai.com/v1';
  static const _planScope = 'chatgpt.tokens.use.direct';
  static const _dynamicClientId = 'dynamic_agent_client';
  static const _callbackPath = '/auth/callback';
  static const _storageKey = 'chatgpt_oauth_dynamic_session';
  static const _hostIdKey = 'chatgpt_oauth_host_id';
  static const _timeout = Duration(seconds: 20);
  static const _authorizeTimeout = Duration(minutes: 5);

  final String agentNameHint;
  final http.Client _client;
  final MethodChannel _channel;
  final FlutterSecureStorage _storage;
  final Random _random = Random.secure();
  Future<Map<String, dynamic>>? _refresh;
  int _sessionVersion = 0;

  Future<bool> isSupported() async =>
      await _channel.invokeMethod<bool>('isSupported') ?? false;

  Future<String?> connectedAccount() async =>
      (await _load())?['account'] as String?;

  Future<String> connect() async {
    final state = _randomValue();
    final nonce = _randomValue();
    final hostId = await _loadOrCreateHostId();
    final proof = await _channel.invokeMapMethod<String, String>(
      'createProofKey',
    );
    if (proof == null) {
      throw const ChatGptConnectionException('無法初始化 ChatGPT 登入。');
    }

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      path: _callbackPath,
    );

    final authorization = Uri.https(_host, '/api/accounts/authorize', {
      'client_id': _dynamicClientId,
      'agent_name_hint': agentNameHint,
      'ext_agent_host_id': hostId,
      'redirect_uri': redirectUri.toString(),
      'response_type': 'code',
      'scope':
          'openid profile email offline_access resource.invoke $_planScope',
      'resource': _resource,
      'state': state,
      'nonce': nonce,
      'code_challenge': proof['challenge'],
      'code_challenge_method': 'S256',
    });

    final callback = await _authorizeViaLoopback(server, authorization);
    final parameters = callback.queryParametersAll;
    if (callback.path != _callbackPath ||
        callback.hasFragment ||
        parameters['state']?.length != 1 ||
        parameters['state']?.single != state) {
      throw const ChatGptConnectionException('ChatGPT 登入回呼驗證失敗。');
    }
    if (parameters.containsKey('error') || parameters['code']?.length != 1) {
      throw const ChatGptConnectionException('ChatGPT 登入未完成。');
    }
    final issuedClientId = parameters['client_id']?.length == 1
        ? parameters['client_id']!.single
        : null;
    if (issuedClientId != null && !issuedClientId.startsWith('oaiapp_')) {
      throw const ChatGptConnectionException('ChatGPT 回傳的應用程式識別碼無效。');
    }
    final clientId = issuedClientId ?? _dynamicClientId;

    final tokens = await _exchange(clientId, {
      'grant_type': 'authorization_code',
      'code': parameters['code']!.single,
      'redirect_uri': redirectUri.toString(),
      'code_verifier': proof['verifier']!,
    });
    final claims = await _verifyIdToken(tokens['id_token'], nonce, clientId);
    final account =
        claims['email'] is String && claims['email_verified'] == true
        ? claims['email'] as String
        : 'ChatGPT 帳號';
    await _saveTokens(tokens, account: account, clientId: clientId);
    _sessionVersion++;
    return account;
  }

  Future<Uri> _authorizeViaLoopback(
    HttpServer server,
    Uri authorization,
  ) async {
    final result = Completer<Uri>();
    final subscription = server.listen((request) async {
      if (request.uri.path != _callbackPath) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.html;
      request.response.write(
        '<!doctype html><html><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width,initial-scale=1">'
        '<title>YunxuLearn</title></head>'
        '<body style="font-family:-apple-system,sans-serif;padding:32px;text-align:center">'
        '<h2>已完成 ChatGPT 授權</h2><p>可以關閉此頁面並返回 YunxuLearn。</p>'
        '</body></html>',
      );
      await request.response.close();
      if (!result.isCompleted) {
        result.complete(request.uri);
      }
    });

    try {
      final browser = _channel
          .invokeMethod<String>('openAuthorize', {
            'url': authorization.toString(),
          })
          .then<void>(
            (status) {
              if (!result.isCompleted && status == 'cancelled') {
                result.completeError(
                  const ChatGptConnectionException('已取消 ChatGPT 登入。'),
                );
              }
            },
            onError: (Object error, StackTrace stackTrace) {
              if (!result.isCompleted) {
                if (error is PlatformException && error.code == 'cancelled') {
                  result.completeError(
                    const ChatGptConnectionException('已取消 ChatGPT 登入。'),
                  );
                } else {
                  result.completeError(error, stackTrace);
                }
              }
            },
          );
      unawaited(browser);

      return await result.future.timeout(
        _authorizeTimeout,
        onTimeout: () =>
            throw const ChatGptConnectionException('ChatGPT 登入逾時，請再試一次。'),
      );
    } finally {
      await subscription.cancel();
      await server.close(force: true);
      try {
        await _channel.invokeMethod<void>('closeAuthorize');
      } catch (_) {}
    }
  }

  Future<({String accessToken, String model, int sessionVersion})>
  sentenceCredentials() async {
    final version = _sessionVersion;
    var session = await _load();
    if (session == null) {
      throw const ChatGptConnectionException('請先連線 ChatGPT。');
    }
    if ((session['expiresAt'] as int) <=
        DateTime.now().add(const Duration(minutes: 1)).millisecondsSinceEpoch) {
      session = await _refreshSession(session, version);
    }
    final accessToken = session['accessToken'] as String;
    final catalog = await _json(
      'GET',
      Uri.https('api.openai.com', '/v1/models'),
      accessToken: accessToken,
    );
    final models = catalog['models'];
    if (models is List && isCurrent(version)) {
      for (final model in models.whereType<Map>()) {
        final slug = model['slug'];
        if (model['visibility'] == 'list' &&
            slug is String &&
            slug.isNotEmpty) {
          return (
            accessToken: accessToken,
            model: slug,
            sessionVersion: version,
          );
        }
      }
    }
    throw const ChatGptConnectionException('目前無法取得可用的 ChatGPT 模型。');
  }

  bool isCurrent(int version) => _sessionVersion == version;

  Future<void> disconnect() async {
    _sessionVersion++;
    final session = await _load();
    await _storage.delete(key: _storageKey);
    if (session == null) return;
    final clientId = session['clientId'] as String? ?? _dynamicClientId;
    await _json(
      'POST',
      Uri.https(_host, '/api/accounts/oauth/revoke'),
      form: {
        'token': session['refreshToken'] as String,
        'token_type_hint': 'refresh_token',
        'client_id': clientId,
      },
    );
  }

  Future<String> _loadOrCreateHostId() async {
    final existing = await _storage.read(key: _hostIdKey);
    if (existing != null && existing.startsWith('urn:uuid:')) {
      return existing;
    }
    final created = 'urn:uuid:${const Uuid().v4()}';
    await _storage.write(key: _hostIdKey, value: created);
    return created;
  }

  Future<Map<String, dynamic>> _refreshSession(
    Map<String, dynamic> previous,
    int version,
  ) async {
    final active = _refresh;
    if (active != null) return active;
    final clientId = previous['clientId'] as String? ?? _dynamicClientId;
    final pending = () async {
      final tokens = await _exchange(clientId, {
        'grant_type': 'refresh_token',
        'refresh_token': previous['refreshToken'] as String,
      });
      if (!isCurrent(version)) {
        throw const ChatGptConnectionException('ChatGPT 已中斷連線。');
      }
      return _saveTokens(
        tokens,
        account: previous['account'] as String,
        clientId: clientId,
        previous: previous,
      );
    }();
    _refresh = pending;
    try {
      return await pending;
    } finally {
      _refresh = null;
    }
  }

  Future<Map<String, dynamic>> _exchange(
    String clientId,
    Map<String, String> parameters,
  ) => _json(
    'POST',
    Uri.https(_host, '/api/accounts/oauth/token'),
    form: {'client_id': clientId, 'resource': _resource, ...parameters},
  );

  Future<Map<String, dynamic>?> _load() async {
    final raw = await _storage.read(key: _storageKey);
    return raw == null ? null : _decode(raw);
  }

  Future<Map<String, dynamic>> _saveTokens(
    Map<String, dynamic> tokens, {
    required String account,
    required String clientId,
    Map<String, dynamic>? previous,
  }) async {
    final scopes = tokens['scope'];
    if (scopes is! String
        ? previous == null
        : !scopes.split(' ').contains(_planScope)) {
      throw const ChatGptConnectionException('此帳號尚未授權使用 ChatGPT 方案額度。');
    }
    final accessToken = tokens['access_token'];
    final refreshToken = tokens['refresh_token'] ?? previous?['refreshToken'];
    final expiresIn = tokens['expires_in'];
    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty ||
        expiresIn is! int ||
        expiresIn <= 0) {
      throw const ChatGptConnectionException('ChatGPT 回傳的工作階段不完整。');
    }
    final data = <String, dynamic>{
      'account': account,
      'clientId': clientId,
      'accessToken': accessToken,
      'refreshToken': refreshToken,
      'expiresAt': DateTime.now()
          .add(Duration(seconds: expiresIn))
          .millisecondsSinceEpoch,
    };
    await _storage.write(key: _storageKey, value: jsonEncode(data));
    return data;
  }

  Future<Map<String, dynamic>> _verifyIdToken(
    Object? raw,
    String nonce,
    String clientId,
  ) async {
    final parts = raw is String ? raw.split('.') : const <String>[];
    if (parts.length != 3) {
      throw const ChatGptConnectionException('無法驗證 ChatGPT 帳號身分。');
    }
    final header = _decode(utf8.decode(_base64(parts[0])));
    final claims = _decode(utf8.decode(_base64(parts[1])));
    final audience = claims['aud'];
    final expiry = claims['exp'];
    final subject = claims['sub'];
    if (header['alg'] != 'RS256' ||
        header['kid'] is! String ||
        claims['iss'] != 'https://$_host' ||
        !(audience == clientId ||
            (audience is List &&
                audience.contains(clientId) &&
                (audience.length == 1 || claims['azp'] == clientId))) ||
        (claims.containsKey('azp') && claims['azp'] != clientId) ||
        expiry is! int ||
        expiry * 1000 <= DateTime.now().millisecondsSinceEpoch ||
        claims['nonce'] != nonce ||
        subject is! String ||
        subject.isEmpty) {
      throw const ChatGptConnectionException('無法驗證 ChatGPT 帳號身分。');
    }
    final jwks = await _json('GET', Uri.https(_host, '/.well-known/jwks.json'));
    final keys = jwks['keys'];
    if (keys is List) {
      for (final key in keys.whereType<Map>()) {
        final modulus = key['n'];
        final exponent = key['e'];
        if (key['kid'] != header['kid'] ||
            key['kty'] != 'RSA' ||
            (key['alg'] != null && key['alg'] != 'RS256') ||
            (key['use'] != null && key['use'] != 'sig') ||
            modulus is! String ||
            exponent is! String) {
          continue;
        }
        final valid = await _channel
            .invokeMethod<bool>('verifyIdTokenSignature', {
              'modulus': _base64(modulus),
              'exponent': _base64(exponent),
              'message': Uint8List.fromList(
                ascii.encode('${parts[0]}.${parts[1]}'),
              ),
              'signature': _base64(parts[2]),
            });
        if (valid == true) return claims;
      }
    }
    throw const ChatGptConnectionException('無法驗證 ChatGPT 帳號簽章。');
  }

  Future<Map<String, dynamic>> _json(
    String method,
    Uri uri, {
    Map<String, String>? form,
    String? accessToken,
  }) async {
    final request = http.Request(method, uri)..followRedirects = false;
    if (form != null) request.bodyFields = form;
    if (accessToken != null) {
      request.headers['Authorization'] = 'Bearer $accessToken';
    }
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(_timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ChatGptConnectionException(switch (response.statusCode) {
        401 => 'ChatGPT 連線已失效，請重新連線。',
        403 => '此帳號或工作區目前無法使用 ChatGPT 方案額度。',
        429 => 'ChatGPT 暫時限制請求，請查看方案用量。',
        _ => 'ChatGPT 連線未完成，請確認帳號授權後再試。',
      });
    }
    return response.bodyBytes.isEmpty
        ? {}
        : _decode(utf8.decode(response.bodyBytes));
  }

  String _randomValue() => base64UrlEncode(
    List.generate(32, (_) => _random.nextInt(256)),
  ).replaceAll('=', '');

  static Map<String, dynamic> _decode(String value) =>
      jsonDecode(value) as Map<String, dynamic>;

  static Uint8List _base64(String value) =>
      base64Url.decode(base64Url.normalize(value));

  void dispose() => _client.close();
}
