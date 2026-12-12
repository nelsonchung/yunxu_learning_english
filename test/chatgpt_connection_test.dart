import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yunxu_learning_english/domain/services/chatgpt_connection.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('chatgpt_oauth');
  const issuedClientId = 'oaiapp_dynamic_test';

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  for (final failure in [
    'cancelled',
    'invalid state',
    'invalid signature',
    'missing scope',
    '',
  ]) {
    test(
      failure.isEmpty
          ? 'dynamically registers, stores verified session and fetches model'
          : 'rejects $failure',
      () async {
        late String nonce;
        var closeCalls = 0;
        final requests = <String>[];
        binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
          call,
        ) async {
          switch (call.method) {
            case 'createProofKey':
              return {'challenge': 'challenge', 'verifier': 'verifier'};
            case 'openAuthorize':
              final auth = Uri.parse(call.arguments['url'] as String);
              nonce = auth.queryParameters['nonce']!;
              expect(auth.host, 'auth.openai.com');
              expect(auth.queryParameters['client_id'], 'dynamic_agent_client');
              expect(auth.queryParameters['agent_name_hint'], 'YunxuLearn');
              expect(
                auth.queryParameters['ext_agent_host_id'],
                startsWith('urn:uuid:'),
              );
              expect(auth.queryParameters['code_challenge_method'], 'S256');
              final redirect = Uri.parse(auth.queryParameters['redirect_uri']!);
              expect(redirect.scheme, 'http');
              expect(redirect.host, '127.0.0.1');
              expect(redirect.path, '/auth/callback');
              if (failure == 'cancelled') {
                return 'cancelled';
              }
              final callback = redirect.replace(
                queryParameters: {
                  'code': 'code',
                  'client_id': issuedClientId,
                  'state': failure == 'invalid state'
                      ? 'wrong'
                      : auth.queryParameters['state'],
                },
              );
              unawaited(() async {
                final socket = await Socket.connect(
                  callback.host,
                  callback.port,
                );
                try {
                  socket.write(
                    'GET ${callback.path}?${callback.query} HTTP/1.1\r\n'
                    'Host: 127.0.0.1\r\n'
                    'Connection: close\r\n\r\n',
                  );
                  await socket.flush();
                  await socket.drain<void>();
                } finally {
                  socket.destroy();
                }
              }());
              return 'opened';
            case 'closeAuthorize':
              closeCalls++;
              return null;
            case 'verifyIdTokenSignature':
              return failure != 'invalid signature';
          }
          fail('Unexpected platform method: ${call.method}');
        });

        final client = MockClient((request) async {
          requests.add(request.url.path);
          if (request.url.path.endsWith('/token')) {
            expect(request.bodyFields['client_id'], issuedClientId);
            expect(request.bodyFields['code_verifier'], 'verifier');
            final idToken = [
              _segment({'alg': 'RS256', 'kid': 'test'}),
              _segment({
                'iss': 'https://auth.openai.com',
                'aud': issuedClientId,
                'nonce': nonce,
                'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
                'sub': 'test-user',
                'email': 'test@example.org',
                'email_verified': true,
              }),
              'AA',
            ].join('.');
            return http.Response(
              jsonEncode({
                'id_token': idToken,
                'access_token': 'access',
                'refresh_token': 'refresh',
                'expires_in': 3600,
                'scope': failure == 'missing scope'
                    ? 'openid email'
                    : 'openid chatgpt.tokens.use.direct',
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/jwks.json')) {
            return http.Response(
              '{"keys":[{"kid":"test","kty":"RSA","n":"AA","e":"AA"}]}',
              200,
            );
          }
          if (request.url.path.endsWith('/models')) {
            expect(request.headers['authorization'], 'Bearer access');
            return http.Response(
              '{"models":[{"visibility":"list","slug":"test-model"}]}',
              200,
            );
          }
          if (request.url.path.endsWith('/revoke')) {
            expect(request.bodyFields['client_id'], issuedClientId);
            expect(request.bodyFields['token'], 'refresh');
            return http.Response('', 200);
          }
          fail('Unexpected request: ${request.url.path}');
        });
        final connection = ChatGptConnection(client: client, channel: channel);
        addTearDown(connection.dispose);
        if (failure.isNotEmpty) {
          await expectLater(
            connection.connect(),
            throwsA(isA<ChatGptConnectionException>()),
          );
          expect(await connection.connectedAccount(), isNull);
          expect(closeCalls, 1);
          if (failure == 'invalid state' || failure == 'cancelled') {
            expect(requests, isEmpty);
          }
        } else {
          expect(await connection.connect(), 'test@example.org');
          expect(closeCalls, 1);
          expect(await connection.connectedAccount(), 'test@example.org');
          final result = await connection.sentenceCredentials();
          expect(result.model, 'test-model');
          expect(result.accessToken, 'access');
          await connection.disconnect();
          expect(await connection.connectedAccount(), isNull);
          expect(connection.isCurrent(result.sessionVersion), isFalse);
        }
      },
    );
  }
}

String _segment(Map<String, Object> value) =>
    base64UrlEncode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
