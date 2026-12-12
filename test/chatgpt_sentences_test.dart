import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yunxu_learning_english/domain/models/sentence_level.dart';
import 'package:yunxu_learning_english/domain/models/word_card.dart';
import 'package:yunxu_learning_english/domain/services/learning_image_service.dart';

final _word = WordCard(
  id: 'word',
  word: 'chirp',
  meaning: '啾啾叫',
  sentences: [],
  origin: WordOrigin.manual,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  reviewSchedule: [1],
  nextReviewIndex: 0,
  nextReviewDate: DateTime(2026),
  history: [],
  isDeleted: false,
);

Future<List<String>> _generate(LearningImageService service) =>
    service.generateChatGptSentences(
      _word,
      SentenceLevel.elementary,
      accessToken: 'example-token',
      model: 'account-model',
    );

void main() {
  test(
    'ChatGPT uses OAuth and validates the completed Responses output',
    () async {
      final service = LearningImageService(
        client: MockClient.streaming((request, bodyStream) async {
          expect(request.method, 'POST');
          expect(request.url, Uri.https('api.openai.com', '/v1/responses'));
          expect(request.followRedirects, isFalse);
          expect(request.headers['authorization'], 'Bearer example-token');
          expect(request.headers['accept'], 'text/event-stream');
          final body = jsonDecode(await bodyStream.bytesToString()) as Map;
          expect(body['stream'], isTrue);
          expect(body['store'], isFalse);
          expect(body['model'], 'account-model');
          expect(body.containsKey('max_output_tokens'), isFalse);
          expect(
            body['instructions'],
            contains(SentenceLevel.elementary.guidance),
          );
          expect(body['text']['format']['name'], 'levelled_sentences');
          final input = (body['input'] as List).single;
          expect(input['role'], 'user');
          expect(jsonDecode(input['content'] as String)['word'], 'chirp');

          final response = {
            'status': 'completed',
            'output': [
              {
                'type': 'message',
                'content': [
                  {
                    'type': 'output_text',
                    'text': jsonEncode({
                      'sentences': [
                        {'english': 'Birds chirp.', 'translation': '鳥兒啾啾叫。'},
                        {'english': 'Hear it chirp?', 'translation': '聽得到牠嗎？'},
                        {
                          'english': 'They chirp at dawn.',
                          'translation': '牠們清晨啾啾叫。',
                        },
                      ],
                    }),
                  },
                ],
              },
            ],
          };
          final stream =
              ': keep-alive\r\n\r\n'
              'data: {"type":"response.output_text.delta"}\r\n\r\n'
              'event: response.completed\r\n'
              'data: {"type":"response.completed",\r\n'
              'data: "response":${jsonEncode(response)}}\r\n\r\n';
          return http.StreamedResponse(
            Stream.fromIterable(utf8.encode(stream).map((byte) => [byte])),
            200,
          );
        }),
      );
      addTearDown(service.dispose);

      expect(await _generate(service), [
        'Birds chirp.\n鳥兒啾啾叫。',
        'Hear it chirp?\n聽得到牠嗎？',
        'They chirp at dawn.\n牠們清晨啾啾叫。',
      ]);
    },
  );

  test('a stream that closes without completion yields no sentences', () async {
    final service = LearningImageService(
      client: MockClient(
        (_) async => http.Response(
          'data: {"type":"response.output_text.delta","delta":"partial"}\n\n',
          200,
        ),
      ),
    );
    addTearDown(service.dispose);

    await expectLater(
      _generate(service),
      throwsA(
        isA<LearningImageException>().having(
          (error) => error.message,
          'message',
          contains('中斷'),
        ),
      ),
    );
  });

  test('plan limits do not retry or expose the upstream response', () async {
    var requestCount = 0;
    final service = LearningImageService(
      client: MockClient((_) async {
        requestCount++;
        return http.Response('upstream diagnostic', 429);
      }),
    );
    addTearDown(service.dispose);

    await expectLater(
      _generate(service),
      throwsA(
        isA<LearningImageException>().having(
          (error) => error.message,
          'message',
          contains('用量'),
        ),
      ),
    );
    expect(requestCount, 1);
  });

  test('a failed event ends the stream with a sanitized error', () async {
    final service = LearningImageService(
      client: MockClient(
        (_) async => http.Response(
          'data: {"type":"response.failed","error":"upstream diagnostic"}\n\n',
          200,
        ),
      ),
    );
    addTearDown(service.dispose);

    await expectLater(
      _generate(service),
      throwsA(
        isA<LearningImageException>().having(
          (error) => error.message,
          'message',
          'ChatGPT 未完成例句生成，請手動重試。',
        ),
      ),
    );
  });
}
