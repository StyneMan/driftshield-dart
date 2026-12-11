import 'guard.dart';
import 'issue.dart';
import 'keys.dart';
import 'parse.dart';
import 'schema.dart';
import 'util.dart';

final class _Sink {
  _Sink(this.guard, this.name, this.url);

  final DriftShield? guard;
  final String name;
  final String? url;
  final List<DgIssue> issues = [];

  void add(List<DgIssue> found) {
    if (found.isEmpty) return;
    issues.addAll(found);
    guard?.report(found, DgContext(schemaName: name, url: url));
  }
}

/// A lightweight, never-throwing reader for code that already works with decoded JSON maps.
///
/// ```dart
/// final json = SafeJson(jsonDecode(body), name: 'User');
/// final user = User(
///   id: json.integer('id'),
///   email: json.string('emailAddress', aliases: ['mail']),
/// );
/// if (json.issues.isNotEmpty) log(json.issues);
/// ```
///
/// Keys resolve like schema fields: exact key, `aliases`, normalised key (`email_address`,
/// `EmailAddress` ...), then the guard's runtime aliases for `"<name>.<key>"`. Values are
/// coerced like schema fields. Problems never throw: they give the fallback and are collected
/// in [issues] (and reported to the guard's `onDrift` when a [guard] is given).
final class SafeJson {
  /// Wraps decoded [json]. Anything other than a map is recorded as an invalid root and read
  /// as `{}`.
  factory SafeJson(Object? json,
      {String? name, DriftShield? guard, String? url}) {
    final sink = _Sink(guard, name ?? 'SafeJson', url);
    final map = asObject(json);
    if (map == null) {
      sink.add([
        DgIssue(
          path: '',
          kind: DgIssueKind.invalid,
          expected: 'object',
          receivedType: typeOf(json),
          message: 'Invalid <root>: expected object, received ${typeOf(json)}',
        ),
      ]);
    }
    return SafeJson._(map ?? const {}, '', sink);
  }

  SafeJson._(this.json, this._path, this._sink) : _lookup = KeyLookup(json);

  /// The underlying map.
  final Map<String, Object?> json;
  final String _path;
  final _Sink _sink;
  final KeyLookup _lookup;

  /// Every issue found by this reader and the readers created from it, in read order.
  List<DgIssue> get issues => List.unmodifiable(_sink.issues);

  /// Whether the key resolves (by any step) to a value.
  bool has(String key, {List<String> aliases = const []}) =>
      _resolve(key, aliases, record: false) != null;

  /// The raw value for [key] after key resolution, or null.
  Object? raw(String key, {List<String> aliases = const []}) {
    final r = _resolve(key, aliases, record: false);
    return r == null ? null : json[r.key];
  }

  ResolvedKey? _resolve(String key, List<String> aliases,
      {required bool record}) {
    final guard = _sink.guard;
    final runtime = guard?.aliases['${_sink.name}.$key'] ?? const <String>[];
    final r = _lookup.resolve(key, aliases: aliases, runtimeAliases: runtime);
    if (r == null || !record) return r;
    final path = joinPath(_path, key);
    final kind = switch (r.via) {
      ResolveVia.exact => null,
      ResolveVia.alias => DgIssueKind.aliased,
      ResolveVia.normalized => DgIssueKind.normalized,
      ResolveVia.runtime => DgIssueKind.runtimeAlias,
    };
    _sink.add([
      if (kind != null)
        DgIssue(
          path: path,
          kind: kind,
          receivedKey: r.key,
          message: 'Read $path from key "${r.key}" (${r.via.name})',
        ),
      if (r.candidates.length > 1)
        DgIssue(
          path: path,
          kind: DgIssueKind.ambiguous,
          receivedKey: r.key,
          message:
              'Keys ${r.candidates.map((k) => '"$k"').join(', ')} all match $path; '
              'used "${r.key}"',
        ),
    ]);
    return r;
  }

  /// Resolves [key] and parses its value with [schema].
  T read<T>(String key, DgSchema<T> schema) {
    final r = _resolve(key, schema.aliases, record: true);
    final st = ParseState(
      reportOnly: false,
      coerce: _sink.guard?.coerce ?? true,
      reportUnknownKeys: false,
      aliases: _sink.guard?.aliases ?? const {},
      seenKeys: Expando(),
    );
    final out = parseField(
        schema, r == null ? absent : json[r.key], joinPath(_path, key), st);
    _sink.add(st.issues);
    if (out is T) return out;
    return strictEmpty(schema) as T;
  }

