// Runs the language-neutral conformance suite in conformance/cases.json, as described in
// conformance/README.md.
import 'dart:convert';
import 'dart:io';

import 'package:driftshield/driftshield.dart';
import 'package:test/test.dart';

import 'reference_schemas.dart';

/// Tags for capabilities this implementation does not have (see conformance/README.md).
const unsupportedTags = {'nfkc'};

final _file = File('../conformance/cases.json');

/// Converts parsed data to the JSON the suite compares against: dates as ISO-8601 UTC with
/// milliseconds.
Object? toJsonData(Object? v) {
  if (v is DateTime) {
    final iso = v.toUtc().toIso8601String();
    // Dart prints microseconds when present; the suite uses milliseconds.
    return iso.length > 24 ? '${iso.substring(0, 23)}Z' : iso;
  }
  if (v is List) return [for (final x in v) toJsonData(x)];
  if (v is Map) {
    return {for (final e in v.entries) '${e.key}': toJsonData(e.value)};
  }
  return v;
}

DgMode modeOf(String? name) => switch (name) {
      null || 'safe' => DgMode.safe,
      'strict' => DgMode.strict,
      'report-only' => DgMode.reportOnly,
      _ => throw ArgumentError('Unknown mode $name'),
    };

void main() {
  final suite = jsonDecode(_file.readAsStringSync()) as Map<String, Object?>;
  final cases = (suite['cases']! as List).cast<Map<String, Object?>>();

  test('the suite has its cases and unique names', () {
    expect(cases.length, greaterThanOrEqualTo(40));
    expect(cases.map((c) => c['name']).toSet().length, cases.length);
  });

  test('only cases tagged with an unsupported capability are skipped', () {
    final skipped = cases.where((c) =>
        ((c['tags'] as List?) ?? const []).any(unsupportedTags.contains));
    expect(skipped.map((c) => c['name']),
        ['drift: full-width key is NFKC-normalised']);
  });

  group('conformance', () {
    for (final c in cases) {
      final name = c['name']! as String;
      final tags = ((c['tags'] as List?) ?? const []).cast<String>();
      final missing = tags.where(unsupportedTags.contains).toList();

      test(name, skip: missing.isEmpty ? false : 'needs ${missing.join(', ')}',
          () {
        final options =
            (c['options'] as Map?)?.cast<String, Object?>() ?? const {};
        final guard = DriftShield(
          mode: modeOf(options['mode'] as String?),
          reportUnknownKeys: options['reportUnknownKeys'] as bool? ?? false,
          coerce: options['coerce'] as bool? ?? true,
        );
        final runtime = (c['runtimeAliases'] as Map?)?.map(
          (k, v) => MapEntry('$k', (v as List).cast<String>()),
        );
        if (runtime != null) guard.registerAliases(runtime);

        final result =
            guard.safeParse(referenceSchemas[c['schema']]!, c['input']);
        final expected = c['expected']! as Map<String, Object?>;

        expect(result.ok, expected['ok'], reason: 'ok');
        expect(toJsonData(result.data), expected['data'], reason: 'data');
        final kinds = result.issues.map((i) => i.kind.wireName).toList()
          ..sort();
        final want = (expected['issueKinds']! as List).cast<String>().toList()
          ..sort();
        expect(kinds, want, reason: 'issue kinds; issues: ${result.issues}');
      });
    }
  });
}
