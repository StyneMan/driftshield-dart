import 'package:driftshield/driftshield.dart';
import 'package:test/test.dart';

enum Role { admin, editor, viewer }

final class Address {
  const Address(this.city, this.country);
  final String city;
  final String country;
}

final class User {
  const User({
    required this.id,
    required this.email,
    required this.role,
    required this.tags,
    required this.address,
    this.nickname,
    this.score,
  });

  final int id;
  final String email;
  final Role role;
  final List<String> tags;
  final Address address;
  final String? nickname;
  final double? score;
}

final addressSchema = Dg.object<Address>(
  'Address',
  {'city': Dg.string(), 'country': Dg.string(defaultValue: 'US')},
  build: (f) => Address(f.string('city'), f.string('country')),
  toMap: (a) => {'city': a.city, 'country': a.country},
);

final userSchema = Dg.object<User>(
  'User',
  {
    'id': Dg.integer(),
    'emailAddress': Dg.string(aliases: ['mail']),
    'role': Dg.enumOf(Role.values, fallback: Role.viewer),
    'tags': Dg.list(Dg.string(), optional: true),
    'address': addressSchema,
    'nickname': Dg.string(optional: true),
    'score': Dg.number(optional: true),
  },
  build: (f) => User(
    id: f.integer('id'),
    email: f.string('emailAddress'),
    role: f.enumValue<Role>('role'),
    tags: f.list<String>('tags'),
    address: f.object<Address>('address'),
    nickname: f.stringOrNull('nickname'),
    score: f.numberOrNull('score'),
  ),
);

DriftShield guard({DgMode mode = DgMode.safe, bool coerce = true}) =>
    DriftShield(mode: mode, coerce: coerce);

List<String> kinds(DgResult<Object?> r) =>
    r.issues.map((i) => i.kind.wireName).toList();

