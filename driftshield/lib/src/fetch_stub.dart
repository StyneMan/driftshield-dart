/// Platforms without dart:io (the web) have no default fetch: pass `fetch` to RemoteAliases.
Future<String> defaultFetch(Uri uri) => Future.error(
      UnsupportedError(
        'RemoteAliases has no default fetch on this platform. Pass `fetch:` '
        '(for example with package:http).',
      ),
    );
