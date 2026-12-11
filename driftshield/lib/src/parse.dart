import 'issue.dart';
import 'keys.dart';
import 'schema.dart';
import 'util.dart';

/// Marks a value that is not there at all (JavaScript's `undefined`), as opposed to `null`.
/// Never escapes the package: object fields holding it are left out.
const Object absent = _Absent();

final class _Absent {
  const _Absent();
  @override
  String toString() => 'absent';
}

final class _Fail {
  const _Fail();
}

const Object _fail = _Fail();

/// Mutable state for one parse call.
final class ParseState {
  ParseState({
    required this.reportOnly,
    required this.coerce,
    required this.reportUnknownKeys,
    required this.aliases,
    required this.seenKeys,
    this.noCoerce = false,
    Set<Object>? stack,
  }) : stack = stack ?? Set<Object>.identity();

  final List<DgIssue> issues = [];

  /// Set when a required value was missing or invalid with no default.
  bool fatal = false;
  final bool reportOnly;

  /// Guard-level coercion default.
  final bool coerce;

  /// Forces coercion off (first union pass).
  final bool noCoerce;
  final bool reportUnknownKeys;
  final Map<String, List<String>> aliases;

  /// Last raw key seen per declared field, used by `asReceived` serialisation.
  final Expando<Map<String, String>> seenKeys;

  /// Objects currently being parsed, to detect cycles.
  final Set<Object> stack;

  /// Extra detail for the next invalid issue.
  String why = '';

  ParseState _sub({required bool noCoerce}) => ParseState(
        reportOnly: false,
        coerce: coerce,
        reportUnknownKeys: reportUnknownKeys,
        aliases: aliases,
        seenKeys: seenKeys,
        noCoerce: noCoerce,
        stack: stack,
      );
}

final RegExp _numeric =
    RegExp(r'^[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?$', caseSensitive: false);
final RegExp _isoDate = RegExp(
  r'^(\d{4})-(\d\d)-(\d\d)(?:[t ](\d\d):(\d\d)(?::(\d\d)(?:\.(\d{1,9}))?)?(z|[+-]\d\d(?::?\d\d)?)?)?$',
  caseSensitive: false,
);

const Map<ResolveVia, DgIssueKind> _viaKind = {
  ResolveVia.alias: DgIssueKind.aliased,
  ResolveVia.normalized: DgIssueKind.normalized,
  ResolveVia.runtime: DgIssueKind.runtimeAlias,
};

/// The value used when a field is unusable: its default, [absent] if optional, `null` if
/// nullable, otherwise the typed empty value.
Object? emptyOf(DgSchema<Object?> s) {
  if (s.hasDefault) return s.cloneDefault();
  if (s.optional) return absent;
  if (s.nullable) return null;
  return typedEmpty(s);
}

/// The typed empty value of [s], ignoring its options: `""`, `0`, `false`, the epoch, the
/// enum fallback or first value, the literal, `[]`, `{}`, or an object of empty fields.
Object? typedEmpty(DgSchema<Object?> s) {
  switch (s) {
    case DgString():
      return '';
    case DgNumber():
      return 0.0;
    case DgInteger():
      return 0;
    case DgBoolean():
      return false;
    case DgDate():
      return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    case DgEnum():
      return s.fallback ?? s.values.first;
    case DgLiteral():
      return s.value;
    case DgList():
      return s.finish([]);
    case DgMap():
      return s.finish({});
    case DgObject():
      final out = <String, Object?>{};
      for (final MapEntry(:key, :value) in s.fields.entries) {
        final v = emptyOf(value);
        if (!identical(v, absent)) out[key] = v;
      }
      return s.finish(out);
    case DgUnion():
      final v = emptyOf(s.members.first);
      return identical(v, absent) ? null : v;
    case DgCustom():
      return s.empty;
    case DgAny():
      return null;
  }
}

/// [s]'s default, else its typed empty value. Used where a value of the schema's type is
/// required (the root of a parse, typed field getters).
Object? strictEmpty(DgSchema<Object?> s) =>
    s.hasDefault ? s.cloneDefault() : typedEmpty(s);

/// Parses ISO-8601 (`YYYY-MM-DD[THH:mm[:ss[.fff]]][Z|±HH:mm]`). No zone means UTC.
/// Null for malformed text and impossible calendar dates.
DateTime? parseIsoDate(String text) {
  final m = _isoDate.firstMatch(text.trim());
  if (m == null) return null;
  int part(int i) => m[i] == null ? 0 : int.parse(m[i]!);
  final y = part(1),
      mo = part(2),
      da = part(3),
      h = part(4),
      mi = part(5),
      se = part(6);
  final fraction = m[7];
  final ms = fraction == null
      ? 0
      : int.parse(fraction.padRight(3, '0').substring(0, 3));
  if (mo < 1 || mo > 12 || da < 1 || h > 23 || mi > 59 || se > 59) return null;
  final date = DateTime.utc(y, mo, da, h, mi, se, ms);
  if (date.day != da || date.month != mo) return null;
  final zone = m[8];
  if (zone == null || zone.toLowerCase() == 'z') return date;
  final digits = zone.replaceAll(':', '');
  final minutes = int.parse(digits.substring(1, 3)) * 60 +
      (digits.length > 3 ? int.parse(digits.substring(3, 5)) : 0);
  return date
      .subtract(Duration(minutes: zone.startsWith('-') ? -minutes : minutes));
}

