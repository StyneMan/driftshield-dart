/// Runtime type name used in issues, matching the TypeScript implementation:
/// `null`, `array`, `date`, `object`, `string`, `number`, `boolean`.
String typeOf(Object? v) {
  if (v == null) return 'null';
  if (v is List) return 'array';
  if (v is DateTime) return 'date';
  if (v is Map) return 'object';
  if (v is String) return 'string';
  if (v is num) return 'number';
  if (v is bool) return 'boolean';
  if (v is Function) return 'function';
  return 'object';
}

/// Joins an object path segment: `a` + `b` -> `a.b`.
String joinPath(String path, String key) => path.isEmpty ? key : '$path.$key';

/// `<root>` for the empty path, used in messages.
String at(String path) => path.isEmpty ? '<root>' : path;

/// Formats a number like JavaScript's `String(n)`, so coerced strings match other
/// implementations: `5.0` becomes `"5"`, not `"5.0"`.
String jsNumberString(num n) {
  if (n is double &&
      n.isFinite &&
      n == n.truncateToDouble() &&
      n.abs() < 1e21) {
    return n.toInt().toString();
  }
  return n.toString();
}

/// String form of a JSON scalar as JavaScript's `String()` would print it.
String jsString(Object? v) => v is num ? jsNumberString(v) : '$v';

/// A JSON object as a string-keyed map, or null for anything that is not a map.
Map<String, Object?>? asObject(Object? v) {
  if (v is Map<String, Object?>) return v;
  if (v is Map) return {for (final e in v.entries) '${e.key}': e.value};
  return null;
}

/// Message of a thrown value.
String errorMessage(Object e) {
  if (e is FormatException) return e.message;
  if (e is StateError) return e.message;
  if (e is ArgumentError && e.message != null) return '${e.message}';
  final text = e.toString();
  for (final prefix in [
    'Exception: ',
    'Bad state: ',
    'Invalid argument(s): '
  ]) {
    if (text.startsWith(prefix)) return text.substring(prefix.length);
  }
  return text;
}

/// JSON-style rendering for messages (`"x"`, `2`, `null`).
String jsonish(Object? v) => v is String ? '"$v"' : jsString(v);
