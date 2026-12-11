# driftshield_dio

[DriftShield](../driftshield) for [Dio](https://pub.dev/packages/dio). This interceptor parses
each response against a schema, so renamed keys and type drift in a backend's JSON never crash
your app.

```yaml
dependencies:
  dio: ^5.0.0
  driftshield: ^0.1.0
  driftshield_dio: ^0.1.0
```

```dart
import 'package:dio/dio.dart';
import 'package:driftshield/driftshield.dart';
import 'package:driftshield_dio/driftshield_dio.dart';

final guard = DriftShield(mode: DgMode.safe, onDrift: (issue, ctx) => log('${ctx.url}: ${issue.message}'));
final dio = Dio()..interceptors.add(DriftShieldInterceptor(guard));

final res = await dio.get<Object?>('/me', options: driftOptions(userSchema));
final user = res.data as User; // already parsed and repaired
res.driftIssues; // what was repaired, if anything
```

`driftOptions(schema)` puts the schema in `RequestOptions.extra["driftSchema"]`. You can also
set that key yourself. Requests without a schema pass through untouched.

- **Safe and report-only mode.** Drift never becomes a `DioException`. You get the repaired
  data, and the guard's `onDrift` receives each issue with the request URL. A body that is not
  valid JSON is reported as `invalid`, and the schema's empty value is returned.
- **Strict mode.** If the response has any issue other than a declared alias, the request fails
  with a `DioException` of type `badResponse`. Its `error` is the `DriftException`, and its
  `response.data` holds the repaired data.

For requests that carry a schema, the interceptor decodes the JSON itself, which is why a bad
body is reported instead of thrown.

## Author

Created and maintained by Stanley Nyekpeye ([@StyneMan](https://github.com/StyneMan)).
