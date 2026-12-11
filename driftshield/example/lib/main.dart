import 'dart:async';
import 'dart:convert';

import 'package:driftshield/driftshield.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'fake_api.dart';
import 'profile.dart';

void main() => runApp(DriftShieldExampleApp(api: FakeProfileApi()));

class DriftShieldExampleApp extends StatelessWidget {
  const DriftShieldExampleApp({
    super.key,
    required this.api,
    this.interval = const Duration(seconds: 3),
  });

  final FakeProfileApi api;
  final Duration interval;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'DriftShield example',
    theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
    home: ProfileScreen(api: api, interval: interval),
  );
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.api, required this.interval});

  final FakeProfileApi api;
  final Duration interval;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final DriftShield _guard = DriftShield(
    // safeParse never throws, so the default mode (strict in debug) is fine here.
    // onDrift runs during safeParse, which _load already calls inside setState.
    onDrift: (issue, context) {
      if (kDebugMode) _drift.insert(0, issue);
    },
  );
  final List<DgIssue> _drift = [];

  Timer? _timer;
  bool _useDriftShield = true;
  Profile? _profile;
  Object? _crash;
  List<DgIssue> _lastIssues = const [];

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(widget.interval, (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final body = await widget.api.fetchProfile();
    if (!mounted) return;
    setState(() {
      if (_useDriftShield) {
        final result = _guard.safeParse(profileSchema, jsonDecode(body));
        _profile = result.data;
        _lastIssues = result.issues;
        _crash = null;
      } else {
        try {
          _profile = Profile.fromJson(jsonDecode(body) as Map<String, dynamic>);
          _crash = null;
        } catch (e) {
          // Without the catch this is the red error screen your users would see.
          _profile = null;
          _crash = e;
        }
        _lastIssues = const [];
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            key: const Key('mode'),
            title: Text(
              _useDriftShield
                  ? 'Parsing with DriftShield'
                  : 'Plain jsonDecode + fromJson',
            ),
            subtitle: Text('Server sent "${widget.api.lastEmailKey}"'),
            value: _useDriftShield,
            onChanged: (v) {
              setState(() => _useDriftShield = v);
              _load();
            },
          ),
          const SizedBox(height: 8),
          if (_profile case final p?)
            Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person)),
                title: Text(p.displayName),
                subtitle: Text(p.emailAddress, key: const Key('email')),
                trailing: Text('${p.followers} followers'),
              ),
            ),
          if (_crash case final crash?)
            Card(
              color: theme.colorScheme.errorContainer,
              child: ListTile(
                leading: const Icon(Icons.error),
                title: const Text('fromJson crashed'),
                subtitle: Text('$crash', key: const Key('crash')),
              ),
            ),
          if (kDebugMode) ...[
            const SizedBox(height: 16),
            Text(
              'Last response: ${_lastIssues.length} repaired',
              style: theme.textTheme.titleSmall,
            ),
            for (final i in _lastIssues)
              Text('• ${i.message}', style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
            Text(
              'Drift reported (debug only, once per path and kind)',
              style: theme.textTheme.titleSmall,
            ),
            for (final i in _drift)
              ListTile(
                dense: true,
                title: Text('${i.kind.wireName} at ${i.path}'),
                subtitle: Text(i.message),
              ),
          ],
        ],
      ),
    );
  }
}
