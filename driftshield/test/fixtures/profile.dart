// A json_serializable model whose fromJson survives renamed keys. Regenerate profile.g.dart
// with: dart run build_runner build --delete-conflicting-outputs
import 'package:driftshield/driftshield.dart';
import 'package:json_annotation/json_annotation.dart';

part 'profile.g.dart';

/// Guard that receives drift reports from [readEmail] (tests inspect its summary).
final profileGuard = DriftShield(mode: DgMode.safe);

final _readEmail = dgReadWith(
  aliases: ['mail', 'mail_addr'],
  guard: profileGuard,
  schemaName: 'Profile',
);

/// `@JsonKey(readValue:)` needs a top-level function or static method, so the configured
/// reader is wrapped once.
Object? readEmail(Map<dynamic, dynamic> json, String key) =>
    _readEmail(json, key);

@JsonSerializable()
class Profile {
  Profile(
      {required this.id,
      required this.displayName,
      required this.emailAddress,
      this.age});

  factory Profile.fromJson(Map<String, dynamic> json) =>
      _$ProfileFromJson(json);

  final int id;

  /// Plain dgRead: exact key, then normalised (display_name, DisplayName, displayname ...).
  @JsonKey(readValue: dgRead)
  final String displayName;

  /// dgReadWith: also the aliases "mail" and "mail_addr", reported to [profileGuard].
  @JsonKey(readValue: readEmail)
  final String emailAddress;

  @JsonKey(readValue: dgRead)
  final int? age;

  Map<String, dynamic> toJson() => _$ProfileToJson(this);
}
