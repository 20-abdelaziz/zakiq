import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import '../../domain/models.dart';
import '../voice/voice_controller.dart';
import '../voice/voice_widgets.dart';

class LeaderboardScreen extends ConsumerStatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  ConsumerState<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends ConsumerState<LeaderboardScreen> {
  String _period = 'week';
  String? _category;

  String get _board => switch (_period) { 'week' => weeklyBoard(), 'month' => monthlyBoard(), 'subject' => 'category_$_category', _ => 'global' };

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(userProvider).valueOrNull;
    final categories = ref.watch(categoriesProvider).valueOrNull ?? const <Category>[];
    _category ??= categories.firstOrNull?.id;
    final myRank = ref.watch(myRankProvider(_board));
    final rank = myRank.valueOrNull;
    final entries = ref.watch(leaderboardProvider(_board));

    return VoiceScope(
      surface: VoiceSurface(
        describe: (ar) {
          final top = entries.valueOrNull?.take(3).map((e) => e.username).join(', ') ?? '';
          return ar ? 'الأوائل: $top. ${rank == null ? '' : 'ترتيبك $rank.'}' : 'Top players: $top. ${rank == null ? '' : 'You are number $rank.'}';
        },
      ),
      child: SafeArea(
        bottom: false,
        child: Constrained(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Leaderboard', style: context.text.headlineMedium),
                    const SizedBox(height: 14),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [ButtonSegment(value: 'week', label: Text('Week')), ButtonSegment(value: 'month', label: Text('Month')), ButtonSegment(value: 'all', label: Text('All')), ButtonSegment(value: 'subject', label: Text('Subject'))],
                      selected: {_period}, onSelectionChanged: (s) => setState(() => _period = s.first),
                    ),
                    if (_period == 'subject') ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: _category, isExpanded: true, decoration: const InputDecoration(labelText: 'Subject'),
                        items: [for (final c in categories) DropdownMenuItem(value: c.id, child: Text(c.name))], onChanged: (v) => setState(() => _category = v),
                      ),
                    ],
                    const SizedBox(height: 8),
                  ],
                ),
              ),
              Expanded(
                child: AsyncView(
                  entries,
                  onRetry: () => ref.invalidate(leaderboardProvider(_board)),
                  builder: (list) => list.isEmpty
                      ? const SingleChildScrollView(child: Message(icon: Icons.emoji_events_outlined, title: 'Nobody is here yet', body: 'Finish a quiz to take first place.'))
                      : ListView.builder(padding: const EdgeInsets.fromLTRB(12, 0, 12, 96), itemCount: list.length, itemBuilder: (_, i) => LeaderRow(rankOf(list, i), list[i], isMe: list[i].uid == me?.uid)),
                ),
              ),
              if (me != null)
                Material(
                  color: context.colors.surfaceContainer,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 90, 12),
                    child: me.isGuest
                        ? Row(children: [const Expanded(child: Text('Guests are not ranked.')), TextButton(onPressed: () => context.push('/sign-up'), child: const Text('Create account'))])
                        : Text(rank != null ? 'Your rank: #$rank' : myRank.hasValue ? 'You are not on this board yet.' : myRank.isLoading ? 'Finding your rank' : 'Your rank is not available.', style: context.text.titleSmall),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Players on equal XP share a rank.
int rankOf(List<LeaderEntry> list, int index) => list.indexWhere((e) => e.xp == list[index].xp) + 1;

class LeaderRow extends StatelessWidget {
  const LeaderRow(this.rank, this.entry, {super.key, this.isMe = false});
  final int rank;
  final LeaderEntry entry;
  final bool isMe;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Container(
      decoration: BoxDecoration(color: isMe ? Brand.saffron.withValues(alpha: 0.22) : null, borderRadius: BorderRadius.circular(14)),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      child: Row(
        children: [
          SizedBox(
            width: 38,
            child: rank <= 3
                ? Icon(Icons.emoji_events, semanticLabel: 'Rank $rank', color: const [Color(0xFFE0A100), Color(0xFF8A9499), Color(0xFFB0703A)][rank - 1])
                : Text('$rank', textAlign: TextAlign.center, style: context.text.titleSmall),
          ),
          const SizedBox(width: 6),
          Avatar(name: entry.username, url: entry.photoUrl, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(isMe ? '${entry.username} (you)' : entry.username, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
                Text('Level ${entry.level}', style: context.text.bodySmall),
              ],
            ),
          ),
          Text('${entry.xp} XP', style: context.text.titleSmall),
        ],
      ),
    ),
  );
}

class LeaderPreview extends ConsumerWidget {
  const LeaderPreview({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(uidProvider);
    return AsyncView(
      ref.watch(leaderboardProvider(weeklyBoard())),
      loadingHeight: 120,
      builder: (list) => Card(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: list.isEmpty
              ? const Padding(padding: EdgeInsets.all(14), child: Text('No scores this week yet. Yours could be first.'))
              : Column(children: [for (var i = 0; i < list.length && i < 3; i++) LeaderRow(rankOf(list, i), list[i], isMe: list[i].uid == me)]),
        ),
      ),
    );
  }
}
