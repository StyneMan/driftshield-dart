import 'fields.dart';
import 'util.dart';

/// What a schema node accepts.
enum DgKind {
  string,
  number,
  integer,
  boolean,
  date,
  enumeration,
  literal,
  object,
  list,
  map,
  union,
  any,
  custom,
}

/// A schema whose parsed value has type [T]. Build schemas with [Dg].
///
/// Options shared by every schema:
/// - `aliases`: extra wire keys accepted for this field.
/// - `defaultValue`: used when the field is missing or invalid.
/// - `optional`: a missing (or invalid) value is left out without failing the parse.
/// - `nullable`: `null` is an accepted value.
/// - `coerce`: allow lossless conversions such as `"12"` -> `12`. Defaults to the guard's.
/// - `transform`: runs after a successful conversion; throwing marks the value invalid.
/// - `validate`: runs after `transform`; returning false marks the value invalid.
sealed class DgSchema<T> {
  DgSchema({
    List<String> aliases = const [],
    this.defaultValue,
    this.optional = false,
    this.nullable = false,
    this.coerce,
    T Function(T value)? transform,
    bool Function(T value)? validate,
  })  : aliases = List.unmodifiable(aliases),
        _transform = transform,
        _validate = validate;

  final List<String> aliases;
  final T? defaultValue;
  final bool optional;
  final bool nullable;
  final bool? coerce;
  final T Function(T value)? _transform;
  final bool Function(T value)? _validate;

  DgKind get kind;

  /// Human-readable type, used in issue `expected`.
  String describe() => kind.name;

  /// Whether [value] has this schema's Dart type.
  bool accepts(Object? value) => value is T;

  /// Runs `transform` on a converted value. Values of another type (report-only raw values)
  /// pass through untouched.
  Object? applyTransform(Object? value) {
    final transform = _transform;
    return transform == null || value is! T ? value : transform(value);
  }

  /// Runs `validate` on a converted value.
  bool applyValidate(Object? value) {
    final validate = _validate;
    return validate == null || value is! T || validate(value);
  }

  /// A fresh copy of `defaultValue`, so results never share mutable defaults.
  Object? cloneDefault() => defaultValue;

  /// Whether this schema has a default.
  bool get hasDefault => defaultValue != null;
}

final class DgString extends DgSchema<String> {
  DgString._({
    super.aliases,
    super.defaultValue,
    super.optional,
    super.nullable,
    super.coerce,
    super.transform,
    super.validate,
  });

  @override
  DgKind get kind => DgKind.string;
}

final class DgNumber extends DgSchema<double> {
  DgNumber._({
    super.aliases,
    super.defaultValue,
    super.optional,
    super.nullable,
    super.coerce,
    super.transform,
    super.validate,
  });

  @override
  DgKind get kind => DgKind.number;
}

final class DgInteger extends DgSchema<int> {
  DgInteger._({
    super.aliases,
    super.defaultValue,
    super.optional,
    super.nullable,
    super.coerce,
    super.transform,
    super.validate,
  });

  @override
  DgKind get kind => DgKind.integer;

  @override
  String describe() => 'int';
}

final class DgBoolean extends DgSchema<bool> {
  DgBoolean._({
    super.aliases,
    super.defaultValue,
    super.optional,
    super.nullable,
    super.coerce,
    super.transform,
    super.validate,
  });

  @override
  DgKind get kind => DgKind.boolean;
}

final class DgDate extends DgSchema<DateTime> {
  DgDate._({
    super.aliases,
    super.defaultValue,
    super.optional,
    super.nullable,
    super.coerce,
    super.transform,
    super.validate,
  });

  @override
  DgKind get kind => DgKind.date;
}

/// One of a fixed set of values: strings, numbers, or a Dart `enum` (matched by `name`).
final class DgEnum<T extends Object> extends DgSchema<T> {
  DgEnum._(
    List<T> values, {
    this.fallback,
    super.aliases,
    super.defaultValue,
    super.optional,
    super.nullable,
    super.coerce,
    super.transform,
    super.validate,
  }) : values = List.unmodifiable(values) {
    if (values.isEmpty) {
      throw ArgumentError.value(values, 'values', 'must not be empty');
    }
  }

  final List<T> values;

  /// Used for unknown values. Recorded as `invalid` without failing the parse.
  final T? fallback;

  @override
  DgKind get kind => DgKind.enumeration;

  /// The value as it appears in JSON: an enum's `name`, otherwise the value itself.
  Object wireValue(T value) => value is Enum ? value.name : value;

  @override
  String describe() =>
      'enum(${values.map((v) => jsString(wireValue(v))).join('|')})';
}

/// Exactly one primitive value.
final class DgLiteral<T> extends DgSchema<T> {
  DgLiteral._(
    this.value, {
    super.aliases,
    super.defaultValue,
    super.optional,
    super.nullable,
    super.coerce,
    super.transform,
    super.validate,
  });

