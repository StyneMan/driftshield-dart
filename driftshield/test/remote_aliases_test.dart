import 'dart:async';
import 'dart:convert';

import 'package:driftshield/driftshield.dart';
import 'package:test/test.dart';

final uri = Uri.parse('https://config.example.com/aliases.json');
final DgObject<Map<String, Object?>> user =
    Dg.object('User', {'emailAddress': Dg.string()});

/// A fetch whose requests complete only when the test says so.
final class FakeFetch {
  final List<Completer<String>> calls = [];

  Future<String> call(Uri _) {
    final c = Completer<String>();
    calls.add(c);
    return c.future;
  }

  void respond(Object? body) =>
      calls.last.complete(body is String ? body : jsonEncode(body));
  void fail(Object error) => calls.last.completeError(error);
}

/// Storage with controllable reads and recorded writes.
final class FakeStorage implements DgStorage {
  FakeStorage([Map<String, String>? initial]) : items = {...?initial};

  final Map<String, String> items;
  final List<Completer<void>> pendingReads = [];
  bool holdReads = false;
  Object? failReads;

  @override
  Future<String?> read(String key) async {
    if (failReads != null) throw failReads!;
    if (holdReads) {
      final c = Completer<void>();
      pendingReads.add(c);
      await c.future;
    }
    return items[key];
  }

  @override
  Future<void> write(String key, String value) async => items[key] = value;

  void releaseReads() {
    for (final c in pendingReads) {
      c.complete();
    }
    pendingReads.clear();
  }
}

String cached(Map<String, Object?> aliases, [int savedAt = 1704067200000]) =>
    jsonEncode({'v': 1, 'savedAt': savedAt, 'aliases': aliases});

Future<void> pump() => Future<void>.delayed(Duration.zero);

