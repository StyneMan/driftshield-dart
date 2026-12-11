import 'package:driftshield/driftshield.dart';

class Profile {
  const Profile({
    required this.id,
    required this.displayName,
    required this.emailAddress,
    required this.followers,
  });

  final int id;
  final String displayName;
  final String emailAddress;
  final int followers;

  /// A hand-written fromJson, the way most apps start. It trusts the server's keys and types.
  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
    id: json['id'] as int,
    displayName: json['displayName'] as String,
    emailAddress: json['emailAddress'] as String,
    followers: json['followers'] as int,
  );
}

/// The same model read through DriftShield: renamed keys, string numbers and missing fields
/// are repaired and reported instead of crashing.
final profileSchema = Dg.object<Profile>(
  'Profile',
  {
    'id': Dg.integer(),
    'displayName': Dg.string(aliases: ['name']),
    'emailAddress': Dg.string(),
    'followers': Dg.integer(defaultValue: 0),
  },
  build: (f) => Profile(
    id: f.integer('id'),
    displayName: f.string('displayName'),
    emailAddress: f.string('emailAddress'),
    followers: f.integer('followers'),
  ),
);
