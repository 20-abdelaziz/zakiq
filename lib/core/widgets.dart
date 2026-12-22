import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models.dart';
import 'errors.dart';
import 'theme.dart';

bool reduceMotion(BuildContext context) => MediaQuery.disableAnimationsOf(context);

/// Centres content and stops it stretching on tablets.
class Constrained extends StatelessWidget {
  const Constrained({super.key, required this.child, this.maxWidth = 720});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) =>
      Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child));
}

/// Loading, error and data states for any async value.
class AsyncView<T> extends StatelessWidget {
  const AsyncView(this.value, {super.key, required this.builder, this.onRetry, this.loadingHeight});
  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;
  final double? loadingHeight;

  @override
  Widget build(BuildContext context) => value.when(
    skipLoadingOnReload: true,
    data: builder,
    loading: () => SizedBox(height: loadingHeight, child: const Center(child: Padding(padding: EdgeInsets.all(32), child: BrandLoader()))),
    error: (e, _) => Message(icon: Icons.cloud_off_outlined, title: 'Could not load this', body: friendlyError(e), action: onRetry == null ? null : 'Try again', onAction: onRetry),
  );
}

/// An empty, error or information state.
class Message extends StatelessWidget {
  const Message({super.key, required this.icon, required this.title, this.body, this.action, this.onAction});
  final IconData icon;
  final String title;
  final String? body, action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: context.colors.primary),
          const SizedBox(height: 14),
          Text(title, style: context.text.titleLarge, textAlign: TextAlign.center),
          if (body != null) ...[
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(body!, textAlign: TextAlign.center, style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant)),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 18), FilledButton(onPressed: onAction, child: Text(action!))],
        ],
      ),
    ),
  );
}

/// The logo mark, breathing gently while something loads.
class BrandLoader extends StatefulWidget {
  const BrandLoader({super.key, this.size = 56, this.light = false});
  final double size;
  final bool light;

  @override
  State<BrandLoader> createState() => _BrandLoaderState();
}

class _BrandLoaderState extends State<BrandLoader> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduceMotion(context) ? _pulse.stop() : _pulse.repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: ScaleTransition(
      scale: Tween(begin: 1.0, end: 0.86).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
      child: BrandMark(size: widget.size, light: widget.light),
    ),
  );
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 56, this.light = false});
  final double size;

  /// Use the pale ring, for dark backgrounds.
  final bool light;

  @override
  Widget build(BuildContext context) {
    final pale = light || Theme.of(context).brightness == Brightness.dark;
    return Image.asset('assets/brand/mark_${pale ? 'light' : 'dark'}.png', width: size, height: size, excludeFromSemantics: true);
  }
}

class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.url, this.size = 44});
  final String name;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    // A steady colour per player keeps default avatars distinguishable.
    final hue = name.codeUnits.fold(0, (h, c) => (h * 31 + c) % 360).toDouble();
    final fallback = ColoredBox(
      color: HSLColor.fromAHSL(1, hue, 0.35, 0.36).toColor(),
      child: Center(
        child: name.isEmpty
            ? Icon(Icons.person, color: Colors.white, size: size * 0.55)
            : Text(name.characters.first.toUpperCase(), textScaler: TextScaler.noScaling, style: TextStyle(color: Colors.white, fontSize: size * 0.42, fontWeight: FontWeight.w600)),
      ),
    );
    return ExcludeSemantics(
      child: ClipOval(
        child: SizedBox.square(
          dimension: size,
          child: url == null
              ? fallback
              : Image.network(url!, fit: BoxFit.cover, cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(), errorBuilder: (_, _, _) => fallback, loadingBuilder: (_, child, p) => p == null ? child : fallback),
        ),
      ),
    );
  }
}

/// Counts up to its value. Screen readers get the final number at once.
class AnimatedCount extends StatelessWidget {
  const AnimatedCount(this.value, {super.key, this.style, this.prefix = '', this.suffix = ''});
  final int value;
  final TextStyle? style;
  final String prefix, suffix;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: reduceMotion(context) ? value.toDouble() : 0, end: value.toDouble()),
    duration: const Duration(milliseconds: 900),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) => Text('$prefix${v.round()}$suffix', semanticsLabel: '$prefix$value$suffix', style: style),
  );
}

class ProgressBar extends StatelessWidget {
  const ProgressBar(this.value, {super.key, this.height = 10, this.color, this.background, this.label});
  final double value;
  final double height;
  final Color? color, background;
  final String? label;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value.clamp(0, 1)),
    duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 700),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) => LinearProgressIndicator(
      value: v, minHeight: height, borderRadius: BorderRadius.circular(height), color: color ?? context.colors.primary,
      backgroundColor: background ?? context.colors.surfaceContainerHigh, semanticsLabel: label,
    ),
  );
}