void main() {
  late List<String> reported;
  late DriftShield guard;

  setUp(() {
    reported = [];
    guard = DriftShield(
      mode: DgMode.safe,
      onDrift: (i, c) {
        if (i.path == r'$remoteAliases') {
          reported.add('${c.schemaName}:${i.kind.wireName}:${i.message}');
        }
      },
    );
  });

  String email(Map<String, Object?> input) =>
      guard.safeParse(user, input).data['emailAddress']! as String;

  test(
      'applies cached aliases before the network answers, then the remote map replaces them',
      () async {
    final fetch = FakeFetch();
    final storage = FakeStorage({
      'k': cached({
        'User.emailAddress': ['old_mail']
      })
    });
    final remote = RemoteAliases(guard, uri,
        storage: storage, fetch: fetch.call, storageKey: 'k');
    final states = <RemoteAliasesStatus>[];
    remote.changes.listen((s) => states.add(s.status));

    final started = remote.start();
    await pump();
    expect(fetch.calls, hasLength(1));
    expect(remote.state.source, RemoteAliasesSource.cache);
    expect(remote.state.lastUpdated, DateTime.utc(2024));
    expect(email({'old_mail': 'cached'}), 'cached',
        reason: 'before the fetch completes');

    fetch.respond({
      'User.emailAddress': ['mail_addr']
    });
    final state = await started;
    expect(state.status, RemoteAliasesStatus.ready);
    expect(state.source, RemoteAliasesSource.remote);
    expect(email({'mail_addr': 'remote'}), 'remote');
    expect(email({'old_mail': 'cached'}), '', reason: 'replaced, not merged');
    expect(jsonDecode(storage.items['k']!), {
      'v': 1,
      'savedAt': isA<int>(),
      'aliases': {
        'User.emailAddress': ['mail_addr']
      },
    });
    expect(states, [
      RemoteAliasesStatus.loading,
      RemoteAliasesStatus.loading,
      RemoteAliasesStatus.ready
    ]);
    remote.dispose();
  });

  test('a slow cache read never overrides a newer remote map', () async {
    final fetch = FakeFetch();
    final storage = FakeStorage({
      'k': cached({
        'User.emailAddress': ['old_mail']
      })
    })
      ..holdReads = true;
    final remote = RemoteAliases(guard, uri,
        storage: storage, fetch: fetch.call, storageKey: 'k');
    final started = remote.start();
    await pump();
    fetch.respond({
      'User.emailAddress': ['mail_addr']
    });
    await pump();
    storage.releaseReads();
    await started;
    expect(remote.state.source, RemoteAliasesSource.remote);
    expect(email({'old_mail': 'x'}), '');
  });

  for (final (label, body) in [
    ('invalid JSON', '{ nope'),
    ('a JSON array', '[["mail_addr"]]'),
    ('JSON null', 'null'),
  ]) {
    test('ignores $label, keeps the cached map and reports it', () async {
      final fetch = FakeFetch();
      final storage = FakeStorage({
        'k': cached({
          'User.emailAddress': ['mail_addr']
        })
      });
      final remote = RemoteAliases(guard, uri,
          storage: storage, fetch: fetch.call, storageKey: 'k');
      final started = remote.start();
      await pump();
      fetch.respond(body);
      final state = await started;
      expect(state.status, RemoteAliasesStatus.error);
      expect(state.source, RemoteAliasesSource.cache);
      expect(email({'mail_addr': 'still'}), 'still');
      expect(reported, hasLength(1));
      expect(
          reported.single, startsWith('RemoteAliases:invalid:Remote aliases:'));
      expect(state.error, isNotNull);
    });
  }

  test('applies valid entries of a partly malformed map and reports the rest',
      () async {
    final fetch = FakeFetch();
    final remote = RemoteAliases(guard, uri, fetch: fetch.call);
    final started = remote.start();
    await pump();
    fetch.respond({
      'User.emailAddress': ['mail_addr'],
      'User.name': 'full_name',
      'User.age': ['years', 3],
    });
    final state = await started;
    expect(state.status, RemoteAliasesStatus.ready);
    expect(state.registered, 1);
    expect(state.error, contains('ignored 2 malformed entries'));
    expect(email({'mail_addr': 'x'}), 'x');
    expect(reported, hasLength(1));
  });

  test(
      'network failures are reported, never thrown; refreshes share one request',
      () async {
    final fetch = FakeFetch();
    final remote = RemoteAliases(guard, uri, fetch: fetch.call);
    final started = remote.start();
    await pump();
    fetch.fail(Exception('offline'));
    expect((await started).status, RemoteAliasesStatus.error);
    expect(remote.state.error, contains('offline'));

    final a = remote.refresh();
    final b = remote.refresh();
    expect(fetch.calls, hasLength(2));
    fetch.respond(<String, Object?>{});
    expect(await a, same(await b));
    expect(remote.state.status, RemoteAliasesStatus.ready);
  });

  test('works memory-only by default, and keeps baseAliases across updates',
      () async {
    final fetch = FakeFetch();
    final remote = RemoteAliases(guard, uri, fetch: fetch.call, baseAliases: {
      'User.emailAddress': ['e_mail'],
    });
    expect(remote.storage, isA<MemoryStorage>());
    final started = remote.start();
    await pump();
    expect(email({'e_mail': 'base'}), 'base');
    fetch.respond({
      'User.emailAddress': ['mail_addr']
    });
    await started;
    expect(email({'e_mail': 'base'}), 'base');
    expect(email({'mail_addr': 'remote'}), 'remote');
    expect(await remote.storage.read(remote.storageKey), contains('mail_addr'));
  });

  test('an unreadable cache is reported and ignored', () async {
    final fetch = FakeFetch();
    final storage = FakeStorage({'k': 'garbage'});
    final remote = RemoteAliases(guard, uri,
        storage: storage, fetch: fetch.call, storageKey: 'k');
    final started = remote.start();
    await pump();
    fetch.respond(<String, Object?>{});
    await started;
    expect(reported.single, contains('unreadable cached'));
  });

  test('a throwing storage is reported and ignored', () async {
    final fetch = FakeFetch();
    final storage = FakeStorage()..failReads = StateError('disk');
    final remote =
        RemoteAliases(guard, uri, storage: storage, fetch: fetch.call);
    final started = remote.start();
    await pump();
    fetch.respond({
      'User.emailAddress': ['m']
    });
    expect((await started).status, RemoteAliasesStatus.ready);
    expect(reported.single, contains('Could not read cached remote aliases'));
  });

  test('refreshInterval refetches; dispose stops it and ignores late responses',
      () async {
    final fetch = FakeFetch();
    final remote = RemoteAliases(guard, uri,
        fetch: fetch.call, refreshInterval: const Duration(milliseconds: 20));
    final started = remote.start();
    await pump();
    fetch.respond(<String, Object?>{});
    await started;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(fetch.calls.length, greaterThanOrEqualTo(2));

    remote.dispose();
    final count = fetch.calls.length;
    fetch.respond({
      'User.emailAddress': ['late']
    });
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(fetch.calls.length, count);
    expect(email({'late': 'x'}), '');
    expect(await remote.refresh(), same(remote.state));
  });

  test('validateAliasMap', () {
    expect(validateAliasMap('x'), isNull);
    final v = validateAliasMap({
      'a': ['x'],
      'b': 1
    })!;
    expect(v.aliases, {
      'a': ['x']
    });
    expect(v.rejected, ['b']);
  });
}
