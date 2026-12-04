import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zerk_play/data/seerr_api.dart';

void main() {
  final body = {
    'page': 1,
    'totalPages': 1,
    'results': [
      {'id': 603, 'mediaType': 'movie', 'title': 'The Matrix', 'releaseDate': '1999-03-30', 'posterPath': '/m.jpg'},
      {'id': 6384, 'mediaType': 'person', 'name': 'Keanu Reeves'},
      {
        'id': 1399,
        'mediaType': 'tv',
        'name': 'Game of Thrones',
        'firstAirDate': '2011-04-17',
        'mediaInfo': {'status': 5},
      },
      {'id': 603, 'mediaType': 'movie', 'title': 'The Matrix'},
      {'mediaType': 'movie', 'title': 'No id'},
    ],
  };

  test('search encodes the query like encodeURIComponent and keeps only movies and shows', () async {
    late Uri seen;
    final api = SeerrApi(
      baseUrl: Uri.parse('https://seerr.example'),
      apiKey: 'k',
      language: 'ro-RO',
      client: MockClient((req) async {
        seen = req.url;
        return http.Response(jsonEncode(body), 200);
      }),
    );
    final results = await api.search("Amélie & the cat's 'Tale' + more", page: 2);
    expect(seen.path, '/api/v1/search');
    expect(seen.query, 'query=Am%C3%A9lie%20%26%20the%20cat\'s%20\'Tale\'%20%2B%20more&page=2&language=ro');
    expect(seen.queryParameters['query'], "Amélie & the cat's 'Tale' + more");
    expect([for (final m in results) m.key], ['movie:603', 'tv:1399']);
    expect(results.first.title, 'The Matrix');
    expect(results.first.year, 1999);
    expect(results.last.isTv, isTrue);
    expect(results.last.availability.isOnServer, isTrue);
  });

  test('search errors surface as SeerrException', () async {
    final api = SeerrApi(
      baseUrl: Uri.parse('https://seerr.example/'),
      apiKey: 'k',
      client: MockClient((_) async => http.Response('{"message":"Bad query"}', 400)),
    );
    expect(api.search('x'), throwsA(isA<SeerrException>().having((e) => e.message, 'message', 'Bad query')));
  });

  test('parseResults tolerates odd payloads', () {
    expect(SeerrApi.parseResults(null), isEmpty);
    expect(SeerrApi.parseResults(const {'results': null}), isEmpty);
    expect(SeerrApi.parseResults(const [1, 2]), isEmpty);
  });
}
