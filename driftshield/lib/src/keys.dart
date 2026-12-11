final RegExp _separators = RegExp(r'[\s_.\-]');

/// Canonical form of a key: lower-case, with `_`, `-`, `.` and whitespace removed.
/// `emailAddress`, `email_address` and `email-address` all become `emailaddress`.
///
/// Unlike the TypeScript implementation this does not apply Unicode NFKC first: Dart has no
/// built-in normaliser. Keys that differ only by compatibility forms (full-width letters such
/// as `ｅｍａｉｌ`) are therefore not matched. Declare an alias for those.
String normalizeKey(String key) =>
    key.toLowerCase().replaceAll(_separators, '');

/// Which resolution step found a key.
enum ResolveVia { exact, alias, normalized, runtime }

/// Result of resolving a field name against an object's keys.
final class ResolvedKey {
  const ResolvedKey(this.key, this.via, this.candidates);

  /// The raw key that was chosen.
  final String key;
  final ResolveVia via;

  /// Every raw key that matched at the winning step, in object key order.
  /// More than one means ambiguity.
  final List<String> candidates;

  @override
  String toString() => 'ResolvedKey($key, ${via.name}, $candidates)';
}

/// Looks up fields in one fixed object. The normalised-key index is built at most once, and
/// only when a field is not found by exact key or declared alias.
final class KeyLookup {
  KeyLookup(this._object) : _keys = _object.keys.toList(growable: false);

  final Map<String, Object?> _object;
  final List<String> _keys;
  Map<String, List<String>>? _index;

  /// Resolves [field]: exact key, then [aliases], then normalised match, then
  /// [runtimeAliases]. Keys in [reserved] (exact names of other fields) are never taken by the
  /// later steps.
  ResolvedKey? resolve(
    String field, {
    List<String> aliases = const [],
    List<String> runtimeAliases = const [],
    Set<String>? reserved,
  }) {
    if (_object.containsKey(field)) {
      return ResolvedKey(field, ResolveVia.exact, [field]);
    }
    bool free(String k) => reserved == null || !reserved.contains(k);
    ResolvedKey? found(ResolveVia via, List<String> candidates) =>
        candidates.isEmpty
            ? null
            : ResolvedKey(candidates.first, via, candidates);
    List<String> byList(List<String> list) => list.isEmpty
        ? const []
        : _keys.where((k) => list.contains(k) && free(k)).toList();

    final aliased = found(ResolveVia.alias, byList(aliases));
    if (aliased != null) return aliased;

    final index = _index ??= () {
      final map = <String, List<String>>{};
      for (final k in _keys) {
        (map[normalizeKey(k)] ??= []).add(k);
      }
      return map;
    }();
    final targets = {field, ...aliases}.map(normalizeKey).toSet();
    final hits = <String>{};
    for (final t in targets) {
      for (final k in index[t] ?? const <String>[]) {
        if (free(k)) hits.add(k);
      }
    }
    final normalized = found(
      ResolveVia.normalized,
      targets.length == 1 ? hits.toList() : _keys.where(hits.contains).toList(),
    );
    if (normalized != null) return normalized;

    return found(ResolveVia.runtime, byList(runtimeAliases));
  }
}

/// Finds which key of [object] holds [fieldName]: exact key, then [aliases], then a normalised
/// match, then [runtimeAliases]. Null when nothing matches.
ResolvedKey? resolveKey(
  Map<String, Object?> object,
  String fieldName, {
  List<String> aliases = const [],
  List<String> runtimeAliases = const [],
}) =>
    KeyLookup(object)
        .resolve(fieldName, aliases: aliases, runtimeAliases: runtimeAliases);

/// Key styles for `DriftShield.serialize`.
enum DgKeyStyle {
  /// `emailAddress`
  camel,

  /// `email_address`
  snake,

  /// `email-address`
  kebab,

  /// The field names as declared in the schema.
  asDeclared,

  /// The raw keys last received for each field, falling back to the declared name.
  asReceived,
}

/// Converts a declared key to camelCase, snake_case or kebab-case.
String toKeyStyle(String key, DgKeyStyle style) {
  final words = key
      .replaceAllMapped(RegExp(r'([a-z\d])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(
          RegExp(r'([A-Z]+)([A-Z][a-z])'), (m) => '${m[1]} ${m[2]}')
      .split(RegExp(r'[\s_.\-]+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w.toLowerCase())
      .toList();
  switch (style) {
    case DgKeyStyle.snake:
      return words.join('_');
    case DgKeyStyle.kebab:
      return words.join('-');
    case DgKeyStyle.camel:
      return [
        for (var i = 0; i < words.length; i++)
          i == 0 ? words[i] : words[i][0].toUpperCase() + words[i].substring(1),
      ].join();
    case DgKeyStyle.asDeclared:
    case DgKeyStyle.asReceived:
      return key;
  }
}