  String string(String key,
          {List<String> aliases = const [], String fallback = ''}) =>
      read(key, Dg.string(aliases: aliases, defaultValue: fallback));

  int integer(String key,
          {List<String> aliases = const [], int fallback = 0}) =>
      read(key, Dg.integer(aliases: aliases, defaultValue: fallback));

  double number(String key,
          {List<String> aliases = const [], double fallback = 0}) =>
      read(key, Dg.number(aliases: aliases, defaultValue: fallback));

  bool boolean(String key,
          {List<String> aliases = const [], bool fallback = false}) =>
      read(key, Dg.boolean(aliases: aliases, defaultValue: fallback));

  /// A UTC date, or [fallback] (null by default) when missing or unparseable.
  DateTime? date(String key,
      {List<String> aliases = const [], DateTime? fallback}) {
    final r = _resolve(key, aliases, record: false);
    if (r == null && fallback == null) return null;
    final before = _sink.issues.length;
    final value =
        read<DateTime>(key, Dg.date(aliases: aliases, defaultValue: fallback));
    final path = joinPath(_path, key);
    final failed = _sink.issues
        .skip(before)
        .any((i) => i.path == path && i.kind == DgIssueKind.invalid);
    return failed ? fallback : value;
  }

  /// A list whose items are parsed with [item]: `json.list('tags', Dg.string())`.
  /// A single value is wrapped; null or a missing key gives `[]`.
  List<T> list<T>(String key, DgSchema<T> item,
          {List<String> aliases = const []}) =>
      read(key, Dg.list<T>(item, aliases: aliases, defaultValue: <T>[]));

  /// A nested object. A missing or non-object value gives a reader over `{}`, so every read
  /// from it returns its fallback.
  SafeJson object(String key, {List<String> aliases = const []}) {
    final path = joinPath(_path, key);
    final r = _resolve(key, aliases, record: true);
    final value = r == null ? null : json[r.key];
    final map = asObject(value);
    if (map == null && r != null && value != null) {
      _sink.add([
        DgIssue(
          path: path,
          kind: DgIssueKind.invalid,
          expected: 'object',
          receivedType: typeOf(value),
          message: 'Invalid $path: expected object, received ${typeOf(value)}',
        ),
      ]);
    }
    return SafeJson._(map ?? const {}, path, _sink);
  }

  /// A list of objects, each read with [read]: `json.objects('items', Item.fromSafeJson)`.
  /// A single object is wrapped; non-object items are skipped and reported.
  List<T> objects<T>(
    String key,
    T Function(SafeJson item) read, {
    List<String> aliases = const [],
  }) {
    final path = joinPath(_path, key);
    final r = _resolve(key, aliases, record: true);
    final value = r == null ? null : json[r.key];
    final List<Object?> items;
    if (value is List) {
      items = value;
    } else if (value is Map) {
      items = [value];
      _sink.add([
        DgIssue(
          path: path,
          kind: DgIssueKind.coerced,
          receivedType: 'object',
          message: 'Coerced $path from object to array',
        ),
      ]);
    } else {
      if (value != null) {
        _sink.add([
          DgIssue(
            path: path,
            kind: DgIssueKind.invalid,
            expected: 'array',
            receivedType: typeOf(value),
            message: 'Invalid $path: expected array, received ${typeOf(value)}',
          ),
        ]);
      }
      return <T>[];
    }
    final out = <T>[];
    for (var i = 0; i < items.length; i++) {
      final map = asObject(items[i]);
      final itemPath = '$path[$i]';
      if (map == null) {
        _sink.add([
          DgIssue(
            path: itemPath,
            kind: DgIssueKind.invalid,
            expected: 'object',
            receivedType: typeOf(items[i]),
            message:
                'Invalid $itemPath: expected object, received ${typeOf(items[i])}',
          ),
        ]);
        continue;
      }
      out.add(read(SafeJson._(map, itemPath, _sink)));
    }
    return out;
  }

  @override
  String toString() => 'SafeJson(${_path.isEmpty ? '<root>' : _path}, $json)';
}
