import 'issue.dart';
import 'keys.dart';
import 'parse.dart';
import 'schema.dart';
import 'serialize.dart';

/// How a guard reacts to drift.
enum DgMode {
  /// Repair what can be repaired, report everything, never throw.
  safe,

  /// Like [safe], but `parse` throws a [DriftException] on any issue other than `aliased`.
  strict,

  /// Report only: invalid values are kept as received instead of being replaced.
  reportOnly,
}

/// Called with every new drift issue. See [DriftShield.new].
typedef DriftCallback = void Function(DgIssue issue, DgContext context);

/// Optional per-call context for `safeParse` and `parse`.
final class DgParseContext {
  const DgParseContext({this.schemaName, this.url});

  /// Overrides the schema name used for reporting.
  final String? schemaName;

  /// URL the input came from, passed to `onDrift`.
  final String? url;
}

/// The result of `safeParse`. [data] is always usable, even when [ok] is false.
final class DgResult<T> {
  const DgResult({required this.ok, required this.data, required this.issues});

  /// False only when a required value was missing or invalid with no default.
  final bool ok;
  final T data;
  final List<DgIssue> issues;

  @override
  String toString() => 'DgResult(ok: $ok, data: $data, issues: $issues)';
}

/// Aggregated count for one (schemaName, path, kind).
final class DgIssueSummaryEntry {
  DgIssueSummaryEntry({
    required this.schemaName,
    required this.path,
    required this.kind,
    required this.count,
    required this.lastMessage,
  });

  final String schemaName;
  final String path;
  final DgIssueKind kind;
  int count;
  String lastMessage;
}

/// Everything a guard has seen since it was created.
final class DgIssuesSummary {
  const DgIssuesSummary(
      {required this.total, required this.byKind, required this.entries});

  final int total;
  final Map<DgIssueKind, int> byKind;

  /// In the order each (schemaName, path, kind) was first seen.
  final List<DgIssueSummaryEntry> entries;
}

/// Whether `assert` statements run: true in debug builds and `dart test`, false in release.
bool _assertsEnabled() {
  var enabled = false;
  assert(() {
    enabled = true;
    return true;
  }());
  return enabled;
}

/// A configured DriftShield instance: parses API data, reports drift and serialises values
/// back.
final class DriftShield {
  /// - [mode]: defaults to [DgMode.strict] when assertions are enabled (debug builds, tests)
  ///   and [DgMode.safe] otherwise (release builds).
  /// - [onDrift]: called once per unique (schemaName, path, kind) for the lifetime of the
  ///   guard. Exceptions it throws are caught and printed.
  /// - [reportUnknownKeys]: report keys no field consumed as `unknownKey`.
  /// - [coerce]: default coercion for fields without their own `coerce`.
  DriftShield({
    DgMode? mode,
    this.onDrift,
    this.reportUnknownKeys = false,
    this.coerce = true,
  }) : mode = mode ?? defaultMode;

  /// [DgMode.strict] with assertions enabled, [DgMode.safe] otherwise.
  static DgMode get defaultMode =>
      _assertsEnabled() ? DgMode.strict : DgMode.safe;

  final DgMode mode;
  final DriftCallback? onDrift;
  final bool reportUnknownKeys;
  final bool coerce;

  final Map<String, List<String>> _aliases = {};
  final Expando<Map<String, String>> _seenKeys =
      Expando('driftshield.seenKeys');
  final Map<String, DgIssueSummaryEntry> _entries = {};

  /// Runtime aliases keyed by `"Schema.field"`, as registered.
  Map<String, List<String>> get aliases =>
      Map<String, List<String>>.unmodifiable({
        for (final e in _aliases.entries)
          e.key: List<String>.unmodifiable(e.value),
      });

  /// Records [issues] against [context] and calls `onDrift` for each new
  /// (schemaName, path, kind). Used by DriftShield's own helpers (fetching, remote aliases,
  /// HTTP interceptors); apps can report their own issues the same way.
  void report(List<DgIssue> issues, DgContext context) {
    for (final issue in issues) {
      final id =
          '${context.schemaName}\u0000${issue.path}\u0000${issue.kind.wireName}';
      final entry = _entries[id];
      if (entry != null) {
        entry
          ..count += 1
          ..lastMessage = issue.message;
        continue;
      }
      _entries[id] = DgIssueSummaryEntry(
        schemaName: context.schemaName,
        path: issue.path,
        kind: issue.kind,
        count: 1,
        lastMessage: issue.message,
      );
      final callback = onDrift;
      if (callback == null) continue;
      try {
        callback(issue, context);
      } catch (e, stack) {
        // ignore: avoid_print
        print('DriftShield: onDrift threw $e\n$stack');
      }
    }
  }

  /// The name used for reporting: the context's, the object schema's, or "anonymous".
  static String schemaNameOf(DgSchema<Object?> schema,
          [DgParseContext? context]) =>
      context?.schemaName ??
      (schema is DgObject ? schema.name : null) ??
      'anonymous';

  /// Parses [json] (as decoded by `jsonDecode`) without throwing on any input.
  DgResult<T> safeParse<T>(DgSchema<T> schema, Object? json,
      {DgParseContext? context}) {
    final st = ParseState(
      reportOnly: mode == DgMode.reportOnly,
      coerce: coerce,
      reportUnknownKeys: reportUnknownKeys,
      aliases: _aliases,
      seenKeys: _seenKeys,
    );
    final out = parseField(schema, json, '', st);
    final name = schemaNameOf(schema, context);
    report(st.issues, DgContext(schemaName: name, url: context?.url));
    final empty = out is T ? null : strictEmpty(schema);
    final T data = out is T ? out : empty as T;
    return DgResult(
        ok: !st.fatal, data: data, issues: List.unmodifiable(st.issues));
  }

  /// Parses [json] and returns the data. In strict mode throws a [DriftException] on any issue
  /// other than `aliased`.
  T parse<T>(DgSchema<T> schema, Object? json, {DgParseContext? context}) {
    final result = safeParse(schema, json, context: context);
    if (mode == DgMode.strict &&
        result.issues.any((i) => i.kind != DgIssueKind.aliased)) {
      throw DriftException(result.issues,
          schemaName: schemaNameOf(schema, context));
    }
    return result.data;
  }

  /// Converts a parsed value back to JSON-compatible data (for `jsonEncode`).
  Object? serialize<T>(
    DgSchema<T> schema,
    T value, {
    DgKeyStyle keyStyle = DgKeyStyle.asDeclared,
  }) =>
      serializeValue(schema, value, keyStyle, _seenKeys);

  /// Adds runtime aliases keyed by `"SchemaName.field"`. Merges with existing entries.
  void registerAliases(Map<String, List<String>> map) {
    for (final MapEntry(:key, value: list) in map.entries) {
      final merged = _aliases[key] ??= [];
      for (final alias in list) {
        if (!merged.contains(alias)) merged.add(alias);
      }
    }
  }

  /// Removes every runtime alias.
  void clearAliases() => _aliases.clear();

  /// Counts of every issue seen by this guard.
  DgIssuesSummary getIssuesSummary() {
    final list = [
      for (final e in _entries.values)
        DgIssueSummaryEntry(
          schemaName: e.schemaName,
          path: e.path,
          kind: e.kind,
          count: e.count,
          lastMessage: e.lastMessage,
        ),
    ];
    final byKind = <DgIssueKind, int>{};
    var total = 0;
    for (final e in list) {
      byKind[e.kind] = (byKind[e.kind] ?? 0) + e.count;
      total += e.count;
    }
    return DgIssuesSummary(total: total, byKind: byKind, entries: list);
  }
}
