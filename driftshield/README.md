# driftshield

Stop your Dart and Flutter apps from breaking when a backend changes the shape of its JSON.

A backend renames `emailAddress` to `email_address`, sends `"42"` instead of `42`, or drops a
field. The generated `fromJson` then throws a `TypeError` and the screen goes red.
DriftShield reads the JSON through a schema that finds renamed keys, coerces types and fills
defaults. It reports every repair so you can fix the contract, and the app keeps working.

Pure Dart, with no Flutter dependency. It works in Flutter apps, on servers and in CLIs.
It follows the same rules as the DriftShield JavaScript packages: both pass one shared
[conformance suite](https://github.com/StyneMan/driftshield-dart/tree/main/conformance)
(see [Differences from JavaScript](#differences-from-javascript)).

```yaml
dependencies:
  driftshield: ^0.1.0
```

## Schemas and typed models

```dart
import 'package:driftshield/driftshield.dart';

enum Role { admin, editor, viewer }

class User {
  User({required this.id, required this.email, required this.roles, this.createdAt});
  final int id;
  final String email;
  final List<Role> roles;
  final DateTime? createdAt;
}

final userSchema = Dg.object<User>(
  'User',
  {
    'id': Dg.integer(),
    'email': Dg.string(aliases: ['mail', 'emailAddress']),
    'roles': Dg.list(Dg.enumOf(Role.values, fallback: Role.viewer), defaultValue: []),
    'createdAt': Dg.date(optional: true),
  },
  build: (f) => User(
    id: f.integer('id'),
    email: f.string('email'),
    roles: f.list<Role>('roles'),
    createdAt: f.dateOrNull('createdAt'),
  ),
);

final guard = DriftShield(
  onDrift: (issue, context) => log('${context.schemaName} ${issue.path}: ${issue.message}'),
);

final result = guard.safeParse(userSchema, jsonDecode(body)); // never throws
final User user = result.data; // always usable, even when result.ok is false
```

Builders: `Dg.string`, `number`, `integer`, `boolean`, `date`, `enumOf`, `literal`, `object`,
`list`, `map`, `union`, `any` and `custom`. Each one takes `aliases`, `defaultValue`,
`optional`, `nullable`, `coerce`, `transform` and `validate`.
Without `build`, `Dg.object` returns a `Map<String, Object?>`.

How keys are found, in this order:

1. the exact key
2. a declared alias
3. a normalised match: `email_address`, `EmailAddress`, `email-address` and `emailaddress` all
   match `emailAddress`
4. a runtime alias, from `guard.registerAliases({'User.email': ['contact']})` or from
   `RemoteAliases`

A key that matches another declared field is never borrowed. When two keys match, the first one
wins and the guard reports an `ambiguous` issue.

## Modes

| Mode                                                                        | `safeParse`                                                 | `parse`                                                   |
| --------------------------------------------------------------------------- | ----------------------------------------------------------- | --------------------------------------------------------- |
| `DgMode.strict` (default while assertions are on, so in debug and in tests) | repaired data plus issues                                   | throws `DriftException` on any issue other than `aliased` |
| `DgMode.safe` (default in release builds)                                   | repaired data plus issues                                   | repaired data                                             |
| `DgMode.reportOnly`                                                         | raw values are kept where possible, and issues are reported | same                                                      |

`onDrift` runs once for each (schema, path, kind). `guard.getIssuesSummary()` counts every issue.

## Serialize

```dart
guard.serialize(userSchema, user, keyStyle: DgKeyStyle.snake);
```

Dates become ISO-8601 UTC strings and enums become their names. To serialize objects built with
`build`, pass `toMap:` or give the model a `toJson()`. `DgKeyStyle.asReceived` writes each
field back under the key the server used.

## SafeJson: an ad-hoc reader that never throws

```dart
final json = SafeJson(jsonDecode(body), name: 'User', guard: guard);
final id = json.integer('id');
final email = json.string('email', aliases: ['mail']);
final city = json.object('address').string('city');
final items = json.objects('items', (i) => Item(i.string('sku'), i.integer('qty', fallback: 1)));
print(json.issues); // every repair, with full paths
```

## json_serializable

Keep your generated models and resolve each key with `@JsonKey(readValue: ...)`:

```dart
// readValue must be a top-level function or a static method, because annotations are const.
Object? readEmail(Map<dynamic, dynamic> json, String key) =>
    dgReadWith(aliases: ['mail', 'mail_addr'], guard: guard, schemaName: 'Profile')(json, key);

@JsonSerializable()
class Profile {
  Profile({required this.displayName, required this.emailAddress});

  @JsonKey(readValue: dgRead) // exact key or a normalised match
  final String displayName;

  @JsonKey(readValue: readEmail) // with aliases, reported to the guard
  final String emailAddress;

  factory Profile.fromJson(Map<String, dynamic> json) => _$ProfileFromJson(json);
}
```

`dgRead` only resolves keys. Type coercion still belongs to the generated code.

## Remote aliases

You can ship new aliases without releasing a new app. Serve a JSON map such as
`{"User.email": ["mail_addr"]}` from any URL:

```dart
final remote = RemoteAliases(
  guard,
  Uri.parse('https://config.example.com/aliases.json'),
  storage: PrefsStorage(await SharedPreferences.getInstance()),
  refreshInterval: const Duration(minutes: 30),
);
await remote.start(); // cached map first, then the network; it never throws
```

The cached map is applied before the network answers. A fetched map replaces the cached one.
Malformed maps and network errors are reported through `onDrift` as `invalid` at
`$remoteAliases` and never thrown. Storage is in memory by default. A `shared_preferences`
adapter takes about 10 lines:

```dart
class PrefsStorage implements DgStorage {
  PrefsStorage(this.prefs);
  final SharedPreferences prefs;

  @override
  Future<String?> read(String key) async => prefs.getString(key);

  @override
  Future<void> write(String key, String value) => prefs.setString(key, value);
}
```

Fetching uses `dart:io` `HttpClient`. On the web, pass `fetch:` (for example
`(uri) => http.read(uri)`).

## Dio

[`driftshield_dio`](../driftshield_dio) parses Dio responses with
`DriftShieldInterceptor`.

## Differences from JavaScript

- **No NFKC normalisation.** Dart has no built-in Unicode normaliser, so `normalizeKey` lower-cases
  the key and removes spaces, `_`, `-` and `.`, but it does not fold full-width or compatibility
  characters (`ｅｍａｉｌ` is not `email`). The conformance case tagged `nfkc` is skipped in Dart.
- `Dg.number` returns `double` and `Dg.integer` returns `int`.
- Enum values are Dart enums, and their wire value is `name`.

## Example

[`example/`](example) has a Flutter app. Its fake backend renames a field every 3 seconds, the
screen keeps working, and a button switches to plain `jsonDecode` plus `fromJson` to show the
crash this package prevents.

## Author

Created and maintained by Stanley Nyekpeye ([@StyneMan](https://github.com/StyneMan)).
