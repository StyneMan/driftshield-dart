import 'dart:convert';

/// A pretend backend whose team keeps renaming the email field. Each call returns the next
/// spelling; the screen calls it every 3 seconds.
class FakeProfileApi {
  static const emailKeys = ['emailAddress', 'email_address', 'emailaddress'];

  int _calls = 0;

  /// The key the most recent response used.
  String lastEmailKey = emailKeys.first;

  Future<String> fetchProfile() async {
    lastEmailKey = emailKeys[_calls % emailKeys.length];
    _calls++;
    return jsonEncode({
      'id': 42,
      'displayName': 'Ada Lovelace',
      lastEmailKey: 'ada@example.com',
      // Some deploys send the count as a string.
      'followers': _calls.isEven ? 1815 : '1815',
    });
  }
}
