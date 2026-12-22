import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/errors.dart';
import '../../core/quiz_widgets.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import '../../domain/models.dart';
import '../home/home_screen.dart';
import '../quiz/result_screen.dart';
import '../voice/voice_controller.dart';
import '../voice/voice_widgets.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider).valueOrNull;
    if (user == null) return const Center(child: BrandLoader());
    final progress = ref.watch(progressProvider).valueOrNull ?? const Progress();
    final results = ref.watch(resultsProvider).valueOrNull ?? const [];
    final rank = ref.watch(myRankProvider('global')).valueOrNull;
    final admin = ref.watch(isAdminProvider).valueOrNull ?? false;
    final auth = ref.watch(authProvider).valueOrNull;
    final answered = user.stat('questionsAnswered');
    final accuracy = answered == 0 ? null : (user.stat('correctAnswers') * 100 / answered).round();
    final studied = progress.categories.entries.toList()..sort((a, b) => b.value.answered.compareTo(a.value.answered));

    return VoiceScope(
      surface: VoiceSurface(
        describe: (ar) => ar
            ? '${user.username}. المستوى ${user.level}، ${user.xp} نقطة خبرة، ${user.stat('quizzesCompleted')} اختبار مكتمل.'
            : '${user.username}. Level ${user.level}, ${user.xp} XP, ${user.stat('quizzesCompleted')} quizzes completed.',
      ),
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
          children: [
            Constrained(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(alignment: Alignment.centerRight, child: IconButton(tooltip: 'Settings', icon: const Icon(Icons.settings_outlined), onPressed: () => context.push('/settings'))),
                  Row(
                    children: [
                      PhotoButton(user),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(user.username, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.headlineSmall),
                            if (user.fullName.isNotEmpty) Text(user.fullName, style: context.text.bodyLarge),
                            if (user.bio.isNotEmpty) Text(user.bio, style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant)),
                            TextButton(style: TextButton.styleFrom(padding: EdgeInsets.zero), onPressed: () => context.push('/profile/edit'), child: const Text('Edit profile')),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  LevelStrip(user),
                  if (user.isGuest) ...[const SizedBox(height: 16), FilledButton(onPressed: () => context.push('/sign-up'), child: const Text('Create an account to save this'))],
                  if (auth?.email != null && !auth!.emailVerified) _VerifyEmail(auth.email!),
                  const SizedBox(height: 18),
                  _Stats([
                    ('Total XP', '${user.xp}'), ('Quizzes', '${user.stat('quizzesCompleted')}'), ('Accuracy', accuracy == null ? '-' : '$accuracy%'),
                    ('Global rank', rank == null ? '-' : '#$rank'), ('Best streak', '${user.longestStreak}'), ('Badges', '${user.badgeIds.length}'),
                  ]),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(onPressed: () => context.push('/achievements'), icon: const Icon(Icons.military_tech_outlined), label: const Text('See badges')),
                  if (admin) ...[const SizedBox(height: 10), OutlinedButton.icon(onPressed: () => context.push('/admin'), icon: const Icon(Icons.admin_panel_settings_outlined), label: const Text('Admin dashboard'))],
                  const SectionTitle('Learning progress'),
                  if (studied.isEmpty)
                    const Text('Finish a quiz to see how you do in each subject.')
                  else
                    for (final e in studied) _SubjectRow(categoryOf(ref, e.key), e.value),
                  const SectionTitle('Completed quizzes'),
                  if (results.isEmpty) const Text('Your results will appear here.') else Card(child: Column(children: [for (final r in results) ResultTile(r)])),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats(this.items);
  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 300 ? 2 : 3;
      return Wrap(
        runSpacing: 16,
        children: [
          for (final (label, value) in items)
            SizedBox(
              width: box.maxWidth / columns,
              child: MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Text(value, style: context.text.headlineSmall), Text(label, style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant))],
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _SubjectRow extends StatelessWidget {
  const _SubjectRow(this.category, this.progress);
  final Category category;
  final CategoryProgress progress;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      children: [
        CategoryBadge(category, size: 40),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [Expanded(child: Text(category.name, style: context.text.titleSmall)), Text('${(progress.accuracy * 100).round()}%', style: context.text.titleSmall)]),
              const SizedBox(height: 6),
              ProgressBar(progress.accuracy, height: 7, color: parseHex(category.color), label: '${category.name} accuracy'),
              const SizedBox(height: 4),
              Text('${progress.correct} of ${progress.answered} right, ${progress.averageSeconds.toStringAsFixed(1)} s on average', style: context.text.bodySmall),
            ],
          ),
        ),
      ],
    ),
  );
}