  final T value;

  @override
  DgKind get kind => DgKind.literal;

  @override
  String describe() => 'literal(${jsonish(value)})';
}

/// An object with a fixed set of fields. With `build` its data is your own model class [T];
/// without it, a `Map<String, Object?>`.
final class DgObject<T> extends DgSchema<T> {
  DgObject._(
    this.name,
    Map<String, DgSchema<Object?>> fields, {
    T Function(DgFields fields)? build,
    Map<String, Object?> Function(T value)? toMap,
    this.reportUnknownKeys,
    super.aliases,
    super.defaultValue,
    super.optional,
    super.nullable,
    super.coerce,
    super.transform,
    super.validate,
  })  : fields = Map.unmodifiable(fields),
        _build = build,
        _toMap = toMap {
    if (build == null && <Map<String, Object?>>[] is! List<T>) {
      throw ArgumentError(
        'Dg.object<$T>: pass `build` to create a $T, or omit the type argument to get a Map.',
      );
    }
  }

  /// Used in reports and in runtime alias keys (`"Name.field"`).
  final String? name;
  final Map<String, DgSchema<Object?>> fields;

  /// Report keys no field consumed as `unknownKey`. Defaults to the guard setting.
  final bool? reportUnknownKeys;
  final T Function(DgFields fields)? _build;
  final Map<String, Object?> Function(T value)? _toMap;

  @override
  DgKind get kind => DgKind.object;

  @override
  String describe() => name ?? 'object';

  /// Turns resolved field values into the schema's data: `build` or the map itself.
  Object? finish(Map<String, Object?> values) {
    final build = _build;
    return build == null ? values : build(DgFields(this, values));
  }

  /// The field values of a [T] for serialising: `toMap`, a `Map`, or the value's `toJson()`.
  Map<String, Object?> fieldsOf(Object? value) {
    final toMap = _toMap;
    if (toMap != null && value is T) return toMap(value);
    final map = asObject(value);
    if (map != null) return map;
    try {
      // json_serializable and freezed models have toJson().
      final json = asObject((value as dynamic).toJson());
      if (json != null) return json;
    } on NoSuchMethodError {
      // Fall through to the error below.
    }
    throw ArgumentError(
      'Cannot serialise ${value.runtimeType} with schema ${describe()}: '
      'pass `toMap` to Dg.object or give the class a toJson() method.',
    );
  }
}

/// A list whose items all match [item].
final class DgList<E> extends DgSchema<List<E>> {
  DgList._(
    this.item, {
    super.aliases,
    super.defaultValue,
    super.optional,
    super.nullable,
    super.coerce,
    super.transform,
    super.validate,
  });

  final DgSchema<E> item;

  @override
  DgKind get kind => DgKind.list;

  @override
  String describe() => 'array<${item.describe()}>';

  /// A `List<E>` when every item has type [E], otherwise the raw list (report-only mode).
  Object finish(List<Object?> items) =>
      items.every((x) => x is E) ? List<E>.from(items) : items;

  @override
  Object? cloneDefault() =>
      defaultValue == null ? null : List<E>.of(defaultValue!);
}

/// An object with arbitrary string keys whose values all match [value].
final class DgMap<V> extends DgSchema<Map<String, V>> {
  DgMap._(
    this.value, {
    super.aliases,
    super.defaultValue,
    super.optional,
    super.nullable,
    super.coerce,
    super.transform,
    super.validate,
  });

  final DgSchema<V> value;

  @override
  DgKind get kind => DgKind.map;

  @override
  String describe() => 'record<${value.describe()}>';

  /// A `Map<String, V>` when every value has type [V], otherwise the raw map.
  Object finish(Map<String, Object?> entries) =>
      entries.values.every((x) => x is V)
          ? Map<String, V>.from(entries)
          : entries;

  @override
  Object? cloneDefault() =>
      defaultValue == null ? null : Map<String, V>.of(defaultValue!);
}

/// The first member that accepts the value without coercion, else the first that accepts it
/// with coercion.
final class DgUnion<T> extends DgSchema<T> {
  DgUnion._(
    List<DgSchema<T>> members, {
    super.aliases,
    super.defaultValue,
    super.optional,
    super.nullable,
    super.coerce,
    super.transform,
    super.validate,
  }) : members = List.unmodifiable(members) {
    if (members.isEmpty) {
      throw ArgumentError.value(members, 'members', 'must not be empty');
    }
  }

  final List<DgSchema<T>> members;

  @override
  DgKind get kind => DgKind.union;

  @override
  String describe() => members.map((m) => m.describe()).join(' | ');
}

/// Any value, including null. A missing value is still missing.
final class DgAny extends DgSchema<Object?> {
  DgAny._({
    super.aliases,
    super.defaultValue,
    super.optional,
    super.nullable,
    super.coerce,
    super.transform,
    super.validate,
  });

