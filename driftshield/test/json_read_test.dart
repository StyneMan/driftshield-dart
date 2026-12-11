// dgRead / dgReadWith with a real json_serializable model (test/fixtures/profile.dart and its
// generated profile.g.dart).
import 'package:driftshield/driftshield.dart';
import 'package:test/test.dart';

import 'fixtures/profile.dart';

void main() {
  test('the generated fromJson reads the declared keys', () {
    final p = Profile.fromJson(
        {'id': 1, 'displayName': 'Ada', 'emailAddress': 'a@b.c', 'age': 36});
    expect(
        [p.id, p.displayName, p.emailAddress, p.age], [1, 'Ada', 'a@b.c', 36]);
  });

  for (final keys in [
    ['display_name', 'email_address'],
    ['displayname', 'EmailAddress'],
    ['DisplayName', 'mail'],
    ['display-name', 'mail_addr'],
  ]) {
    test('renamed keys ${keys.join(' / ')} still decode', () {
      final p = Profile.fromJson({'id': 1, keys[0]: 'Ada', keys[1]: 'a@b.c'});
      expect(p.displayName, 'Ada');
      expect(p.emailAddress, 'a@b.c');
      expect(p.age, isNull);
    });
  }

  test('without dgRead the same rename crashes the generated code', () {
    // What json_serializable does on its own: json['emailAddress'] as String.
    Object? plain(Map<dynamic, dynamic> json, String key) => json[key];
    expect(() => plain({'email_address': 'a@b.c'}, 'emailAddress')! as String,
        throwsA(isA<TypeError>()));
  });

  test('dgReadWith reports renamed keys to its guard', () {
    Profile.fromJson({'id': 1, 'displayName': 'Ada', 'mail_addr': 'a@b.c'});
    final entries = profileGuard.getIssuesSummary().entries;
    expect(
      entries.map((e) => '${e.schemaName}:${e.path}:${e.kind.wireName}'),
      contains('Profile:emailAddress:aliased'),
    );
  });

  test('dgRead returns null when nothing matches', () {
    expect(dgRead({'x': 1}, 'emailAddress'), isNull);
    expect(dgReadWith(aliases: ['x'])({'x': 1}, 'emailAddress'), 1);
  });
}
