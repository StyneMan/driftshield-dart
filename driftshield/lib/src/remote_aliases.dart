import 'dart:async';
import 'dart:convert';

import 'fetch_stub.dart' if (dart.library.io) 'fetch_io.dart';
import 'guard.dart';
import 'issue.dart';

/// Where RemoteAliases caches the last good alias map.
abstract interface class DgStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

/// A storage that lives as long as the object. The default for [RemoteAliases].
final class MemoryStorage implements DgStorage {
  final Map<String, String> _items = {};

  @override
  Future<String?> read(String key) async => _items[key];

  @override
  Future<void> write(String key, String value) async => _items[key] = value;
}

/// Fetches the body of [uri]. Throw (or return a failed future) for any failure.
typedef DgFetch = Future<String> Function(Uri uri);

/// - `idle`: not started, or disposed.
/// - `loading`: a fetch is in flight.
/// - `ready`: the last fetch succeeded.
/// - `error`: the last fetch failed; the previous map (cached or remote) stays in effect.
enum RemoteAliasesStatus { idle, loading, ready, error }

/// Where the alias map in effect came from.
enum RemoteAliasesSource { none, cache, remote }

final class RemoteAliasesState {
  const RemoteAliasesState({
    this.status = RemoteAliasesStatus.idle,
    this.source = RemoteAliasesSource.none,
    this.lastUpdated,
    this.registered = 0,
    this.error,
  });

  final RemoteAliasesStatus status;
  final RemoteAliasesSource source;

  /// When the map in effect was fetched from the server (also when it came from the cache).
  final DateTime? lastUpdated;

  /// Number of `"Schema.field"` entries in effect from the remote map.
  final int registered;

  /// Message of the last failure, cleared by the next successful fetch.
  final String? error;

  RemoteAliasesState _copy({
    RemoteAliasesStatus? status,
    RemoteAliasesSource? source,
    DateTime? lastUpdated,
    int? registered,
    String? error,
    bool clearError = false,
  }) =>
      RemoteAliasesState(
        status: status ?? this.status,
        source: source ?? this.source,
        lastUpdated: lastUpdated ?? this.lastUpdated,
        registered: registered ?? this.registered,
        error: clearError ? null : (error ?? this.error),
      );

  @override
  String toString() => 'RemoteAliasesState(${status.name}, ${source.name}, '
      'registered: $registered, lastUpdated: $lastUpdated, error: $error)';
}

/// The valid entries of an alias map, and the keys that were rejected.
final class ValidatedAliases {
  const ValidatedAliases(this.aliases, this.rejected);

  final Map<String, List<String>> aliases;
  final List<String> rejected;
}

/// Validates a decoded alias map: an object whose values are lists of strings. Null when it is
/// not an object at all. Entries with other values are listed in `rejected`.
ValidatedAliases? validateAliasMap(Object? json) {
  if (json is! Map) return null;
  final aliases = <String, List<String>>{};
  final rejected = <String>[];
  for (final MapEntry(:key, :value) in json.entries) {
    if (value is List && value.every((x) => x is String)) {
      aliases['$key'] = List<String>.unmodifiable(value);
    } else {
      rejected.add('$key');
    }
  }
  return ValidatedAliases(aliases, rejected);
}

const _cacheVersion = 1;

/// Keeps a guard's runtime aliases in sync with a JSON map on your server, so a renamed field
/// can be fixed without shipping a new build:
///
/// ```json
/// { "User.emailAddress": ["mail_addr"] }
/// ```
///
/// 1. [start] reads the cached map from [storage] and registers it, then fetches.
/// 2. Each fetch validates the map, registers it (replacing the previous one) and caches it.
/// 3. [refresh] fetches again; call it when the app resumes. [refreshInterval] adds a timer.
/// 4. Nothing throws. Failures keep the previous map, set [RemoteAliasesStatus.error] and are
///    reported through the guard as `invalid` at path `$remoteAliases` (schema
///    `RemoteAliases`).
///
/// Each update replaces the guard's runtime aliases with [baseAliases] plus the remote map, so
/// removing an entry on the server removes it in the app. Put any aliases you register
/// yourself in [baseAliases].
final class RemoteAliases {
  RemoteAliases(
    this.guard,
    this.uri, {
    DgStorage? storage,
    DgFetch? fetch,
    String? storageKey,
    Map<String, List<String>> baseAliases = const {},
    this.refreshInterval,
  })  : storage = storage ?? MemoryStorage(),
        storageKey = storageKey ?? 'driftshield:remoteAliases:$uri',
        baseAliases = Map.unmodifiable(baseAliases),
        _fetch = fetch ?? defaultFetch;

  final DriftShield guard;
  final Uri uri;
  final DgStorage storage;
  final String storageKey;
  final Map<String, List<String>> baseAliases;

  /// Refetch on this period after [start]. Null means only explicit refreshes.
  final Duration? refreshInterval;
  final DgFetch _fetch;