  @override
  DgKind get kind => DgKind.any;
}

/// A value converted by your own parser. Throwing from the parser marks the value invalid.
final class DgCustom<T> extends DgSchema<T> {
  DgCustom._(
    this.parser, {
    this.empty,
    super.aliases,
    super.defaultValue,
    super.optional,
    super.nullable,
    super.coerce,
    super.transform,
    super.validate,
  }) {
    if (empty == null && defaultValue == null && null is! T) {
      throw ArgumentError(
        'Dg.custom<$T> needs `empty:` (or `defaultValue:`): the value used when input is '
        'missing or invalid. Or declare it nullable: Dg.custom<$T?>.',
      );
    }
  }

  final T Function(Object? value) parser;

  /// The typed empty value, used like `""` for strings when there is no default.
  final T? empty;

  @override
  DgKind get kind => DgKind.custom;
}

/// Schema builders. Every builder takes the shared options described on [DgSchema].
abstract final class Dg {
  /// A string. Numbers and booleans are coerced (`12` -> `"12"`).
  static DgString string({
    List<String> aliases = const [],
    String? defaultValue,
    bool optional = false,
    bool nullable = false,
    bool? coerce,
    String Function(String value)? transform,
    bool Function(String value)? validate,
  }) =>
      DgString._(
        aliases: aliases,
        defaultValue: defaultValue,
        optional: optional,
        nullable: nullable,
        coerce: coerce,
        transform: transform,
        validate: validate,
      );

  /// A finite number, as a `double`. Numeric strings are coerced.
  static DgNumber number({
    List<String> aliases = const [],
    double? defaultValue,
    bool optional = false,
    bool nullable = false,
    bool? coerce,
    double Function(double value)? transform,
    bool Function(double value)? validate,
  }) =>
      DgNumber._(
        aliases: aliases,
        defaultValue: defaultValue,
        optional: optional,
        nullable: nullable,
        coerce: coerce,
        transform: transform,
        validate: validate,
      );

  /// A whole number. Same coercion as [number], then it must have no fraction.
  static DgInteger integer({
    List<String> aliases = const [],
    int? defaultValue,
    bool optional = false,
    bool nullable = false,
    bool? coerce,
    int Function(int value)? transform,
    bool Function(int value)? validate,
  }) =>
      DgInteger._(
        aliases: aliases,
        defaultValue: defaultValue,
        optional: optional,
        nullable: nullable,
        coerce: coerce,
        transform: transform,
        validate: validate,
      );

  /// A boolean. Accepts `"true"`/`"false"`, `"yes"`/`"no"`, `1`/`0` and `"1"`/`"0"` when
  /// coercing.
  static DgBoolean boolean({
    List<String> aliases = const [],
    bool? defaultValue,
    bool optional = false,
    bool nullable = false,
    bool? coerce,
    bool Function(bool value)? transform,
    bool Function(bool value)? validate,
  }) =>
      DgBoolean._(
        aliases: aliases,
        defaultValue: defaultValue,
        optional: optional,
        nullable: nullable,
        coerce: coerce,
        transform: transform,
        validate: validate,
      );

  /// A UTC `DateTime`, from ISO-8601 or (when coercing) epoch seconds or milliseconds.
  static DgDate date({
    List<String> aliases = const [],
    DateTime? defaultValue,
    bool optional = false,
    bool nullable = false,
    bool? coerce,
    DateTime Function(DateTime value)? transform,
    bool Function(DateTime value)? validate,
  }) =>
      DgDate._(
        aliases: aliases,
        defaultValue: defaultValue,
        optional: optional,
        nullable: nullable,
        coerce: coerce,
        transform: transform,
        validate: validate,
      );

  /// One of [values]: strings, numbers or a Dart enum's `values` (matched by `name`).
  /// Matched case-insensitively when coercing; unknown values use [fallback] when given.
  static DgEnum<T> enumOf<T extends Object>(
    List<T> values, {
    T? fallback,
    List<String> aliases = const [],
    T? defaultValue,
    bool optional = false,
    bool nullable = false,
    bool? coerce,
    T Function(T value)? transform,
    bool Function(T value)? validate,
  }) =>
      DgEnum<T>._(
        values,
        fallback: fallback,
        aliases: aliases,
        defaultValue: defaultValue,
        optional: optional,
        nullable: nullable,
        coerce: coerce,
        transform: transform,
        validate: validate,
      );

  /// Exactly [value] (a string, number, boolean or null).
  static DgLiteral<T> literal<T>(
    T value, {
    List<String> aliases = const [],
    T? defaultValue,
    bool optional = false,
    bool nullable = false,
    bool? coerce,
    T Function(T value)? transform,
    bool Function(T value)? validate,
  }) =>
      DgLiteral<T>._(
        value,
        aliases: aliases,
        defaultValue: defaultValue,
        optional: optional,
        nullable: nullable,
        coerce: coerce,
        transform: transform,
        validate: validate,
      );

