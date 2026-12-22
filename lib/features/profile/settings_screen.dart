import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import '../auth/auth_screens.dart' show validatePassword;
import '../notifications/push_service.dart';
import '../voice/voice_controller.dart';

const _notificationKinds = {
  'daily': ('Daily challenge', "When today's challenge is ready"), 'streak': ('Streak reminders', 'Before a streak is about to end'),
  'newQuizzes': ('New quizzes', 'When new content is added'), 'achievements': ('Badges', 'When you unlock one'),
  'events': ('Events and invitations', 'Special events and room invitations'), 'weekly': ('Weekly summary', 'Your XP and rank each Monday'),
};

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool? _pushAllowed;

  @override
  void initState() {
    super.initState();
    ref.read(pushProvider)?.allowed.then((v) {
      if (mounted) setState(() => _pushAllowed = v);
    });
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted && !isCancelled(e)) showMessage(context, friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(userProvider).valueOrNull;
    if (user == null) return const Scaffold(body: Center(child: BrandLoader()));
    final push = ref.watch(pushProvider);
    final hasPassword = ref.watch(authProvider).valueOrNull?.providerData.any((p) => p.providerId == 'password') ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
        children: [
          Constrained(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Appearance'),
                SegmentedButton<String>(
                  segments: const [ButtonSegment(value: 'system', label: Text('System')), ButtonSegment(value: 'light', label: Text('Light')), ButtonSegment(value: 'dark', label: Text('Dark'))],
                  selected: {ref.watch(themeModeProvider)}, onSelectionChanged: (s) => ref.read(themeModeProvider.notifier).set(s.first),
                ),
                const SectionTitle('Playing'),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero, title: const Text('Relaxed timing'), subtitle: const Text('Three times longer to answer, without the speed bonus'),
                  value: ref.watch(relaxedTimingProvider), onChanged: ref.read(relaxedTimingProvider.notifier).set,
                ),
                const SectionTitle('Voice assistant'),
                if (!user.voiceUnlocked)
                  OutlinedButton.icon(onPressed: () => context.push('/voice-setup'), icon: const Icon(Icons.mic), label: const Text('Set up the voice assistant'))
                else ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero, title: const Text('Show the microphone button'), subtitle: Text('Activated ${user.voiceMethod == 'camera' ? 'with a live photo' : 'without the camera'}'),
                    value: ref.watch(voiceOnProvider),
                    onChanged: (v) {
                      ref.read(voiceProvider).stop();
                      ref.read(voiceOnProvider.notifier).set(v);
                    },
                  ),
                  SegmentedButton<String>(
                    segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'ar', label: Text('العربية'))],
                    selected: {ref.watch(voiceLanguageProvider)}, onSelectionChanged: (s) => ref.read(voiceLanguageProvider.notifier).set(s.first),
                  ),
                  const SizedBox(height: 10),
                  AsyncButton(
                    label: 'Turn off and reset activation', outlined: true,
                    onPressed: () async {
                      await ref.read(voiceProvider).stop();
                      await ref.read(backendProvider).call('setVoiceAccess', {'enabled': false});
                    },
                  ),
                ],
                // A browser manages these itself.
                if (!kIsWeb) TextButton(onPressed: () => _guard(() async { await openAppSettings(); }), child: const Text('Camera and microphone permissions')),
                const SectionTitle('Notifications'),
                if (push != null && _pushAllowed == false)
                  AsyncButton(
                    label: 'Allow notifications on this device', icon: Icons.notifications_active_outlined, outlined: true,
                    onPressed: () async {
                      final ok = await push.request();
                      if (ok) {
                        await push.register(user.uid, user.notificationPrefs);
                      } else {
                        await openAppSettings();
                      }
                      if (mounted) setState(() => _pushAllowed = ok);
                    },
                  ),
                for (final MapEntry(key: key, value: (title, detail)) in _notificationKinds.entries)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero, title: Text(title), subtitle: Text(detail), value: user.notificationPrefs[key] ?? true,
                    onChanged: (v) => _guard(() async {
                      await ref.read(profileServiceProvider).setPreference(user.uid, key, v);
                      if (_pushAllowed ?? false) await push?.setTopic(key, v);
                    }),
                  ),
                const SectionTitle('Account'),
                if (hasPassword) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.lock_outline), title: const Text('Change password'), onTap: _changePassword),
                ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.article_outlined), title: const Text('Open-source licences'), onTap: () => showLicensePage(context: context, applicationName: Brand.name)),
                ListTile(
                  contentPadding: EdgeInsets.zero, leading: const Icon(Icons.logout), title: const Text('Sign out'),
                  onTap: () async {
                    // A guest account cannot be opened again once signed out.
                    if (user.isGuest && !await confirm(context, title: 'Leave guest mode?', body: 'Your guest progress will be lost. Create an account to keep it.', action: 'Sign out', danger: true)) return;
                    await _guard(() => signOutEverywhere(ref));
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero, leading: Icon(Icons.delete_forever_outlined, color: context.colors.error), title: Text('Delete account', style: TextStyle(color: context.colors.error)),
                  onTap: () => _deleteAccount(hasPassword),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _changePassword() async {
    final current = TextEditingController(), next = TextEditingController();
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Change password'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(controller: current, obscureText: true, decoration: const InputDecoration(labelText: 'Current password'), validator: (v) => (v ?? '').isEmpty ? 'Enter your current password' : null),
              const SizedBox(height: 12),
              TextFormField(controller: next, obscureText: true, decoration: const InputDecoration(labelText: 'New password'), validator: validatePassword),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () { if (form.currentState!.validate()) Navigator.pop(c, true); }, child: const Text('Change')),
        ],
      ),
    );
    if (ok ?? false) {
      await _guard(() async {
        await ref.read(authServiceProvider).changePassword(current.text, next.text);
        if (mounted) showMessage(context, 'Password changed');
      });
    }
  }

  Future<void> _deleteAccount(bool hasPassword) async {
    final password = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete your account?'),
        content: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Your profile, results, badges and rankings are erased for good. This cannot be undone.'),
            if (hasPassword) Padding(padding: const EdgeInsets.only(top: 14), child: TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Password'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep my account')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: c.colors.error, foregroundColor: c.colors.onError), onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (!(ok ?? false)) return;
    await _guard(() async {
      final auth = ref.read(authServiceProvider);
      await auth.reauthenticate(password.text);
      await auth.deleteAccount();
    });
  }
}