/// A card that dips slightly when pressed.
class TapCard extends StatefulWidget {
  const TapCard({super.key, required this.child, this.onTap, this.color, this.padding = const EdgeInsets.all(16), this.semanticLabel});
  final Widget child;
  final VoidCallback? onTap;
  final Color? color;
  final EdgeInsets padding;
  final String? semanticLabel;

  @override
  State<TapCard> createState() => _TapCardState();
}

class _TapCardState extends State<TapCard> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: _down && !reduceMotion(context) ? 0.97 : 1,
    duration: const Duration(milliseconds: 110),
    child: Card(
      color: widget.color,
      child: InkWell(
        onTap: widget.onTap,
        onHighlightChanged: (v) => setState(() => _down = v),
        child: Semantics(
          button: widget.onTap != null, label: widget.semanticLabel, excludeSemantics: widget.semanticLabel != null,
          child: Padding(padding: widget.padding, child: widget.child),
        ),
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 26, bottom: 10),
    child: Row(
      children: [
        Expanded(child: Semantics(header: true, child: Text(title, style: context.text.titleLarge))),
        if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
      ],
    ),
  );
}

class DifficultyTag extends StatelessWidget {
  const DifficultyTag(this.difficulty, {super.key});
  final Difficulty difficulty;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 4, height: 6.0 + i * 3, margin: const EdgeInsets.only(right: 2),
                decoration: BoxDecoration(color: i <= difficulty.index ? context.colors.primary : context.colors.outlineVariant, borderRadius: BorderRadius.circular(2)),
              ),
          ],
        ),
      ),
      const SizedBox(width: 5),
      Text(difficulty.label, style: context.text.labelMedium),
    ],
  );
}

/// A button that shows progress and blocks double taps while its work runs.
class AsyncButton extends StatefulWidget {
  const AsyncButton({super.key, required this.label, required this.onPressed, this.icon, this.outlined = false, this.enabled = true});
  final String label;
  final Future<void> Function() onPressed;
  final IconData? icon;
  final bool outlined, enabled;

  @override
  State<AsyncButton> createState() => AsyncButtonState();
}

class AsyncButtonState extends State<AsyncButton> {
  bool _busy = false;

  /// Also called by forms, so the keyboard's done key acts like a tap.
  Future<void> run() async {
    if (_busy || !widget.enabled) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed();
    } catch (e) {
      if (mounted && !isCancelled(e)) showMessage(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = _busy || !widget.enabled ? null : run;
    final child = _busy
        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[Icon(widget.icon, size: 20), const SizedBox(width: 8)],
              Flexible(child: Text(widget.label, textAlign: TextAlign.center)),
            ],
          );
    return widget.outlined ? OutlinedButton(onPressed: onPressed, child: child) : FilledButton(onPressed: onPressed, child: child);
  }
}

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<bool> confirm(BuildContext context, {required String title, required String body, required String action, String cancel = 'Cancel', bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title), content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(cancel)),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: c.colors.error, foregroundColor: c.colors.onError) : null,
            onPressed: () => Navigator.pop(c, true), child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// A ring with a value inside, used for scores and levels.
class ScoreRing extends StatelessWidget {
  const ScoreRing({super.key, required this.value, required this.child, this.size = 160, this.stroke = 14, this.color, this.track});
  final double value, size, stroke;
  final Widget child;
  final Color? color, track;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotion(context) ? value : 0, end: value.clamp(0, 1)),
      duration: const Duration(milliseconds: 1000),
      curve: Curves.easeOutCubic,
      builder: (_, v, inner) => CustomPaint(painter: _RingPainter(v, stroke, color ?? Brand.saffron, track ?? context.colors.surfaceContainerHigh), child: inner),
      // Shrinks rather than spilling over the ring when text is enlarged.
      child: Center(child: SizedBox.square(dimension: (size - stroke * 2) * 0.76, child: FittedBox(fit: BoxFit.scaleDown, child: child))),
    ),
  );
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.value, this.stroke, this.color, this.track);
  final double value, stroke;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()..style = PaintingStyle.stroke..strokeWidth = stroke..strokeCap = StrokeCap.round;
    canvas.drawArc(rect.deflate(stroke / 2), 0, math.pi * 2, false, paint..color = track);
    if (value > 0) canvas.drawArc(rect.deflate(stroke / 2), -math.pi / 2, math.pi * 2 * value, false, paint..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color || old.track != track;
}
