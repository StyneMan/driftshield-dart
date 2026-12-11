/// Every kind of drift DriftShield detects. [wireName] matches the TypeScript
/// package and the conformance suite.
enum DgIssueKind {
  aliased('aliased'),
  normalized('normalized'),
  runtimeAlias('runtime_alias'),
  missing('missing'),
  defaulted('defaulted'),
  coerced('coerced'),
  invalid('invalid'),
  ambiguous('ambiguous'),
  unknownKey('unknown_key');

  const DgIssueKind(this.wireName);

  /// The kind as written in reports and in other DriftShield implementations.
  final String wireName;

  /// The kind with the given [wireName], or null.
  static DgIssueKind? fromWireName(String name) {
    for (final kind in values) {
      if (kind.wireName == name) return kind;
    }
    return null;
  }
}

/// One observed difference between the declared schema and the received JSON.
final class DgIssue {
  const DgIssue({
    required this.path,
    required this.kind,
    required this.message,
    this.expected,
    this.receivedKey,
    this.receivedType,
  });

  /// Location in the parsed value, e.g. `user.roles[2]`. Empty for the root.
  final String path;
  final DgIssueKind kind;

  /// Human-readable description of the declared type.
  final String? expected;

  /// Raw key the value was read from, when it differs from the declared one.
  final String? receivedKey;

  /// Runtime type of the received value (`string`, `null`, `array`, ...).
  final String? receivedType;
  final String message;

  Map<String, Object?> toJson() => {
        'path': path,
        'kind': kind.wireName,
        if (expected != null) 'expected': expected,
        if (receivedKey != null) 'receivedKey': receivedKey,
        if (receivedType != null) 'receivedType': receivedType,
        'message': message,
      };

  @override
  String toString() =>
      '${kind.wireName} at ${path.isEmpty ? '<root>' : path}: $message';
}

/// Passed to `onDrift` with every issue.
final class DgContext {
  const DgContext({required this.schemaName, this.url});

  final String schemaName;
  final String? url;

  @override
  String toString() => url == null ? schemaName : '$schemaName ($url)';
}

/// Thrown by `DriftShield.parse` in strict mode. Carries every issue found.
final class DriftException implements Exception {
  DriftException(this.issues, {this.schemaName = 'anonymous'});

  final List<DgIssue> issues;
  final String schemaName;

  String get message {
    final shown = issues
        .take(3)
        .map((i) =>
            '${i.kind.wireName} at ${i.path.isEmpty ? '<root>' : i.path}')
        .toList();
    if (issues.length > 3) shown.add('+${issues.length - 3} more');
    return 'API drift in $schemaName: ${shown.join('; ')}';
  }

  @override
  String toString() => 'DriftException: $message';
}
