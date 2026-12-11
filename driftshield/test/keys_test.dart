import 'package:driftshield/driftshield.dart';
import 'package:test/test.dart';

void main() {
  group('normalizeKey', () {
    for (final key in [
      'emailAddress',
      'email_address',
      'EmailAddress',
      'email-address',
      'emailaddress',
      'email.address',
      'Email Address',
      'EMAIL_ADDRESS',
      'email\taddress',
    ]) {
      test('$key -> emailaddress',
          () => expect(normalizeKey(key), 'emailaddress'));
    }

    test('lower-cases non-ASCII letters',
        () => expect(normalizeKey('ÉCOLE_Nom'), 'écolenom'));

    test('does not apply NFKC (documented gap): full-width letters are kept',
        () {
      expect(normalizeKey('ｅｍａｉｌ'), 'ｅｍａｉｌ');
    });
  });

  group('resolveKey', () {
    test('steps in order', () {
      expect(resolveKey({'emailAddress': 1}, 'emailAddress')!.via,
          ResolveVia.exact);
      expect(resolveKey({'mail': 1}, 'emailAddress', aliases: ['mail'])!.via,
          ResolveVia.alias);
      expect(resolveKey({'Email_Address': 1}, 'emailAddress')!.via,
          ResolveVia.normalized);
      expect(
        resolveKey({'contact': 1}, 'emailAddress', runtimeAliases: ['contact'])!
            .via,
        ResolveVia.runtime,
      );
      expect(resolveKey({'other': 1}, 'emailAddress'), isNull);
    });

    test('several aliases: object key order wins', () {
      final r = resolveKey({'b': 1, 'a': 2}, 'x', aliases: ['a', 'b'])!;
      expect(r.key, 'b');
      expect(r.candidates, ['b', 'a']);
    });

    test('normalised aliases are matched too', () {
      expect(
          resolveKey({'E_MAIL': 1}, 'emailAddress', aliases: ['e-mail'])!.key,
          'E_MAIL');
    });
  });
}