class _VerifyEmail extends ConsumerWidget {
  const _VerifyEmail(this.email);
  final String email;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Card(
      child: ListTile(
        leading: const Icon(Icons.mark_email_unread_outlined), title: const Text('Confirm your email'), subtitle: Text('We sent a link to $email'),
        trailing: TextButton(
          child: const Text('Resend'),
          onPressed: () async {
            final user = ref.read(authProvider).valueOrNull;
            try {
              await user?.reload();
              await user?.sendEmailVerification();
              if (context.mounted) showMessage(context, 'Sent. Check your inbox.');
            } catch (e) {
              if (context.mounted) showMessage(context, friendlyError(e));
            }
          },
        ),
      ),
    ),
  );
}

/// The avatar, with camera, gallery and remove actions.
class PhotoButton extends ConsumerStatefulWidget {
  const PhotoButton(this.user, {super.key});
  final AppUser user;

  @override
  ConsumerState<PhotoButton> createState() => _PhotoButtonState();
}

class _PhotoButtonState extends ConsumerState<PhotoButton> {
  bool _busy = false;

  Future<void> _choose() async {
    final action = await showModalBottomSheet<String>(
      context: context, showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take a photo'), onTap: () => Navigator.pop(c, 'camera')),
            ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Choose from gallery'), onTap: () => Navigator.pop(c, 'gallery')),
            if (widget.user.photoUrl != null) ListTile(leading: Icon(Icons.delete_outline, color: c.colors.error), title: const Text('Remove photo'), onTap: () => Navigator.pop(c, 'remove')),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    final service = ref.read(profileServiceProvider);
    setState(() => _busy = true);
    try {
      if (action == 'remove') {
        await service.removePhoto(widget.user.uid);
      } else {
        // Shrinking on the device also drops location data from the file.
        final file = await ImagePicker().pickImage(
          source: action == 'camera' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 512, maxHeight: 512, imageQuality: 85, requestFullMetadata: false,
        );
        if (file == null) return;
        await service.setPhoto(widget.user.uid, await file.readAsBytes(), imageType(file.mimeType, file.name));
      }
      if (mounted) showMessage(context, action == 'remove' ? 'Photo removed' : 'Photo updated');
    } catch (e) {
      if (mounted) showMessage(context, e.toString().contains('camera_access_denied') ? 'Camera access is off. Allow it in your device settings.' : friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true, label: 'Change profile photo',
    child: InkWell(
      customBorder: const CircleBorder(), onTap: _busy ? null : _choose,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Avatar(name: widget.user.username, url: widget.user.photoUrl, size: 92),
          if (_busy) const CircularProgressIndicator(),
          Positioned(right: 0, bottom: 0, child: CircleAvatar(radius: 15, backgroundColor: context.colors.primary, child: Icon(Icons.photo_camera, size: 16, color: context.colors.onPrimary))),
        ],
      ),
    ),
  );
}

String imageType(String? mime, String name) {
  if (const {'image/jpeg', 'image/png', 'image/webp'}.contains(mime)) return mime!;
  final n = name.toLowerCase();
  return n.endsWith('.png') ? 'image/png' : n.endsWith('.webp') ? 'image/webp' : 'image/jpeg';
}

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final AppUser _user = ref.read(userProvider).value!;
  late final _name = TextEditingController(text: _user.username);
  late final _full = TextEditingController(text: _user.fullName);
  late final _bio = TextEditingController(text: _user.bio);

  @override
  void dispose() {
    _name.dispose();
    _full.dispose();
    _bio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Edit profile')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Constrained(
        maxWidth: 440,
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name, decoration: const InputDecoration(labelText: 'Username', helperText: 'Other players see this name'),
                validator: (v) => RegExp(r'^[\p{L}\p{N}_]{3,20}$', unicode: true).hasMatch(v?.trim() ?? '') ? null : 'Use 3 to 20 letters, numbers or underscores',
              ),
              const SizedBox(height: 14),
              TextFormField(controller: _full, maxLength: 60, decoration: const InputDecoration(labelText: 'Name', helperText: 'Only you see this')),
              const SizedBox(height: 6),
              TextFormField(controller: _bio, maxLength: 160, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'About you', helperText: 'Only you see this')),
              const SizedBox(height: 14),
              AsyncButton(
                label: 'Save changes',
                onPressed: () async {
                  if (!_form.currentState!.validate()) return;
                  await ref.read(profileServiceProvider).update({'username': _name.text.trim(), 'fullName': _full.text.trim(), 'bio': _bio.text.trim()});
                  if (context.mounted) context.pop();
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