  /// An object with a fixed set of [fields], each resolved by exact key, alias, normalised key
  /// and runtime alias. [name] is used in reports and runtime alias keys (`"User.email"`).
  ///
  /// Pass [build] to get your own model class:
  ///
  /// ```dart
  /// final userSchema = Dg.object<User>('User', {
  ///   'id': Dg.integer(),
  ///   'emailAddress': Dg.string(),
  /// }, build: (f) => User(id: f.integer('id'), email: f.string('emailAddress')));
  /// ```
  ///
  /// Without [build] the data is a `Map<String, Object?>`. [toMap] turns a model back into
  /// field values for `serialize`; without it, a `toJson()` method is used.
  static DgObject<T> object<T>(
    String? name,
    Map<String, DgSchema<Object?>> fields, {
    T Function(DgFields fields)? build,
    Map<String, Object?> Function(T value)? toMap,
    bool? reportUnknownKeys,
    List<String> aliases = const [],
    T? defaultValue,
    bool optional = false,
    bool nullable = false,
    bool? coerce,
    T Function(T value)? transform,
    bool Function(T value)? validate,
  }) =>
      DgObject<T>._(
        name,
        fields,
        build: build,
        toMap: toMap,
        reportUnknownKeys: reportUnknownKeys,
        aliases: aliases,
        defaultValue: defaultValue,
        optional: optional,
        nullable: nullable,
        coerce: coerce,
        transform: transform,
        validate: validate,
      );

  /// A list of [item]. A single non-list value is wrapped when coercing; `null` becomes `[]`.
  static DgList<E> list<E>(
    DgSchema<E> item, {
    List<String> aliases = const [],
    List<E>? defaultValue,
    bool optional = false,
    bool nullable = false,
    bool? coerce,
    List<E> Function(List<E> value)? transform,
    bool Function(List<E> value)? validate,
  }) =>
      DgList<E>._(
        item,
        aliases: aliases,
        defaultValue: defaultValue,
        optional: optional,
        nullable: nullable,
        coerce: coerce,
        transform: transform,
        validate: validate,
      );

  /// An object with arbitrary string keys whose values all match [value].
  static DgMap<V> map<V>(
    DgSchema<V> value, {
    List<String> aliases = const [],
    Map<String, V>? defaultValue,
    bool optional = false,
    bool nullable = false,
    bool? coerce,
    Map<String, V> Function(Map<String, V> value)? transform,
    bool Function(Map<String, V> value)? validate,
  }) =>
      DgMap<V>._(
        value,
        aliases: aliases,
        defaultValue: defaultValue,
        optional: optional,
        nullable: nullable,
        coerce: coerce,
        transform: transform,
        validate: validate,
      );

  /// The first of [members] that accepts the value without coercion, else the first that
  /// accepts it with coercion.
  static DgUnion<T> union<T>(
    List<DgSchema<T>> members, {
    List<String> aliases = const [],
    T? defaultValue,
    bool optional = false,
    bool nullable = false,
    bool? coerce,
    T Function(T value)? transform,
    bool Function(T value)? validate,
  }) =>
      DgUnion<T>._(
        members,
        aliases: aliases,
        defaultValue: defaultValue,
        optional: optional,
        nullable: nullable,
        coerce: coerce,
        transform: transform,
        validate: validate,
      );

  /// Any value except a missing one (null is accepted).
  static DgAny any({
    List<String> aliases = const [],
    Object? defaultValue,
    bool optional = false,
    bool nullable = false,
    bool? coerce,
    Object? Function(Object? value)? transform,
    bool Function(Object? value)? validate,
  }) =>
      DgAny._(
        aliases: aliases,
        defaultValue: defaultValue,
        optional: optional,
        nullable: nullable,
        coerce: coerce,
        transform: transform,
        validate: validate,
      );

  /// A value converted by [parser]. Throwing from [parser] marks the value invalid.
  ///
  /// [empty] is the value used when input is missing or invalid and there is no
  /// [defaultValue]. A non-nullable [T] needs one of them, so data is always a [T].
  static DgCustom<T> custom<T>(
    T Function(Object? value) parser, {
    T? empty,
    List<String> aliases = const [],
    T? defaultValue,
    bool optional = false,
    bool nullable = false,
    bool? coerce,
    T Function(T value)? transform,
    bool Function(T value)? validate,
  }) =>
      DgCustom<T>._(
        parser,
        empty: empty,
        aliases: aliases,
        defaultValue: defaultValue,
        optional: optional,
        nullable: nullable,
        coerce: coerce,
        transform: transform,
        validate: validate,
      );
}
