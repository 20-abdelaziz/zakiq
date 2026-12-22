import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import 'voice_controller.dart';

/// The microphone button. Leads to activation until that step is complete.
class VoiceButton extends ConsumerWidget {
  const VoiceButton({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(voiceOnProvider)) return const SizedBox.shrink();
    final unlocked = ref.watch(userProvider.select((u) => u.valueOrNull?.voiceUnlocked ?? false));
    final phase = ref.watch(voiceProvider.select((v) => v.phase));
    final (icon, label) = switch (phase) {
      VoicePhase.listening => (Icons.stop, 'Stop listening'),
      VoicePhase.speaking => (Icons.stop, 'Stop speaking'),
      _ => (Icons.mic, unlocked ? 'Voice assistant' : 'Set up the voice assistant'),
    };
    void press() => unlocked ? ref.read(voiceProvider).toggle() : context.push('/voice-setup');
    if (compact) return IconButton(tooltip: label, icon: Icon(icon), onPressed: press);
    return FloatingActionButton(
      heroTag: 'voice', tooltip: label, backgroundColor: phase == VoicePhase.listening ? context.colors.error : Brand.saffron,
      foregroundColor: phase == VoicePhase.listening ? context.colors.onError : Brand.ink, onPressed: press, child: Icon(icon, size: 28),
    );
  }
}

/// Says plainly whether the microphone is open or the assistant is talking.
class VoiceBar extends ConsumerWidget {
  const VoiceBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final voice = ref.watch(voiceProvider);
    final visible = voice.phase != VoicePhase.idle || voice.notice != null;
    final text = switch (voice.phase) {
      VoicePhase.listening => voice.heard.isEmpty ? voice.say('Listening', 'أستمع إليك') : voice.heard,
      VoicePhase.speaking => voice.say('Speaking', 'أتحدث الآن'),
      VoicePhase.paused => voice.say('Paused', 'متوقف مؤقتًا'),
      VoicePhase.idle => voice.notice ?? '',
    };
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      alignment: Alignment.bottomCenter,
      child: !visible
          ? const SizedBox(width: double.infinity)
          : Material(
              color: Brand.ink,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                child: Row(
                  children: [
                    if (voice.phase == VoicePhase.idle) const Icon(Icons.info_outline, color: Brand.saffron) else VoiceWave(phase: voice.phase),
                    const SizedBox(width: 12),
                    Expanded(child: Semantics(liveRegion: true, child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium?.copyWith(color: Colors.white)))),
                    if (voice.phase == VoicePhase.speaking) IconButton(tooltip: 'Pause', color: Colors.white, icon: const Icon(Icons.pause), onPressed: voice.pause),
                    if (voice.phase == VoicePhase.paused) IconButton(tooltip: 'Resume', color: Colors.white, icon: const Icon(Icons.play_arrow), onPressed: voice.resume),
                    IconButton(tooltip: 'Stop the assistant', color: Colors.white, icon: const Icon(Icons.close), onPressed: voice.stop),
                  ],
                ),
              ),
            ),
    );
  }
}

class VoiceWave extends StatefulWidget {
  const VoiceWave({super.key, required this.phase});
  final VoicePhase phase;

  @override
  State<VoiceWave> createState() => _VoiceWaveState();
}

class _VoiceWaveState extends State<VoiceWave> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));

  void _sync() => widget.phase == VoicePhase.paused || reduceMotion(context) ? _c.stop() : _c.repeat();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(VoiceWave old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 4; i++)
          Container(
            width: 4, height: 8 + 14 * (0.5 - (((_c.value + i * 0.22) % 1) - 0.5).abs()) * 2, margin: const EdgeInsets.only(right: 3),
            decoration: BoxDecoration(color: widget.phase == VoicePhase.listening ? const Color(0xFFFF9A86) : Brand.saffron, borderRadius: BorderRadius.circular(3)),
          ),
      ],
    ),
  );
}

/// Registers a [VoiceSurface] while its screen is on top.
class VoiceScope extends ConsumerStatefulWidget {
  const VoiceScope({super.key, required this.surface, required this.child});
  final VoiceSurface surface;
  final Widget child;

  @override
  ConsumerState<VoiceScope> createState() => _VoiceScopeState();
}

class _VoiceScopeState extends ConsumerState<VoiceScope> {
  late final VoiceController _voice = ref.read(voiceProvider);
  late final VoiceSurface _proxy = VoiceSurface(
    describe: (ar) => widget.surface.describe(ar),
    onSpeech: (h, c) => widget.surface.onSpeech?.call(h, c) ?? false,
    hints: widget.surface.hints,
  );

  bool _entered = false;

  /// Hidden tabs stay mounted with their tickers off, so that tells them apart.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.of(context);
    if (visible == _entered) return;
    _entered = visible;
    visible ? _voice.enter(_proxy) : _voice.leave(_proxy);
  }

  @override
  void dispose() {
    _voice.leave(_proxy);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
