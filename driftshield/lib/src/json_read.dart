import 'guard.dart';
import 'issue.dart';
import 'keys.dart';
import 'util.dart';

/// The `readValue` signature of json_annotation's `@JsonKey`: `Object? Function(Map, String)`.
typedef DgReadValue = Object? Function(Map<dynamic, dynamic> json, String key);

/// A `@JsonKey(readValue: ...)` function that finds a field whose key was renamed:
/// exact key first, then a normalised match (`email_address`, `EmailAddress`, ...).
///
/// ```dart
/// @JsonSerializable()
/// class User {
///   User(this.emailAddress);
///   @JsonKey(readValue: dgRead)
///   final String emailAddress;
///   factory User.fromJson(Map<String, dynamic> json) => _$UserFromJson(json);
/// }
/// ```
///
/// It resolves keys only; the generated code still decodes the value. Use `SafeJson` or a
/// `Dg` schema when values can also change type.
Object? dgRead(Map<dynamic, dynamic> json, String key) =>
    _read(json, key, const [], null, null);

/// Builds a `readValue` function with extra [aliases], reporting renamed keys to [guard] under
/// [schemaName].
///
/// `@JsonKey` needs a top-level function or static method (annotations must be constant), so
/// wrap it once:
///
/// ```dart
/// final _readEmail = dgReadWith(aliases: ['mail', 'mail_addr']);
/// Object? readEmail(Map json, String key) => _readEmail(json, key);
///
/// @JsonKey(readValue: readEmail)
/// final String emailAddress;
/// ```
DgReadValue dgReadWith({
  List<String> aliases = const [],
  DriftShield? guard,
  String schemaName = 'json',
}) =>
    (json, key) => _read(json, key, aliases, guard, schemaName);

Object? _read(
  Map<dynamic, dynamic> json,
  String key,
  List<String> aliases,
  DriftShield? guard,
  String? schemaName,
) {
  final map = asObject(json)!;
  final r = KeyLookup(map).resolve(key, aliases: aliases);
  if (r == null) return null;
  if (guard != null && r.via != ResolveVia.exact) {
    guard.report(
      [
        DgIssue(
          path: key,
          kind: r.via == ResolveVia.alias
              ? DgIssueKind.aliased
              : DgIssueKind.normalized,
          receivedKey: r.key,
          message: 'Read $key from key "${r.key}" (${r.via.name})',
        ),
      ],
      DgContext(schemaName: schemaName ?? 'json'),
    );
  }
  return map[r.key];
}