void main() {
  group('Dg.string', () {
    test('accepts strings and coerces numbers and booleans', () {
      final g = guard();
      expect(g.safeParse(Dg.string(), 'x').data, 'x');
      expect(g.safeParse(Dg.string(), 12).data, '12');
      expect(g.safeParse(Dg.string(), 5.0).data, '5',
          reason: 'formatted like JavaScript');
      expect(g.safeParse(Dg.string(), 1.5).data, '1.5');
      expect(g.safeParse(Dg.string(), false).data, 'false');
      expect(kinds(g.safeParse(Dg.string(), 12)), ['coerced']);
    });

    test('rejects lists, maps and non-finite numbers', () {
      final g = guard();
      for (final v in [
        <Object?>[],
        <String, Object?>{},
        double.nan,
        double.infinity
      ]) {
        final r = g.safeParse(Dg.string(), v);
        expect(r.ok, isFalse, reason: '$v');
        expect(r.data, '');
      }
    });

    test('coerce: false turns coercion off', () {
      final r = guard().safeParse(Dg.string(coerce: false), 12);
      expect(r.ok, isFalse);
      expect(kinds(r), ['invalid']);
      expect(guard(coerce: false).safeParse(Dg.string(), 12).ok, isFalse);
      expect(guard(coerce: false).safeParse(Dg.string(coerce: true), 12).data,
          '12');
    });
  });

  group('Dg.number and Dg.integer', () {
    test('numbers become doubles; numeric strings are coerced', () {
      final g = guard();
      expect(g.safeParse(Dg.number(), 5).data, 5.0);
      expect(g.safeParse(Dg.number(), ' 19.99 ').data, 19.99);
      expect(g.safeParse(Dg.number(), '.5').data, 0.5);
      expect(g.safeParse(Dg.number(), '5.').data, 5.0);
      expect(g.safeParse(Dg.number(), '1e3').data, 1000.0);
      expect(g.safeParse(Dg.number(), '-2.5E-1').data, -0.25);
      for (final bad in ['1,5', '0x10', '', 'NaN', 'Infinity', true, '1e999']) {
        expect(g.safeParse(Dg.number(), bad).ok, isFalse, reason: '$bad');
      }
    });

    test('integers must be whole; 5.0 is accepted without an issue', () {
      final g = guard();
      expect(g.safeParse(Dg.integer(), 5.0).data, 5);
      expect(g.safeParse(Dg.integer(), 5.0).issues, isEmpty);
      expect(g.safeParse(Dg.integer(), '42').data, 42);
      expect(g.safeParse(Dg.integer(), '4.0').data, 4);
      expect(g.safeParse(Dg.integer(), 4.5).ok, isFalse);
      expect(g.safeParse(Dg.integer(), '4.5').ok, isFalse);
    });
  });

  group('Dg.boolean', () {
    test('coerces the documented spellings only', () {
      final g = guard();
      for (final t in [true, 'true', 'YES', ' yes ', '1', 1]) {
        expect(g.safeParse(Dg.boolean(), t).data, isTrue, reason: '$t');
      }
      for (final f in [false, 'false', 'No', '0', 0]) {
        expect(g.safeParse(Dg.boolean(), f).data, isFalse, reason: '$f');
      }
      for (final bad in ['maybe', 2, 'on', <Object?>[]]) {
        expect(g.safeParse(Dg.boolean(), bad).ok, isFalse, reason: '$bad');
      }
    });
  });

  group('Dg.date', () {
    test('parses ISO-8601 and converts to UTC', () {
      final g = guard();
      expect(
        g.safeParse(Dg.date(), '2024-01-15T12:30:00+02:00').data,
        DateTime.utc(2024, 1, 15, 10, 30),
      );
      expect(g.safeParse(Dg.date(), '2024-01-15 10:30').data,
          DateTime.utc(2024, 1, 15, 10, 30));
      expect(
        g.safeParse(Dg.date(), '2024-01-15T10:30:00.123456789Z').data,
        DateTime.utc(2024, 1, 15, 10, 30, 0, 123),
      );
      expect(g.safeParse(Dg.date(), '2024-01-15T10:30:00+0530').data,
          DateTime.utc(2024, 1, 15, 5));
      expect(g.safeParse(Dg.date(), '0099-01-01').data.year, 99);
    });

    test('rejects impossible dates and out-of-range times', () {
      final g = guard();
      for (final bad in [
        '2023-02-29',
        '2024-13-01',
        '2024-01-01T24:00',
        '15/01/2024',
        ''
      ]) {
        expect(g.safeParse(Dg.date(), bad).ok, isFalse, reason: bad);
      }
      expect(g.safeParse(Dg.date(), '2024-02-29').ok, isTrue);
    });

    test('epoch numbers: seconds up to 1e11, milliseconds above', () {
      final g = guard();
      expect(g.safeParse(Dg.date(), 1705314600).data,
          DateTime.utc(2024, 1, 15, 10, 30));
      expect(g.safeParse(Dg.date(), 1705314600000).data,
          DateTime.utc(2024, 1, 15, 10, 30));
      expect(g.safeParse(Dg.date(), 1e300).ok, isFalse);
      expect(guard(coerce: false).safeParse(Dg.date(), 1705314600).ok, isFalse);
    });

    test('a DateTime input is accepted and made UTC', () {
      final local = DateTime(2024, 1, 15, 10, 30);
      expect(guard().safeParse(Dg.date(), local).data, local.toUtc());
    });
  });

  group('Dg.enumOf', () {
    test('works with Dart enums, matched by name', () {
      final g = guard();
      final schema = Dg.enumOf(Role.values);
      expect(g.safeParse(schema, 'editor').data, Role.editor);
      expect(g.safeParse(schema, 'EDITOR').data, Role.editor);
      expect(kinds(g.safeParse(schema, 'EDITOR')), ['coerced']);
      final unknown = g.safeParse(schema, 'owner');
      expect(unknown.ok, isFalse);
      expect(unknown.data, Role.admin,
          reason: 'first value when there is no fallback');
    });

    test('a fallback keeps ok true but records invalid', () {
      final r = guard()
          .safeParse(Dg.enumOf(Role.values, fallback: Role.viewer), 'owner');
      expect(r.ok, isTrue);
      expect(r.data, Role.viewer);
      expect(r.issues.single.message, contains('used fallback "viewer"'));
    });

    test('numeric values', () {
      final g = guard();
      final schema = Dg.enumOf([1, 2, 3]);
      expect(g.safeParse(schema, 2).data, 2);
      expect(g.safeParse(schema, '2').data, 2);
      expect(g.safeParse(schema, 4).ok, isFalse);
      expect(schema.describe(), 'enum(1|2|3)');
    });
  });

  group('Dg.literal', () {
    test('numbers, booleans, strings and null', () {
      final g = guard();
      expect(g.safeParse(Dg.literal(2), 2.0).issues, isEmpty);
      expect(g.safeParse(Dg.literal(2), '2').data, 2);
      expect(g.safeParse(Dg.literal(true), 'yes').data, isTrue);
      expect(g.safeParse(Dg.literal(true), false).ok, isFalse);
      expect(g.safeParse(Dg.literal('v1'), 'v2').ok, isFalse);
      expect(g.safeParse(Dg.literal('1'), 1).data, '1');
      expect(g.safeParse(Dg.literal(null), null).ok, isTrue);
    });
  });

  group('Dg.list and Dg.map', () {
    test('lists are typed, wrap single values and turn null into []', () {
      final g = guard();
      final r = g.safeParse(Dg.list(Dg.integer()), ['1', 2]);
      expect(r.data, isA<List<int>>());
      expect(r.data, [1, 2]);
      expect(g.safeParse(Dg.list(Dg.integer()), 7).data, [7]);
      expect(g.safeParse(Dg.list(Dg.integer()), null).data, isEmpty);
      expect(g.safeParse(Dg.list(Dg.integer(), coerce: false), 7).ok, isFalse);
    });

    test('maps are typed and parse every value', () {
      final r = guard().safeParse(Dg.map(Dg.boolean()), {'a': 'yes', 'b': 0});
      expect(r.data, isA<Map<String, bool>>());
      expect(r.data, {'a': true, 'b': false});
      expect(guard().safeParse(Dg.map(Dg.boolean()), [1]).ok, isFalse);
    });

    test('defaults are copied, never shared', () {
      final schema = Dg.list(Dg.string(), defaultValue: const ['a']);
      final first = guard().safeParse(schema, null).data..add('b');
      expect(first, ['a', 'b']);
      final obj = Dg.object<Map<String, Object?>>(
        'X',
        {
          'tags': Dg.list(Dg.string(), defaultValue: const ['a'])
        },
      );
      final a = guard().safeParse(obj, <String, Object?>{}).data['tags']!
          as List<String>;
      a.add('changed');
      expect(guard().safeParse(obj, <String, Object?>{}).data['tags'], ['a']);
    });
  });

  group('Dg.union, Dg.any and Dg.custom', () {
    test('union prefers an exact match over coercion', () {
      final g = guard();
      final schema = Dg.union<Object>([Dg.integer(), Dg.boolean()]);
      expect(g.safeParse(schema, true).data, isTrue);
      expect(g.safeParse(schema, '7').data, 7);
      expect(kinds(g.safeParse(schema, '7')), ['coerced']);
      expect(g.safeParse(schema, <Object?>[]).ok, isFalse);
      expect(g.safeParse(schema, <Object?>[]).data, 0);
    });

    test('any keeps every value except a missing one', () {
      final obj = Dg.object<Map<String, Object?>>('X', {'meta': Dg.any()});
      expect(guard().safeParse(obj, {'meta': null}).ok, isTrue);
      expect(kinds(guard().safeParse(obj, <String, Object?>{})), ['missing']);
    });

    test('custom parsers that throw make the value invalid', () {
      final cents =
          Dg.custom<int>((v) => ((v! as num) * 100).round(), empty: 0);
      expect(guard().safeParse(cents, 1.25).data, 125);
      final r = guard().safeParse(cents, 'x');
      expect(r.ok, isFalse);
      expect(r.data, 0);
      expect(
          r.issues.single.message, contains('Invalid <root>: expected custom'));
      final nullable = guard().safeParse(Dg.custom<int?>((v) => throw 'no'), 1);
      expect(nullable.data, isNull);
      expect(nullable.issues.single.message, contains('(no)'));
    });

    test('a non-nullable custom type needs an empty value', () {
      expect(() => Dg.custom<int>((v) => 1), throwsArgumentError);
      expect(Dg.custom<int>((v) => 1, defaultValue: 0), isA<DgCustom<int>>());
    });
  });

  group('shared options', () {
    test('transform and validate run after conversion; throwing marks invalid',
        () {
      final g = guard();
      final trimmed = Dg.string(transform: (s) => s.trim().toLowerCase());
      expect(g.safeParse(trimmed, '  A@B.C ').data, 'a@b.c');
      final email = Dg.string(validate: (s) => s.contains('@'));
      expect(g.safeParse(email, 'nope').issues.single.message,
          contains('validate() returned false'));
      final throwing =
          Dg.string(transform: (_) => throw const FormatException('bad'));
      expect(g.safeParse(throwing, 'x').issues.single.message,
          contains('transform threw: bad'));
      final throwingValidate =
          Dg.integer(validate: (_) => throw StateError('boom'));
      expect(g.safeParse(throwingValidate, 1).issues.single.message,
          contains('validate threw'));
    });

    test('defaultValue, optional and nullable', () {
      final obj = Dg.object<Map<String, Object?>>('X', {
        'a': Dg.string(defaultValue: 'A'),
        'b': Dg.string(optional: true),
        'c': Dg.string(nullable: true),
        'd': Dg.string(optional: true, defaultValue: 'D'),
      });
      final r = guard().safeParse(obj, {'c': null});
      expect(r.data, {'a': 'A', 'c': null, 'd': 'D'});
      expect(kinds(r), ['defaulted']);
      expect(r.ok, isTrue);
    });

    test('field aliases are tried before normalisation', () {
      final obj = Dg.object<Map<String, Object?>>('X', {
        'email': Dg.string(aliases: ['mail'])
      });
      final r = guard().safeParse(obj, {'MAIL': 'norm', 'mail': 'alias'});
      expect(r.data['email'], 'alias');
      expect(kinds(r), ['aliased']);
    });
  });

  group('typed models with build', () {
    test('build receives canonical values and returns your class', () {
      final r = guard().safeParse(userSchema, {
        'ID': '7',
        'mail': 'ada@example.com',
        'role': 'ADMIN',
        'tags': 'solo',
        'address': {'City': 'Paris'},
        'score': '4.5',
      });
      final user = r.data;
      expect(user, isA<User>());
      expect(user.id, 7);
      expect(user.email, 'ada@example.com');
      expect(user.role, Role.admin);
      expect(user.tags, ['solo']);
      expect(user.address.city, 'Paris');
      expect(user.address.country, 'US');
      expect(user.nickname, isNull);
      expect(user.score, 4.5);
      expect(r.ok, isTrue);
    });

    test('missing and invalid data still builds a usable model', () {
      final r = guard().safeParse(userSchema, 'not an object');
      expect(r.ok, isFalse);
      expect(r.data.id, 0);
      expect(r.data.email, '');
      expect(r.data.role, Role.viewer);
      expect(r.data.tags, isEmpty);
      expect(r.data.address.country, 'US');
    });

    test('lists of models are typed', () {
      final schema = Dg.list(addressSchema);
      final r = guard().safeParse(schema, [
        {'city': 'Oslo', 'country': 'NO'},
        {'CITY': 'Lima'},
      ]);
      expect(r.data, isA<List<Address>>());
      expect(
          r.data.map((a) => '${a.city}/${a.country}'), ['Oslo/NO', 'Lima/US']);
    });

    test('getters reject undeclared names and impossible types', () {
      final bad = Dg.object<String>('Bad', {'a': Dg.string()},
          build: (f) => f.string('b'));
      expect(() => guard().safeParse(bad, {'a': 'x'}), throwsArgumentError);
      final wrongType = Dg.object<int>('Bad', {'a': Dg.string()},
          build: (f) => f.integer('a'));
      expect(
          () => guard().safeParse(wrongType, {'a': 'x'}), throwsArgumentError);
    });

    test('DgFields getters', () {
      late DgFields fields;
      final schema = Dg.object<int>(
        'F',
        {
          'n': Dg.number(optional: true),
          'i': Dg.integer(),
          'b': Dg.boolean(),
          'd': Dg.date(optional: true),
          'm': Dg.map(Dg.integer()),
          'l': Dg.list(Dg.string(), optional: true),
        },
        build: (f) {
          fields = f;
          return 0;
        },
      );
      guard().safeParse(schema, {
        'n': 3,
        'i': 4,
        'b': 'yes',
        'm': {'x': '1'}
      });
      expect(fields.number('n'), 3.0);
      expect(fields.integerOrNull('i'), 4);
      expect(fields.boolean('b'), isTrue);
      expect(fields.dateOrNull('d'), isNull);
      expect(fields.date('d'), DateTime.utc(1970));
      expect(fields.map<int>('m'), {'x': 1});
      expect(fields.listOrNull<String>('l'), isNull);
      expect(fields.list<String>('l'), isEmpty);
      expect(fields.has('d'), isFalse);
      expect(fields.toMap().keys, ['n', 'i', 'b', 'm']);
    });

    test('Dg.object<T> without build must be a Map type', () {
      expect(() => Dg.object<User>('User', {}), throwsArgumentError);
      expect(Dg.object<Map<String, Object?>>('X', {}),
          isA<DgObject<Map<String, Object?>>>());
    });
  });

  test('cyclic input is reported, not followed forever', () {
    final node = <String, Object?>{'name': 'a'};
    node['next'] = node;
    final schema = Dg.map(Dg.any());
    final cyclic = Dg.object<Map<String, Object?>>('Node', {
      'next': Dg.object('Node2', {'next': schema})
    });
    final r = guard().safeParse(cyclic, node);
    expect(r.issues.map((i) => i.message).join(), contains('cyclic reference'));
  });
}
