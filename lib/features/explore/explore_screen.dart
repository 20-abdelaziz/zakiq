import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/quiz_widgets.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import '../../domain/models.dart';
import '../home/home_screen.dart';
import '../voice/voice_controller.dart';
import '../voice/voice_widgets.dart';

class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key, this.categoryId});
  final String? categoryId;

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  final _search = TextEditingController();
  Difficulty? _level;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider).valueOrNull ?? const <Category>[];
    final names = {for (final c in categories) c.id: c.name};
    final query = _search.text.trim().toLowerCase();
    final browsing = widget.categoryId == null && query.isEmpty && _level == null;

    return VoiceScope(
      surface: VoiceSurface(
        hints: const ['search science'],
        describe: (ar) => '${ar ? 'الأقسام' : 'Subjects'}: ${names.values.join(', ')}.',
      ),
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 96),
          children: [
            Constrained(
              maxWidth: 900,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SearchBar(
                    controller: _search, hintText: 'Search quizzes and subjects', leading: const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.search)),
                    elevation: const WidgetStatePropertyAll(0), onChanged: (_) => setState(() {}),
                    trailing: [if (query.isNotEmpty) IconButton(tooltip: 'Clear search', icon: const Icon(Icons.close), onPressed: () => setState(_search.clear))],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8, runSpacing: 4,
                    children: [
                      if (widget.categoryId != null) InputChip(label: Text(names[widget.categoryId] ?? 'Subject'), onDeleted: () => context.go('/explore'), deleteButtonTooltipMessage: 'Show all subjects'),
                      for (final d in Difficulty.values) FilterChip(label: Text(d.label), selected: _level == d, onSelected: (on) => setState(() => _level = on ? d : null)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (browsing)
                    const CategoryGrid()
                  else
                    AsyncView(
                      ref.watch(quizzesProvider),
                      onRetry: () => ref.invalidate(quizzesProvider),
                      builder: (quizzes) {
                        final found = quizzes.where((q) =>
                            (widget.categoryId == null || q.categoryId == widget.categoryId) && (_level == null || q.difficulty == _level) &&
                            (query.isEmpty || '${q.title} ${q.description} ${names[q.categoryId]}'.toLowerCase().contains(query))).toList();
                        if (found.isEmpty) return const Message(icon: Icons.search_off, title: 'No quizzes match', body: 'Try another word, or remove a filter.');
                        return Column(children: [for (final q in found) Padding(padding: const EdgeInsets.only(bottom: 10), child: QuizTile(q))]);
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