  final StreamController<RemoteAliasesState> _changes =
      StreamController.broadcast(sync: true);
  RemoteAliasesState _state = const RemoteAliasesState();
  Future<RemoteAliasesState>? _started;
  Future<RemoteAliasesState>? _inflight;
  Timer? _timer;
  bool _remoteApplied = false;
  bool _disposed = false;
  int _generation = 0;

  RemoteAliasesState get state => _state;

  /// Every state change.
  Stream<RemoteAliasesState> get changes => _changes.stream;

  void _set(RemoteAliasesState next) {
    if (_disposed) return;
    _state = next;
    _changes.add(next);
  }

  void _report(String message) {
    guard.report(
      [
        DgIssue(
          path: r'$remoteAliases',
          kind: DgIssueKind.invalid,
          message: message,
        ),
      ],
      DgContext(schemaName: 'RemoteAliases', url: uri.toString()),
    );
  }

  void _apply(Map<String, List<String>> aliases) {
    guard
      ..clearAliases()
      ..registerAliases(baseAliases)
      ..registerAliases(aliases);
  }

  /// Reads the cache, registers it, and starts the first fetch. Completes once both are done.
  /// Calling it again returns the same future.
  Future<RemoteAliasesState> start() => _started ??= _start();

  Future<RemoteAliasesState> _start() async {
    if (baseAliases.isNotEmpty) guard.registerAliases(baseAliases);
    final first = refresh();
    await _loadCache();
    final interval = refreshInterval;
    if (interval != null && interval > Duration.zero && !_disposed) {
      _timer = Timer.periodic(interval, (_) => refresh());
    }
    await first;
    return _state;
  }

  Future<void> _loadCache() async {
    String? text;
    try {
      text = await storage.read(storageKey);
    } catch (e) {
      _report('Could not read cached remote aliases: $e');
      return;
    }
    // A fresher remote map wins over a cache that took longer to read.
    if (_disposed || _remoteApplied || text == null) return;
    ValidatedAliases? map;
    DateTime? savedAt;
    try {
      final cached = jsonDecode(text);
      if (cached is Map &&
          cached['v'] == _cacheVersion &&
          cached['savedAt'] is int) {
        savedAt = DateTime.fromMillisecondsSinceEpoch(cached['savedAt'] as int,
            isUtc: true);
        map = validateAliasMap(cached['aliases']);
      }
    } on FormatException {
      map = null;
    }
    if (map == null) {
      _report('Ignored unreadable cached remote aliases under "$storageKey"');
      return;
    }
    _apply(map.aliases);
    _set(_state._copy(
      source: RemoteAliasesSource.cache,
      lastUpdated: savedAt,
      registered: map.aliases.length,
    ));
  }

  /// Fetches the map now. Concurrent calls share one request. Never throws.
  Future<RemoteAliasesState> refresh() {
    if (_disposed) return Future.value(_state);
    return _inflight ??= _fetchRemote().whenComplete(() => _inflight = null);
  }

  RemoteAliasesState _fail(String message) {
    _report(message);
    _set(_state._copy(status: RemoteAliasesStatus.error, error: message));
    return _state;
  }

  Future<RemoteAliasesState> _fetchRemote() async {
    final generation = ++_generation;
    _set(_state._copy(status: RemoteAliasesStatus.loading));
    String body;
    try {
      body = await _fetch(uri);
    } catch (e) {
      if (_disposed || generation != _generation) return _state;
      return _fail('Remote aliases: request to $uri failed: $e');
    }
    if (_disposed || generation != _generation) return _state;

    Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException catch (e) {
      return _fail('Remote aliases: invalid JSON from $uri: ${e.message}');
    }
    final map = validateAliasMap(json);
    if (map == null) {
      return _fail('Remote aliases: expected a JSON object from $uri');
    }

    _apply(map.aliases);
    _remoteApplied = true;
    final savedAt = DateTime.now().toUtc();
    String? error;
    if (map.rejected.isNotEmpty) {
      final n = map.rejected.length;
      error =
          'Remote aliases: ignored $n malformed entr${n == 1 ? 'y' : 'ies'} '
          '(expected arrays of strings): ${map.rejected.join(', ')}';
      _report(error);
    }
    _set(RemoteAliasesState(
      status: RemoteAliasesStatus.ready,
      source: RemoteAliasesSource.remote,
      lastUpdated: savedAt,
      registered: map.aliases.length,
      error: error,
    ));

    try {
      await storage.write(
        storageKey,
        jsonEncode({
          'v': _cacheVersion,
          'savedAt': savedAt.millisecondsSinceEpoch,
          'aliases': map.aliases,
        }),
      );
    } catch (e) {
      _report('Could not cache remote aliases: $e');
    }
    return _state;
  }

  /// Stops the timer and closes [changes]. Aliases already registered stay.
  void dispose() {
    if (_disposed) return;
    _timer?.cancel();
    if (_state.status == RemoteAliasesStatus.loading) {
      _set(_state._copy(status: RemoteAliasesStatus.idle));
    }
    _disposed = true;
    _changes.close();
  }
}
