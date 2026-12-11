import 'parse.dart' show strictEmpty;
import 'schema.dart';

/// The resolved field values of one object, passed to `Dg.object(build: ...)`.
///
/// Values are canonical: keys were already resolved (aliases, normalisation, runtime aliases),
/// coerced, defaulted and validated. Getters never fail on data: a missing or unusable value
/// gives the field's default, else its typed empty value (`""`, `0`, `false`, the epoch,
/// `[]`, ...). The `...OrNull` getters give `null` instead.
///
/// Asking for a field the schema does not declare, or with a type that cannot hold it, is a
/// programming error and throws an [ArgumentError].
final class DgFields {
  DgFields(this.schema, Map<String, Object?> values)
      : values = Map.unmodifiable(values);

  final DgObject<Object?> schema;

  /// Field name -> parsed value. Optional fields that were missing are absent.
  final Map<String, Object?> values;

  DgSchema<Object?> _field(String name) {
    final field = schema.fields[name];
    if (field == null) {
      throw ArgumentError.value(
        name,
        'name',
        '${schema.describe()} declares no field "$name" (fields: ${schema.fields.keys.join(', ')})',
      );
    }
    return field;
  }

  /// Whether the field is present (optional fields may be missing).
  bool has(String name) {
    _field(name);
    return values.containsKey(name);
  }

  /// The field's value as [T], or null when it is missing, null or another type.
  T? valueOrNull<T>(String name) {
    _field(name);
    final v = values[name];
    return v is T ? v : null;
  }

  /// The field's value as [T]; its default or typed empty value when missing or null.
  T value<T>(String name) {
    final field = _field(name);
    final v = values[name];
    if (v is T) return v;
    final empty = strictEmpty(field);
    if (empty is T) return empty;
    throw ArgumentError(
      'Field "$name" of ${schema.describe()} is ${field.describe()}, which cannot be read as $T',
    );
  }

  String string(String name) => value<String>(name);
  String? stringOrNull(String name) => valueOrNull<String>(name);

  int integer(String name) => value<int>(name);
  int? integerOrNull(String name) => valueOrNull<int>(name);

  double number(String name) =>
      valueOrNull<num>(name)?.toDouble() ?? value<double>(name);
  double? numberOrNull(String name) => valueOrNull<num>(name)?.toDouble();

  bool boolean(String name) => value<bool>(name);
  bool? booleanOrNull(String name) => valueOrNull<bool>(name);

  DateTime date(String name) => value<DateTime>(name);
  DateTime? dateOrNull(String name) => valueOrNull<DateTime>(name);

  /// A list of [E]. Items of another type (only possible in report-only mode) are skipped.
  List<E> list<E>(String name) => listOrNull<E>(name) ?? value<List<E>>(name);
  List<E>? listOrNull<E>(String name) {
    _field(name);
    final v = values[name];
    if (v is List<E>) return v;
    if (v is List) return List<E>.unmodifiable(v.whereType<E>());
    return null;
  }

  /// A map of [V]. Entries of another type (only possible in report-only mode) are skipped.
  Map<String, V> map<V>(String name) =>
      mapOrNull<V>(name) ?? value<Map<String, V>>(name);
  Map<String, V>? mapOrNull<V>(String name) {
    _field(name);
    final v = values[name];
    if (v is Map<String, V>) return v;
    if (v is Map) {
      return Map<String, V>.unmodifiable({
        for (final e in v.entries)
          if (e.value is V) '${e.key}': e.value as V,
      });
    }
    return null;
  }

  /// A nested object, built by its own schema (a model class or a `Map`).
  T object<T>(String name) => value<T>(name);
  T? objectOrNull<T>(String name) => valueOrNull<T>(name);

  /// An enum value (a Dart enum, string or number, as declared with `Dg.enumOf`).
  T enumValue<T>(String name) => value<T>(name);

  /// All present values as a new map.
  Map<String, Object?> toMap() => Map.of(values);

  @override
  String toString() => 'DgFields(${schema.describe()}, $values)';
}