double? _toNumber(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  if (!_numeric.hasMatch(t)) return null;
  // Dart rejects "5." and "5.e3", which JavaScript accepts.
  return double.tryParse(t.replaceAllMapped(
      RegExp(r'\.(?=$|e)', caseSensitive: false), (_) => '.0'));
}

bool? _toBool(Object? v) {
  final k = v is String ? v.trim().toLowerCase() : v;
  if (k == true || k == 'true' || k == 'yes' || k == '1' || k == 1) return true;
  if (k == false || k == 'false' || k == 'no' || k == '0' || k == 0) {
    return false;
  }
  return null;
}

bool _coerceOn(DgSchema<Object?> s, ParseState st) =>
    !st.noCoerce && (s.coerce ?? st.coerce);

Object? _invalid(DgSchema<Object?> s, Object? v, String path, ParseState st) {
  final expected = s.describe();
  final receivedType = typeOf(v);
  final why = st.why.isEmpty ? '' : ' (${st.why})';
  st.why = '';
  st.issues.add(DgIssue(
    path: path,
    kind: DgIssueKind.invalid,
    expected: expected,
    receivedType: receivedType,
    message:
        'Invalid ${at(path)}: expected $expected, received $receivedType$why',
  ));
  if (!s.hasDefault && !s.optional) st.fatal = true;
  return st.reportOnly ? v : emptyOf(s);
}

/// Parses [v] (which may be [absent] for a missing value) against [s]. Never throws for any
/// input: conversion failures, throwing transforms, validators and custom parsers all become
/// issues.
Object? parseField(DgSchema<Object?> s, Object? v, String path, ParseState st) {
  if (identical(v, absent)) {
    if (s.hasDefault) {
      if (!s.optional) {
        st.issues.add(DgIssue(
          path: path,
          kind: DgIssueKind.defaulted,
          expected: s.describe(),
          message: 'Missing ${at(path)}, used default',
        ));
      }
      return s.cloneDefault();
    }
    if (s.optional) return absent;
    st.fatal = true;
    st.issues.add(DgIssue(
      path: path,
      kind: DgIssueKind.missing,
      expected: s.describe(),
      message: 'Missing required ${at(path)}',
    ));
    return emptyOf(s);
  }
  if (v == null && s is! DgAny && !(s is DgLiteral && s.value == null)) {
    if (s.nullable) return null;
    if (s is DgList && !s.hasDefault && _coerceOn(s, st)) {
      st.issues.add(DgIssue(
        path: path,
        kind: DgIssueKind.coerced,
        expected: s.describe(),
        receivedType: 'null',
        message: 'Coerced ${at(path)} from null to []',
      ));
      return s.finish([]);
    }
    return _invalid(s, v, path, st);
  }

  var out = _convert(s, v, path, st);
  if (identical(out, _fail)) return _invalid(s, v, path, st);
  try {
    out = s.applyTransform(out);
  } catch (e) {
    st.why = 'transform threw: ${errorMessage(e)}';
    return _invalid(s, v, path, st);
  }
  var passed = false;
  try {
    passed = s.applyValidate(out);
  } catch (e) {
    st.why = 'validate threw: ${errorMessage(e)}';
  }
  if (!passed) {
    if (st.why.isEmpty) st.why = 'validate() returned false';
    return _invalid(s, v, path, st);
  }
  return out;
}

Object? _enter(Object obj, ParseState st, Object? Function() fn) {
  if (st.stack.contains(obj)) {
    st.why = 'cyclic reference';
    return _fail;
  }
  st.stack.add(obj);
  try {
    return fn();
  } finally {
    st.stack.remove(obj);
  }
}

