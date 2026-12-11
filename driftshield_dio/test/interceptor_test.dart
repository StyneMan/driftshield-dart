import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:driftshield/driftshield.dart';
import 'package:driftshield_dio/driftshield_dio.dart';
import 'package:test/test.dart';

final class User {
  const User(this.id, this.email);
  final int id;
  final String email;
}

final userSchema = Dg.object<User>(
  'User',
  {
    'id': Dg.integer(),
    'email': Dg.string(aliases: ['mail']),
  },
  build: (f) => User(f.integer('id'), f.string('email')),
);

/// Answers every request with a fixed body, without touching the network.
final class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.body, {this.contentType = 'application/json'});

  String body;
  String contentType;
  final List<Uri> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri);
    return ResponseBody.fromString(body, 200, headers: {
      Headers.contentTypeHeader: [contentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late List<String> reported;

  (Dio, FakeAdapter) client(DgMode mode, Object? body) {
    reported = [];
    final guard = DriftShield(
      mode: mode,
      onDrift: (i, c) =>
          reported.add('${c.schemaName}:${i.path}:${i.kind.wireName}:${c.url}'),
    );
    final adapter = FakeAdapter(body is String ? body : jsonEncode(body));
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
      ..httpClientAdapter = adapter
      ..interceptors.add(DriftShieldInterceptor(guard));
    return (dio, adapter);
  }

  test('replaces response.data with the parsed model', () async {
    final (dio, _) = client(DgMode.safe, {'id': 1, 'email': 'a@b.c'});
    final res =
        await dio.get<Object?>('/me', options: driftOptions(userSchema));
    final user = res.data! as User;
    expect([user.id, user.email], [1, 'a@b.c']);
    expect(res.driftIssues, isEmpty);
  });

  test('safe mode repairs drift and reports it, never throwing', () async {
    final (dio, _) = client(DgMode.safe, {'ID': '7', 'email_addr': 'x'});
    final res =
        await dio.get<Object?>('/me', options: driftOptions(userSchema));
    final user = res.data! as User;
    expect([user.id, user.email], [7, '']);
    expect(res.driftIssues.map((i) => i.kind.wireName),
        ['normalized', 'coerced', 'missing']);
    expect(reported, [
      'User:id:normalized:https://api.example.com/me',
      'User:id:coerced:https://api.example.com/me',
      'User:email:missing:https://api.example.com/me',
    ]);
  });

  test('safe mode: even a non-JSON body becomes typed data, not a DioException',
      () async {
    final (dio, _) = client(DgMode.safe, '<html>oops</html>');
    final res =
        await dio.get<Object?>('/me', options: driftOptions(userSchema));
    expect((res.data! as User).id, 0);
    expect(res.driftIssues.single.kind, DgIssueKind.invalid);
  });

  test('report-only mode keeps delivering data', () async {
    final (dio, _) = client(DgMode.reportOnly, {'id': 1, 'mail': 'm'});
    final res =
        await dio.get<Object?>('/me', options: driftOptions(userSchema));
    expect((res.data! as User).email, 'm');
    expect(res.driftIssues.single.kind, DgIssueKind.aliased);
  });

  test(
      'strict mode rejects drift with a DioException carrying the DriftException',
      () async {
    final (dio, _) = client(DgMode.strict, {'id': 1, 'Email': 'a@b.c'});
    await expectLater(
      dio.get<Object?>('/me', options: driftOptions(userSchema)),
      throwsA(isA<DioException>()
          .having((e) => e.type, 'type', DioExceptionType.badResponse)
          .having((e) => e.error, 'error', isA<DriftException>())
          .having((e) => e.response?.data, 'repaired data', isA<User>())),
    );
  });

  test('strict mode accepts declared aliases', () async {
    final (dio, _) = client(DgMode.strict, {'id': 1, 'mail': 'a@b.c'});
    final res =
        await dio.get<Object?>('/me', options: driftOptions(userSchema));
    expect((res.data! as User).email, 'a@b.c');
  });

  test('plain-text responses are decoded before parsing', () async {
    final (dio, adapter) = client(DgMode.safe, {'id': 3, 'email': 'e'});
    adapter.contentType = 'text/plain';
    final res = await dio.get<Object?>(
      '/me',
      options: driftOptions(userSchema,
          options: Options(responseType: ResponseType.plain)),
    );
    expect((res.data! as User).id, 3);
  });

  test('lists of models and requests without a schema', () async {
    final (dio, adapter) = client(DgMode.safe, [
      {'id': 1, 'email': 'a'},
      {'id': '2', 'mail': 'b'},
    ]);
    final res = await dio.get<Object?>('/users',
        options: driftOptions(Dg.list(userSchema)));
    expect((res.data! as List<User>).map((u) => u.email), ['a', 'b']);

    adapter.body = '{"untouched":true}';
    final raw = await dio.get<Object?>('/raw');
    expect(raw.data, {'untouched': true});
    expect(raw.driftIssues, isEmpty);
  });

  test('driftOptions keeps existing extra values', () {
    final o = driftOptions(userSchema,
        options: Options(extra: {'a': 1}, headers: {'x': 'y'}));
    expect(o.extra, {'a': 1, driftSchemaKey: userSchema});
    expect(o.headers, {'x': 'y'});
  });
}
