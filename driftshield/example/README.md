# driftshield example

A Flutter profile screen. The fake backend in `lib/fake_api.dart` renames the email field every
3 seconds (`emailAddress`, then `email_address`, then `emailaddress`) and sometimes sends
`followers` as a string.

- With DriftShield on, the screen keeps working. In debug builds the panel under the profile
  lists every repair.
- Turn the switch off to parse with plain `jsonDecode` and `Profile.fromJson`. The next response
  throws a `TypeError`. The example catches it and shows it; in a real app it would be the red
  error screen.

```sh
flutter run
```
