import 'dart:convert';

import 'package:driftshield/driftshield.dart';
import 'package:test/test.dart';

import 'builders_test.dart' show Address, Role, addressSchema;

final DgObject<Map<String, Object?>> user = Dg.object('User', {
  'id': Dg.integer(),
  'emailAddress': Dg.string(aliases: ['mail']),
  'createdAt': Dg.date(optional: true),
  'role': Dg.enumOf(Role.values, optional: true),
});

void main() {
  group('modes', () {
    test('default mode is strict while assertions run (tests, debug builds)',
        () {
      expect(DriftShield.defaultMode, DgMode.strict);
      expect(DriftShield().mode, DgMode.strict);
    });

    test('strict: parse throws DriftException, safeParse never throws', () {
      final g = DriftShield(mode: DgMode.strict);
      expect(
        () => g.parse(user, {'id': 1, 'email_address': 'a@b.c'}),
        throwsA(isA<DriftException>()
            .having((e) => e.schemaName, 'schemaName', 'User')
            .having((e) => e.message, 'message',
                'API drift in User: normalized at emailAddress')),
      );
      expect(
          g.safeParse(
              user, {'id': 1, 'email_address': 'a@b.c'}).data['emailAddress'],
          'a@b.c');
    });

    test('strict: declared aliases alone do not throw', () {
      final g = DriftShield(mode: DgMode.strict);
      expect(
          g.parse(user, {'id': 1, 'mail': 'a@b.c'})['emailAddress'], 'a@b.c');
    });

    test('safe: parse returns repaired data', () {
      final g = DriftShield(mode: DgMode.safe);
      expect(g.parse(user, {'id': '1'})['id'], 1);
    });

    test('report-only keeps invalid raw values', () {
      final g = DriftShield(mode: DgMode.reportOnly);
      final r = g.safeParse(user, {'id': 'abc', 'emailAddress': 'x'});
      expect(r.data['id'], 'abc');
      expect(r.ok, isFalse);
    });

    test(
        'a typed root that report-only cannot keep falls back to the typed empty value',
        () {
      final g = DriftShield(mode: DgMode.reportOnly);
      expect(g.safeParse(Dg.integer(), 'abc').data, 0);
    });
  });

  group('onDrift', () {
    test('fires once per (schema, path, kind) and passes the url', () {
      final seen = <String>[];
      final g = DriftShield(
        mode: DgMode.safe,
        onDrift: (issue, context) =>
            seen.add('${context.schemaName}|${issue.path}|'
                '${issue.kind.wireName}|${context.url}'),
      );
      for (var i = 0; i < 3; i++) {
        g.safeParse(user, {'id': 1, 'email_address': 'a@b.c'},
            context: const DgParseContext(url: '/u'));
      }
      g.safeParse(user, {'id': 1, 'EmailAddress': 'a@b.c'});
      g.safeParse(user, {'id': '1', 'emailAddress': 'a@b.c'},
          context: const DgParseContext(schemaName: 'Other'));
      expect(seen, [
        'User|emailAddress|normalized|/u',
        'Other|id|coerced|null',
      ]);
      final summary = g.getIssuesSummary();
      expect(summary.total, 5);
      expect(
          summary.byKind, {DgIssueKind.normalized: 4, DgIssueKind.coerced: 1});
      expect(summary.entries.first.count, 4);
    });

    test('a throwing onDrift does not break parsing', () {
      final g = DriftShield(
          mode: DgMode.safe, onDrift: (_, __) => throw StateError('x'));
      expect(g.safeParse(user, {'id': '1', 'emailAddress': 'e'}).data['id'], 1);
    });

    test('report() records issues from outside a parse', () {
      final calls = <DgIssue>[];
      final g = DriftShield(mode: DgMode.safe, onDrift: (i, _) => calls.add(i));
      const issue = DgIssue(path: 'x', kind: DgIssueKind.invalid, message: 'm');
      g.report([issue], const DgContext(schemaName: 'Http'));
      expect(calls, [issue]);
      expect(issue.toJson(), {'path': 'x', 'kind': 'invalid', 'message': 'm'});
    });
  });

  group('alias sources', () {
    DriftShield g() => DriftShield(mode: DgMode.safe);

    test('exact, declared alias, normalised, runtime alias', () {
      final guard = g()
        ..registerAliases({
          'User.emailAddress': ['contact']
        });
      String via(Map<String, Object?> input) {
        final r = guard.safeParse(user, {'id': 1, ...input});
        return '${r.data['emailAddress']}:${r.issues.map((i) => i.kind.wireName).join(',')}';
      }

      expect(via({'emailAddress': 'e'}), 'e:');
      expect(via({'mail': 'a'}), 'a:aliased');
      expect(via({'e-mail-address': 'n'}), 'n:normalized');
      expect(via({'contact': 'r'}), 'r:runtime_alias');
      expect(via({'mail': 'a', 'contact': 'r'}), 'a:aliased');
    });

    test('registerAliases merges; clearAliases removes', () {
      final guard = g()
        ..registerAliases({
          'User.emailAddress': ['a']
        })
        ..registerAliases({
          'User.emailAddress': ['b', 'a']
        });
      expect(guard.aliases, {
        'User.emailAddress': ['a', 'b'],
      });
      guard.clearAliases();
      expect(guard.aliases, isEmpty);
      expect(guard.safeParse(user, {'id': 1, 'a': 'x'}).ok, isFalse);
    });

    test('runtime aliases only apply to named objects', () {
      final anonymous =
          Dg.object<Map<String, Object?>>(null, {'email': Dg.string()});
      final guard = g()
        ..registerAliases({
          'null.email': ['contact']
        });
      expect(guard.safeParse(anonymous, {'contact': 'x'}).ok, isFalse);
    });

    test("a key equal to another field's name is never borrowed", () {
      final schema = Dg.object<Map<String, Object?>>('P', {
        'name': Dg.string(),
        'Name': Dg.string(optional: true),
      });
      final r = g().safeParse(schema, {'Name': 'x'});
      expect(r.data, {'name': '', 'Name': 'x'});
      expect(r.issues.map((i) => i.kind), [DgIssueKind.missing]);
    });

    test('ambiguity is reported and the first key wins', () {
      final r = g().safeParse(
          user, {'id': 1, 'email_address': 'first', 'EMAIL-ADDRESS': 'second'});
      expect(r.data['emailAddress'], 'first');
      expect(r.issues.last.message,
          contains('"email_address", "EMAIL-ADDRESS" all match'));
    });

    test('unknown keys: guard-wide or per object', () {
      final perObject = Dg.object<Map<String, Object?>>('X', {'a': Dg.string()},
          reportUnknownKeys: true);
      final r = g().safeParse(perObject, {'a': 'x', 'b': 1});
      expect(r.issues.single.kind, DgIssueKind.unknownKey);
      expect(r.issues.single.path, 'b');
    });
  });

  group('serialize', () {
    final g = DriftShield(mode: DgMode.safe);

    test('key styles', () {
      final value = g.parse(user, {'id': 1, 'email_address': 'a@b.c'});
      expect(g.serialize(user, value), {'id': 1, 'emailAddress': 'a@b.c'});
      expect(g.serialize(user, value, keyStyle: DgKeyStyle.snake),
          {'id': 1, 'email_address': 'a@b.c'});
      expect(g.serialize(user, value, keyStyle: DgKeyStyle.kebab),
          {'id': 1, 'email-address': 'a@b.c'});
      expect(g.serialize(user, value, keyStyle: DgKeyStyle.camel),
          {'id': 1, 'emailAddress': 'a@b.c'});
      expect(g.serialize(user, value, keyStyle: DgKeyStyle.asReceived),
          {'id': 1, 'email_address': 'a@b.c'});
    });

    test('dates become ISO strings, enums their name, and the result encodes',
        () {
      final value = g.parse(user, {
        'id': 1,
        'emailAddress': 'e',
        'createdAt': '2024-01-15T12:30:00+02:00',
        'role': 'EDITOR',
      });
      final json = g.serialize(user, value);
      expect(json, {
        'id': 1,
        'emailAddress': 'e',
        'createdAt': '2024-01-15T10:30:00.000Z',
        'role': 'editor',
      });
      expect(jsonEncode(json), isA<String>());
    });

    test('models: toMap, toJson(), or a clear error', () {
      expect(g.serialize(addressSchema, const Address('Oslo', 'NO')),
          {'city': 'Oslo', 'country': 'NO'});

      final withToJson = Dg.object<_HasJson>('J', {'x': Dg.integer()},
          build: (f) => _HasJson(f.integer('x')));
      expect(g.serialize(withToJson, const _HasJson(3)), {'x': 3});

      final opaque = Dg.object<_Opaque>('O', {'x': Dg.integer()},
          build: (_) => const _Opaque());
      expect(() => g.serialize(opaque, const _Opaque()), throwsArgumentError);
    });

    test('union picks the member that fits the value', () {
      final schema = Dg.union<Object>([Dg.date(), Dg.string()]);
      expect(
          g.serialize(schema, DateTime.utc(2024)), '2024-01-01T00:00:00.000Z');
      expect(g.serialize(schema, 'x'), 'x');
    });

    test('lists and maps', () {
      expect(g.serialize(Dg.list(Dg.date()), [DateTime.utc(2024)]),
          ['2024-01-01T00:00:00.000Z']);
      expect(g.serialize(Dg.map(Dg.enumOf(Role.values)), {'a': Role.admin}),
          {'a': 'admin'});
    });
  });
}

final class _HasJson {
  const _HasJson(this.x);
  final int x;
  Map<String, Object?> toJson() => {'x': x};
}

final class _Opaque {
  const _Opaque();
}
