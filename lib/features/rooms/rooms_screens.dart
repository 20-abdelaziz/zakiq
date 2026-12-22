import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/quiz_widgets.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import '../../domain/models.dart';
import '../voice/voice_controller.dart';
import '../voice/voice_widgets.dart';

class RoomsScreen extends ConsumerStatefulWidget {
  const RoomsScreen({super.key});

  @override
  ConsumerState<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends ConsumerState<RoomsScreen> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final quizzes = ref.read(quizzesProvider).valueOrNull ?? const <Quiz>[];
    final quiz = await showModalBottomSheet<Quiz>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false, initialChildSize: 0.75, maxChildSize: 0.95,
        builder: (c, scroll) => ListView(
          controller: scroll, padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text('Choose a quiz', style: c.text.titleLarge),
            const SizedBox(height: 12),
            for (final q in quizzes) Padding(padding: const EdgeInsets.only(bottom: 10), child: QuizTile(q, onTap: () => Navigator.pop(c, q))),
          ],
        ),
      ),
    );
    if (quiz == null) return;
    final room = await ref.read(backendProvider).call('createRoom', {'quizId': quiz.id});
    if (mounted) context.push('/rooms/${room['code']}');
  }

  Future<void> _join() async {
    final code = _code.text.trim().toUpperCase();
    if (code.length != 6) {
      showMessage(context, 'Room codes have 6 characters.');
      return;
    }
    await ref.read(backendProvider).call('joinRoom', {'code': code});
    _code.clear();
    if (mounted) context.push('/rooms/$code');
  }

  @override
  Widget build(BuildContext context) {
    final guest = ref.watch(userProvider).valueOrNull?.isGuest ?? true;
    return VoiceScope(
      surface: VoiceSurface(describe: (ar) => ar ? 'أنشئ غرفة أو انضم برمز من ستة أحرف.' : 'Create a room, or join one with a six character code.'),
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 96),
          children: [
            Constrained(
              maxWidth: 480,
              child: guest
                  ? Message(icon: Icons.groups_outlined, title: 'Play with friends', body: 'Create a free account to open rooms and challenge other players.', action: 'Create an account', onAction: () => context.push('/sign-up'))
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Play together', style: context.text.headlineMedium),
                        const SizedBox(height: 6),
                        Text('Up to 8 players answer the same questions. Scores move live as you play.', style: context.text.bodyLarge?.copyWith(color: context.colors.onSurfaceVariant)),
                        const SizedBox(height: 26),
                        AsyncButton(label: 'Create a room', icon: Icons.add, onPressed: _create),
                        const SizedBox(height: 34),
                        Text('Have a code?', style: context.text.titleMedium),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _code, textAlign: TextAlign.center, maxLength: 6, autocorrect: false, textCapitalization: TextCapitalization.characters,
                          style: context.text.headlineSmall?.copyWith(letterSpacing: 8), inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]'))],
                          decoration: const InputDecoration(labelText: 'Room code', counterText: ''),
                        ),
                        const SizedBox(height: 12),
                        AsyncButton(label: 'Join room', outlined: true, onPressed: _join),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class RoomScreen extends ConsumerStatefulWidget {
  const RoomScreen(this.code, {super.key});
  final String code;

  @override
  ConsumerState<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends ConsumerState<RoomScreen> {
  Timer? _deadline;
  bool _joining = false;

  @override
  void initState() {
    super.initState();
    _joinIfNeeded();
  }

  /// Opening an invitation joins the room. Rejoining is harmless.
  Future<void> _joinIfNeeded() async {
    setState(() => _joining = true);
    try {
      await ref.read(backendProvider).call('joinRoom', {'code': widget.code});
      ref.invalidate(roomProvider(widget.code));
    } catch (_) {
      // The stream below shows the outcome.
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  void dispose() {
    _deadline?.cancel();
    super.dispose();
  }

  void _onRoom(Room? before, Room? room) {
    if (room == null) return;
    final me = ref.read(uidProvider);
    if (room.status == 'active') {
      // Whoever is still here settles the game once time is up.
      _deadline ??= Timer(room.endsAt!.difference(DateTime.now()) + const Duration(seconds: 2), () => ref.read(backendProvider).call('closeRoom', {'code': room.code}).ignore());
      final mine = room.players.where((p) => p.uid == me).firstOrNull;
      if (before?.status == 'waiting' && mine?.finished == false) context.push('/play/room/${room.code}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(roomProvider(widget.code));
    ref.listen(roomProvider(widget.code), (a, b) => _onRoom(a?.valueOrNull, b.valueOrNull));
    return Scaffold(
      appBar: AppBar(title: const Text('Room'), actions: const [VoiceButton(compact: true), SizedBox(width: 8)]),
      bottomNavigationBar: const VoiceBar(),
      body: _joining && !value.hasValue
          ? const Center(child: BrandLoader())
          : AsyncView(
              value,
              onRetry: _joinIfNeeded,
              builder: (room) => room == null
                  ? const Message(icon: Icons.search_off, title: 'This room has closed')
                  : ListView(padding: const EdgeInsets.all(24), children: [Constrained(maxWidth: 520, child: _content(context, room))]),
            ),
    );
  }

  Widget _content(BuildContext context, Room room) {
    final me = ref.watch(uidProvider);
    final backend = ref.read(backendProvider);
    final host = room.hostId == me;
    final mine = room.players.where((p) => p.uid == me).firstOrNull;
    final waiting = room.status == 'waiting', finished = room.status == 'finished';
    final winners = room.players.where((p) => room.winnerIds.contains(p.uid)).toList();
    return VoiceScope(
      surface: VoiceSurface(
        describe: (ar) => finished
            ? (ar ? 'انتهت اللعبة. الفائز: ${winners.map((w) => w.username).join('، ')}.' : 'Game over. Winner: ${winners.map((w) => w.username).join(' and ')}.')
            : (ar ? 'رمز الغرفة ${room.code.split('').join(' ')}. عدد اللاعبين ${room.players.length}.' : 'Room code ${room.code.split('').join(' ')}. ${room.players.length} players.'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(room.quizTitle, style: context.text.headlineSmall),
          const SizedBox(height: 4),
          Wrap(spacing: 12, children: [DifficultyTag(room.difficulty), Text('${room.total} questions')]),
          const SizedBox(height: 22),
          if (waiting) ...[
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(gradient: Brand.gradient, borderRadius: BorderRadius.circular(22)),
              child: Column(
                children: [
                  Text('Share this code', style: context.text.bodyMedium?.copyWith(color: Colors.white)),
                  FittedBox(child: SelectableText(room.code, style: context.text.displaySmall?.copyWith(color: Brand.saffron, letterSpacing: 6))),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: Colors.white, iconColor: Colors.white), icon: const Icon(Icons.copy), label: const Text('Copy code'),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: room.code));
                      showMessage(context, 'Code copied');
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            AsyncButton(label: 'Invite by username', icon: Icons.person_add_alt, outlined: true, onPressed: () => _invite(room.code)),
          ],
          if (finished)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                winners.isEmpty ? 'No winner this time' : winners.length > 1 ? 'A tie at the top' : winners.first.uid == me ? 'You won!' : '${winners.first.username} wins',
                style: context.text.headlineMedium,
              ),
            ),
          SectionTitle(waiting ? 'Players' : 'Scores'),
          for (final (i, p) in room.players.indexed)
            AnimatedContainer(
              key: ValueKey(p.uid), duration: const Duration(milliseconds: 250), margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: room.winnerIds.contains(p.uid) ? Brand.saffron.withValues(alpha: 0.28) : context.colors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(16), border: Border.all(color: context.colors.outlineVariant),
              ),
              child: Row(
                children: [
                  if (!waiting) SizedBox(width: 30, child: Text('${i + 1}', style: context.text.titleMedium)),
                  Avatar(name: p.username, url: p.photoUrl, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.uid == me ? '${p.username} (you)' : p.username, style: context.text.titleSmall),
                        Text(waiting ? (p.uid == room.hostId ? 'Host' : 'Ready') : p.finished ? '${p.correct} of ${room.total} right' : 'Question ${(p.answered + 1).clamp(1, room.total)} of ${room.total}', style: context.text.bodySmall),
                      ],
                    ),
                  ),
                  if (!waiting) AnimatedCount(p.score, style: context.text.titleLarge),
                ],
              ),
            ),
          const SizedBox(height: 18),
          if (waiting && host)
            AsyncButton(label: room.players.length < 2 ? 'Waiting for players' : 'Start the game', enabled: room.players.length > 1, onPressed: () => backend.call('startRoom', {'code': room.code}))
          else if (waiting)
            const Text('The host will start the game.', textAlign: TextAlign.center)
          else if (!finished && mine?.finished == false)
            FilledButton(onPressed: () => context.push('/play/room/${room.code}'), child: const Text('Go to the questions'))
          else if (!finished)
            const Text('You are done. Waiting for the others.', textAlign: TextAlign.center)
          else
            FilledButton(onPressed: () => context.go('/rooms'), child: const Text('Play another')),
          if (waiting)
            TextButton(
              onPressed: () {
                backend.call('leaveRoom', {'code': room.code}).ignore();
                context.go('/rooms');
              },
              child: const Text('Leave room'),
            ),
        ],
      ),
    );
  }

  Future<void> _invite(String code) async {
    final name = TextEditingController();
    final username = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Invite a player'),
        content: TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Username'), onSubmitted: (v) => Navigator.pop(c, v)),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, name.text), child: const Text('Send invitation'))],
      ),
    );
    if (username == null || username.trim().isEmpty) return;
    await ref.read(backendProvider).call('inviteToRoom', {'code': code, 'username': username.trim()});
    if (mounted) showMessage(context, 'Invitation sent to ${username.trim()}');
  }
}
