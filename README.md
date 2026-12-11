# DriftShield for Dart and Flutter

DriftShield keeps apps running when a backend API changes the shape of its JSON, for example
renaming `emailAddress` to `email_address` and then to `emailaddress`.

| Package                              | pub.dev                                                     |
| ------------------------------------ | ----------------------------------------------------------- |
| [`driftshield`](driftshield)         | [driftshield](https://pub.dev/packages/driftshield)         |
| [`driftshield_dio`](driftshield_dio) | [driftshield_dio](https://pub.dev/packages/driftshield_dio) |

- [`driftshield/example`](driftshield/example): a Flutter profile screen that survives a
  rotating key, with a switch to show the plain `fromJson` crash.
- [`conformance/`](conformance): the language-neutral test cases shared with the
  [JavaScript packages](https://github.com/StyneMan/DriftShield) (React, Vue, Angular, React
  Native). Both implementations must pass them.

## Development

```sh
cd driftshield        # or driftshield_dio
dart pub get
dart format lib test
dart analyze --fatal-infos
dart test
```

`driftshield_dio` uses the local `driftshield` through `pubspec_overrides.yaml`; pub ignores that
file when publishing.

## Releasing

Publishing runs from GitHub Actions when a tag is pushed:

1. Bump `version` in the package's `pubspec.yaml` and add a `CHANGELOG.md` entry.
2. Commit, then tag: `driftshield-v0.2.0` or `driftshield_dio-v0.2.0`.
3. `git push --follow-tags`.

Release `driftshield` before a `driftshield_dio` version that needs it.

## Author

Created and maintained by Stanley Nyekpeye ([@StyneMan](https://github.com/StyneMan)).

## License

MIT
