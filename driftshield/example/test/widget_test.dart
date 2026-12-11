import 'package:driftshield_example/fake_api.dart';
import 'package:driftshield_example/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'DriftShield keeps the profile on screen while the email key rotates',
    (tester) async {
      final api = FakeProfileApi();
      await tester.pumpWidget(DriftShieldExampleApp(api: api));
      await tester.pump();

      for (final key in FakeProfileApi.emailKeys) {
        expect(api.lastEmailKey, key);
        expect(find.text('ada@example.com'), findsOneWidget);
        expect(find.byKey(const Key('crash')), findsNothing);
        await tester.pump(const Duration(seconds: 3));
        await tester.pump();
      }
      expect(find.textContaining('normalized at emailAddress'), findsOneWidget);

      await tester.pumpWidget(const SizedBox()); // stop the timer
    },
  );

  testWidgets(
    'plain fromJson crashes on the renamed key, and the crash is shown',
    (tester) async {
      final api = FakeProfileApi();
      await tester.pumpWidget(DriftShieldExampleApp(api: api));
      await tester.pump();

      await tester.tap(
        find.byKey(const Key('mode')),
      ); // next response: email_address
      await tester.pump();
      await tester.pump();
      expect(api.lastEmailKey, 'email_address');
      expect(find.byKey(const Key('crash')), findsOneWidget);
      expect(
        find.textContaining("is not a subtype of type 'String'"),
        findsOneWidget,
      );
      expect(find.text('ada@example.com'), findsNothing);

      await tester.pumpWidget(const SizedBox());
    },
  );
}
