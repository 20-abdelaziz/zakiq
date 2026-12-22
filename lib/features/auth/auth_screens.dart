import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';

/// First screen for signed-out visitors.
class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.read(authServiceProvider);
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: Brand.gradient),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Constrained(
                  maxWidth: 440,
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(height: box.maxHeight * 0.08),
                        const Align(alignment: Alignment.centerLeft, child: BrandMark(size: 92, light: true)),
                        const SizedBox(height: 22),
                        Text(Brand.name, style: context.text.displaySmall?.copyWith(color: Colors.white)),
                        const SizedBox(height: 10),
                        Text(
                          'Short quizzes that learn what you find hard, then help you beat it.',
                          style: context.text.bodyLarge?.copyWith(color: Colors.white.withValues(alpha: 0.88)),
                        ),
                        SizedBox(height: box.maxHeight * 0.12),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: Brand.saffron, foregroundColor: Brand.ink),
                          onPressed: () => context.push('/sign-up'),
                          child: const Text('Create an account'),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white70)),
                          onPressed: () => context.push('/sign-in'),
                          child: const Text('Sign in'),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          style: TextButton.styleFrom(foregroundColor: Colors.white),
                          onPressed: () async {
                            try {
                              await auth.signInAsGuest();
                            } catch (e) {
                              if (context.mounted) showMessage(context, friendlyError(e));
                            }
                          },
                          child: const Text('Try it as a guest'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String? validateEmail(String? v) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v?.trim() ?? '') ? null : 'Enter a valid email address';
String? validatePassword(String? v) => (v ?? '').length >= 8 ? null : 'Use at least 8 characters';
String? validateUsername(String? v) =>
    RegExp(r'^[\p{L}\p{N}_]{3,20}$', unicode: true).hasMatch(v?.trim() ?? '') ? null : 'Use 3 to 20 letters, numbers or underscores';

enum AuthMode { signIn, signUp, reset }

class AuthFormScreen extends ConsumerStatefulWidget {
  const AuthFormScreen(this.mode, {super.key});
  final AuthMode mode;

  @override
  ConsumerState<AuthFormScreen> createState() => _AuthFormScreenState();
}

class _AuthFormScreenState extends ConsumerState<AuthFormScreen> {
  final _form = GlobalKey<FormState>();
  final _button = GlobalKey<AsyncButtonState>();
  final _name = TextEditingController(), _email = TextEditingController(), _password = TextEditingController();
  bool _hidden = true, _resetSent = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final auth = ref.read(authServiceProvider);
    switch (widget.mode) {
      case AuthMode.signIn:
        await auth.signIn(_email.text, _password.text);
      case AuthMode.signUp:
        await auth.signUp(_name.text, _email.text, _password.text);
        // An upgraded guest is already past the welcome screens.
        if (mounted && context.canPop()) context.go('/home');
      case AuthMode.reset:
        await auth.sendReset(_email.text);
        if (mounted) setState(() => _resetSent = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = widget.mode;
    final guest = ref.watch(authProvider).valueOrNull?.isAnonymous ?? false;
    final (title, subtitle, button) = switch (mode) {
      AuthMode.signIn => ('Welcome back', 'Pick up where you left off.', 'Sign in'),
      AuthMode.signUp => ('Create your account', guest ? 'Your guest progress comes with you.' : 'Save your progress and join the leaderboards.', 'Create account'),
      AuthMode.reset => ('Reset your password', 'We will email you a link to choose a new one.', 'Send reset link'),
    };
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
          child: Constrained(
            maxWidth: 440,
            child: _resetSent
                ? Message(icon: Icons.mark_email_read_outlined, title: 'Check your email', body: 'If ${_email.text.trim()} has an account, a reset link is on its way. It can take a few minutes.', action: 'Back to sign in', onAction: () => context.pop())
                : AutofillGroup(
                    child: Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(title, style: context.text.headlineMedium),
                          const SizedBox(height: 6),
                          Text(subtitle, style: context.text.bodyLarge?.copyWith(color: context.colors.onSurfaceVariant)),
                          const SizedBox(height: 26),
                          if (mode == AuthMode.signUp) ...[
                            TextFormField(
                              controller: _name, validator: validateUsername, textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.newUsername],
                              decoration: const InputDecoration(labelText: 'Username', helperText: 'Other players see this name'),
                            ),
                            const SizedBox(height: 14),
                          ],
                          TextFormField(
                            controller: _email, validator: validateEmail, keyboardType: TextInputType.emailAddress, autocorrect: false,
                            textInputAction: mode == AuthMode.reset ? TextInputAction.done : TextInputAction.next,
                            onFieldSubmitted: mode == AuthMode.reset ? (_) => _button.currentState?.run() : null,
                            autofillHints: const [AutofillHints.email], decoration: const InputDecoration(labelText: 'Email'),
                          ),
                          if (mode != AuthMode.reset) ...[
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _password, obscureText: _hidden, textInputAction: TextInputAction.done, onFieldSubmitted: (_) => _button.currentState?.run(),
                              validator: mode == AuthMode.signUp ? validatePassword : (v) => (v ?? '').isEmpty ? 'Enter your password' : null,
                              autofillHints: [mode == AuthMode.signUp ? AutofillHints.newPassword : AutofillHints.password],
                              decoration: InputDecoration(
                                labelText: 'Password',
                                suffixIcon: IconButton(
                                  tooltip: _hidden ? 'Show password' : 'Hide password',
                                  icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                  onPressed: () => setState(() => _hidden = !_hidden),
                                ),
                              ),
                            ),
                          ],
                          if (mode == AuthMode.signIn)
                            Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => context.push('/reset-password'), child: const Text('Forgot password?'))),
                          const SizedBox(height: 18),
                          AsyncButton(key: _button, label: button, onPressed: _submit),
                          if (mode != AuthMode.reset) ...[
                            const SizedBox(height: 12),
                            AsyncButton(
                              label: 'Continue with Google', outlined: true, icon: Icons.account_circle_outlined,
                              onPressed: () async {
                                await ref.read(authServiceProvider).signInWithGoogle();
                                if (context.mounted && guest) context.go('/home');
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Shown while the profile is prepared after sign-in, and if that fails.
class PreparingScreen extends ConsumerWidget {
  const PreparingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ready = ref.watch(profileReadyProvider);
    return Scaffold(
      backgroundColor: ready.hasError ? null : Brand.ink,
      body: ready.hasError && !ready.isLoading
          ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Message(icon: Icons.cloud_off_outlined, title: 'We could not open your profile', body: friendlyError(ready.error!), action: 'Try again', onAction: () => ref.invalidate(profileReadyProvider)),
                TextButton(onPressed: ref.read(authServiceProvider).signOut, child: const Text('Sign out')),
              ],
            )
          : const Center(child: BrandLoader(size: 96, light: true)),
    );
  }
}

/// Shown until the developer connects a Firebase project.
class SetupRequiredScreen extends StatelessWidget {
  const SetupRequiredScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Message(
      icon: Icons.build_outlined,
      title: 'Connect Firebase to continue',
      body: 'This build has no Firebase project yet. Run "flutterfire configure", or start the emulators and pass '
          '--dart-define=USE_EMULATORS=true. The steps are in docs/FIREBASE_SETUP.md.',
    ),
  );
}
