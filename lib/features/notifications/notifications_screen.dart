import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import '../../domain/models.dart';
import '../quiz/result_screen.dart';
import '../voice/voice_controller.dart';
import '../voice/voice_widgets.dart';

/// Only screens a notification may open, whatever its data says.
bool isSafeRoute(String route) => RegExp(r'^/(home|explore|leaderboard|achievements|notifications|rooms/[A-Z0-9]{6})$').hasMatch(route);

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  /// Remembered so new items stay highlighted while the list is open.
  late final DateTime? _seenBefore = ref.read(userProvider).valueOrNull?.notificationsSeenAt;

  @override
  void initState() {
    super.initState();
    _seenBefore;
    final uid = ref.read(uidProvider);
    if (uid != null) ref.read(profileServiceProvider).markNotificationsSeen(uid).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(notificationsProvider);
    return VoiceScope(
      surface: VoiceSurface(
        describe: (ar) {
          final list = items.valueOrNull ?? const <AppNotification>[];
          return list.isEmpty ? (ar ? 'لا توجد إشعارات.' : 'No notifications.') : list.take(5).map((n) => '${n.title}. ${n.body}').join('. ');
        },
      ),
      child: Scaffold(
        appBar: AppBar(title: const Text('Notifications'), actions: [const VoiceButton(compact: true), IconButton(tooltip: 'Notification settings', icon: const Icon(Icons.tune), onPressed: () => context.push('/settings'))]),
        bottomNavigationBar: const VoiceBar(),
        body: AsyncView(
          items,
          onRetry: () => ref.invalidate(notificationsProvider),
          builder: (list) => list.isEmpty
              ? const Message(icon: Icons.notifications_none, title: 'Nothing new', body: 'Challenges, badges and invitations will appear here.')
              : ListView.builder(
                  itemCount: list.length, padding: const EdgeInsets.only(bottom: 24),
                  itemBuilder: (_, i) {
                    final n = list[i];
                    final fresh = _seenBefore == null || (n.createdAt?.isAfter(_seenBefore) ?? true);
                    final tile = ListTile(
                      leading: Icon(_icon(n.type), color: fresh ? context.colors.primary : context.colors.onSurfaceVariant),
                      title: Text(n.title, style: fresh ? context.text.titleSmall : context.text.bodyLarge),
                      subtitle: Text('${n.body}${n.createdAt == null ? '' : '\n${timeAgo(n.createdAt!)}'}'),
                      onTap: isSafeRoute(n.route) ? () => context.push(n.route) : null,
                    );
                    return Constrained(
                      child: n.isBroadcast
                          ? tile
                          : Dismissible(
                              key: ValueKey(n.id), background: ColoredBox(color: context.app.badSoft),
                              onDismissed: (_) => FirebaseFirestore.instance.doc('notifications/${n.id}').delete(), child: tile,
                            ),
                    );
                  },
                ),
        ),
      ),
    );
  }

  IconData _icon(String type) => switch (type) {
    'achievement' => Icons.military_tech_outlined, 'streak' => Icons.local_fire_department_outlined, 'weekly' => Icons.insights,
    'room' => Icons.groups_outlined, 'daily' => Icons.bolt, 'new_quiz' => Icons.quiz_outlined, _ => Icons.campaign_outlined,
  };
}