Object? _convert(DgSchema<Object?> s, Object? v, String path, ParseState st) {
  final co = _coerceOn(s, st);
  T coerced<T>(T out) {
    st.issues.add(DgIssue(
      path: path,
      kind: DgIssueKind.coerced,
      expected: s.describe(),
      receivedType: typeOf(v),
      message: 'Coerced ${at(path)} from ${typeOf(v)} to ${s.describe()}',
    ));
    return out;
  }

  switch (s) {
    case DgString():
      if (v is String) return v;
      return co && (v is bool || (v is num && v.isFinite))
          ? coerced(jsString(v))
          : _fail;

    case DgNumber():
    case DgInteger():
      final n = v is num ? v.toDouble() : (co ? _toNumber(v) : null);
      if (n == null || !n.isFinite) return _fail;
      if (s is DgInteger) {
        if (n != n.truncateToDouble()) return _fail;
        if (v is int) return v;
        return v is num ? n.toInt() : coerced(n.toInt());
      }
      return v is num ? n : coerced(n);

    case DgBoolean():
      if (v is bool) return v;
      final b = co ? _toBool(v) : null;
      return b == null ? _fail : coerced(b);

    case DgDate():
      if (v is DateTime) return v.toUtc();
      if (v is String) return parseIsoDate(v) ?? _fail;
      if (co && v is num && v.isFinite) {
        final ms = v > 1e11 ? v : v * 1000;
        try {
          return coerced(
              DateTime.fromMillisecondsSinceEpoch(ms.truncate(), isUtc: true));
        } on RangeError {
          return _fail;
        }
      }
      return _fail;

    case DgEnum():
      for (final x in s.values) {
        if (s.wireValue(x) == v) return x;
      }
      if (co && (v is String || v is num)) {
        final wanted = jsString(v).trim().toLowerCase();
        for (final x in s.values) {
          if (jsString(s.wireValue(x)).toLowerCase() == wanted) {
            return coerced(x);
          }
        }
      }
      final fallback = s.fallback;
      if (fallback == null) return _fail;
      st.issues.add(DgIssue(
        path: path,
        kind: DgIssueKind.invalid,
        expected: s.describe(),
        receivedType: typeOf(v),
        message: 'Unknown value ${jsonish(v)} at ${at(path)}, '
            'used fallback ${jsonish(s.wireValue(fallback))}',
      ));
      return st.reportOnly ? v : fallback;

    case DgLiteral():
      final lit = s.value;
      if (v == lit) return lit;
      if (!co) return _fail;
      final Object? c = lit is num
          ? _toNumber(v)
          : lit is bool
              ? (v is bool ? null : _toBool(v))
              : (lit is String && (v is num || v is bool))
                  ? jsString(v)
                  : null;
      return c != null && c == lit ? coerced(lit) : _fail;

    case DgList():
      if (v is! List && !co) return _fail;
      final List<Object?> arr = v is List ? v : coerced([v]);
      return _enter(arr, st, () {
        final out = <Object?>[];
        for (var i = 0; i < arr.length; i++) {
          final item = parseField(s.item, arr[i], '$path[$i]', st);
          out.add(identical(item, absent) ? null : item);
        }
        return s.finish(out);
      });

    case DgMap():
      final obj = asObject(v);
      if (obj == null) return _fail;
      return _enter(v!, st, () {
        final out = <String, Object?>{};
        for (final MapEntry(:key, :value) in obj.entries) {
          final val = parseField(s.value, value, joinPath(path, key), st);
          if (!identical(val, absent)) out[key] = val;
        }
        return s.finish(out);
      });

    case DgObject():
      final obj = asObject(v);
      if (obj == null) return _fail;
      return _enter(v!, st, () => _parseObject(s, obj, path, st));

    case DgUnion():
      for (final strictPass in [true, false]) {
        if (!strictPass && !co) break;
        for (final member in s.members) {
          final sub = st._sub(noCoerce: strictPass || st.noCoerce);
          final out = parseField(member, v, path, sub);
          if (!sub.fatal &&
              !sub.issues.any((i) =>
                  i.kind == DgIssueKind.invalid ||
                  i.kind == DgIssueKind.missing)) {
            st.issues.addAll(sub.issues);
            return out;
          }
        }
      }
      return _fail;

    case DgCustom():
      try {
        return s.parser(v);
      } catch (e) {
        st.why = errorMessage(e);
        return _fail;
      }

    case DgAny():
      return v;
  }
}

Object? _parseObject(
  DgObject<Object?> s,
  Map<String, Object?> src,
  String path,
  ParseState st,
) {
  final lookup = KeyLookup(src);
  final reserved = s.fields.keys.toSet();
  final used = <String>{};
  final seen = st.seenKeys[s] ??= {};
  final out = <String, Object?>{};

  for (final MapEntry(key: f, value: fs) in s.fields.entries) {
    final p = joinPath(path, f);
    final runtime = s.name == null ? null : st.aliases['${s.name}.$f'];
    final r = lookup.resolve(
      f,
      aliases: fs.aliases,
      runtimeAliases: runtime ?? const [],
      reserved: reserved,
    );
    Object? raw = absent;
    if (r != null) {
      used.add(r.key);
      seen[f] = r.key;
      raw = src[r.key];
      final kind = _viaKind[r.via];
      if (kind != null) {
        st.issues.add(DgIssue(
          path: p,
          kind: kind,
          receivedKey: r.key,
          message: 'Read $p from key "${r.key}" (${r.via.name})',
        ));
      }
      if (r.candidates.length > 1) {
        st.issues.add(DgIssue(
          path: p,
          kind: DgIssueKind.ambiguous,
          receivedKey: r.key,
          message:
              'Keys ${r.candidates.map((k) => '"$k"').join(', ')} all match $p; '
              'used "${r.key}"',
        ));
      }
    }
    final val = parseField(fs, raw, p, st);
    if (!identical(val, absent)) out[f] = val;
  }

  if (s.reportUnknownKeys ?? st.reportUnknownKeys) {
    for (final k in src.keys) {
      if (!used.contains(k)) {
        st.issues.add(DgIssue(
          path: joinPath(path, k),
          kind: DgIssueKind.unknownKey,
          receivedKey: k,
          message: 'Unknown key "$k" at ${at(path)}',
        ));
      }
    }
  }
  return s.finish(out);
}
