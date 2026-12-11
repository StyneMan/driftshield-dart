import 'keys.dart';
import 'parse.dart' show absent;
import 'schema.dart';

bool _fits(DgSchema<Object?> s, Object? v) {
  switch (s) {
    case DgObject():
      return v is Map || s.accepts(v);
    case DgMap():
      return v is Map;
    case DgList():
      return v is List;
    case DgDate():
      return v is DateTime;
    case DgString():
      return v is String;
    case DgNumber():
    case DgInteger():
      return v is num;
    case DgBoolean():
      return v is bool;
    case DgEnum():
      return s.values.contains(v);
    case DgLiteral():
      return v == s.value;
    case DgUnion():
    case DgAny():
    case DgCustom():
      return true;
  }
}

/// Converts a parsed value back to JSON-compatible wire data: dates become ISO-8601 UTC
/// strings, Dart enums their `name`, model classes their fields, and object keys follow
/// [style].
Object? serializeValue(
  DgSchema<Object?> s,
  Object? v,
  DgKeyStyle style,
  Expando<Map<String, String>> seenKeys,
) {
  if (v == null) return null;
  switch (s) {
    case DgDate():
      return v is DateTime ? v.toUtc().toIso8601String() : v;
    case DgEnum():
      return v is Enum ? v.name : v;
    case DgList():
      return v is List
          ? [for (final x in v) serializeValue(s.item, x, style, seenKeys)]
          : v;
    case DgMap():
      if (v is! Map) return v;
      return {
        for (final e in v.entries)
          '${e.key}': serializeValue(s.value, e.value, style, seenKeys),
      };
    case DgObject():
      final values = s.fieldsOf(v);
      final received = seenKeys[s];
      final out = <String, Object?>{};
      for (final MapEntry(key: f, value: fs) in s.fields.entries) {
        if (!values.containsKey(f) || identical(values[f], absent)) continue;
        final key = switch (style) {
          DgKeyStyle.asDeclared => f,
          DgKeyStyle.asReceived => received?[f] ?? f,
          _ => toKeyStyle(f, style),
        };
        out[key] = serializeValue(fs, values[f], style, seenKeys);
      }
      return out;
    case DgUnion():
      final DgSchema<Object?> member =
          s.members.where((m) => _fits(m, v)).firstOrNull ?? s.members.first;
      return serializeValue(member, v, style, seenKeys);
    case DgString():
    case DgNumber():
    case DgInteger():
    case DgBoolean():
    case DgLiteral():
    case DgAny():
    case DgCustom():
      return v;
  }
}
