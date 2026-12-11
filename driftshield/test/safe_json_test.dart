import 'package:driftshield/driftshield.dart';
import 'package:test/test.dart';

void main() {
  test('reads with key resolution and coercion, never throws', () {
    final json = SafeJson({
      'ID': '42',
      'email_address': 'a@b.c',
      'active': 'yes',
      'score': '4.5',
      'createdAt': '2024-01-15T10:30:00Z',
      'tags': 'solo',
    });
    expect(json.integer('id'), 42);
    expect(json.string('emailAddress'), 'a@b.c');
    expect(json.boolean('active'), isTrue);
    expect(json.number('score'), 4.5);
    expect(json.date('createdAt'), DateTime.utc(2024, 1, 15, 10, 30));
    expect(json.list('tags', Dg.string()), ['solo']);
    expect(json.issues.map((i) => i.kind.wireName), [
      'normalized', 'coerced', // id
      'normalized', // emailAddress
      'coerced', // active
      'coerced', // score
      'coerced', // tags
    ]);
  });

  test('fallbacks for missing and invalid values', () {
    final json = SafeJson({'age': 'old', 'when': 'never'});
    expect(json.string('name', fallback: 'anon'), 'anon');
    expect(json.integer('age', fallback: -1), -1);
    expect(json.number('missing'), 0);
    expect(json.boolean('missing'), isFalse);
    expect(json.date('when'), isNull);
    expect(json.date('absent'), isNull);
    expect(
        json.date('absent', fallback: DateTime.utc(2000)), DateTime.utc(2000));
    expect(json.list('none', Dg.integer()), isEmpty);
    expect(json.issues.map((i) => '${i.path}:${i.kind.wireName}'), [
      'name:defaulted',
      'age:invalid',
      'missing:defaulted',
      'missing:defaulted',
      'when:invalid',
      'absent:defaulted',
      'none:defaulted',
    ]);
  });

  test('aliases, has and raw', () {
    final json = SafeJson({'mail': 'x'});
    expect(json.string('emailAddress', aliases: ['mail']), 'x');
    expect(json.has('emailAddress', aliases: ['mail']), isTrue);
    expect(json.has('emailAddress'), isFalse);
    expect(json.raw('emailAddress', aliases: ['mail']), 'x');
  });

  test(
      'nested objects and lists of objects share one issue list with full paths',
      () {
    final json = SafeJson({
      'Address': {'City': 'Paris', 'zip': 75001},
      'items': [
        {'SKU': 'A', 'qty': '2'},
        'oops',
        {'sku': 'B'},
      ],
      'single': {'sku': 'C'},
      'broken': 5,
    });
    final address = json.object('address');
    expect(address.string('city'), 'Paris');
    expect(address.string('zip'), '75001');
    final items = json.objects(
        'items', (i) => '${i.string('sku')}x${i.integer('qty', fallback: 1)}');
    expect(items, ['Ax2', 'Bx1']);
    expect(json.objects('single', (i) => i.string('sku')), ['C']);
    expect(json.objects('broken', (i) => i.string('sku')), isEmpty);
    expect(json.objects('absent', (i) => i.string('sku')), isEmpty);
    expect(json.object('broken').string('x', fallback: '-'), '-');

    final paths =
        json.issues.map((i) => '${i.path}:${i.kind.wireName}').toList();
    expect(
        paths,
        containsAll([
          'address.city:normalized',
          'address.zip:coerced',
          'items[0].sku:normalized',
          'items[1]:invalid',
          'items[2].qty:defaulted',
          'single:coerced',
          'broken:invalid'
        ]));
  });

  test('a non-map root is reported and read as {}', () {
    final json = SafeJson('nope');
    expect(json.string('x'), '');
    expect(json.issues.first.kind, DgIssueKind.invalid);
    expect(json.issues.first.path, '');
  });

  test('reports to a guard and uses its runtime aliases under the given name',
      () {
    final reported = <String>[];
    final guard = DriftShield(
      mode: DgMode.safe,
      onDrift: (i, c) =>
          reported.add('${c.schemaName}:${i.path}:${i.kind.wireName}:${c.url}'),
    )..registerAliases({
        'User.emailAddress': ['contact']
      });
    final json =
        SafeJson({'contact': 'x'}, name: 'User', guard: guard, url: '/me');
    expect(json.string('emailAddress'), 'x');
    expect(reported, ['User:emailAddress:runtime_alias:/me']);
  });
}
