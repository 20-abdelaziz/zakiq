import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import 'voice_controller.dart';

enum _Step { explain, camera, accessible, done }

/// Activation of the voice assistant: a live photo, or an equal alternative for
/// anyone who cannot use the camera. The photo is deleted as soon as it is taken.
class VoiceSetupScreen extends ConsumerStatefulWidget {
  const VoiceSetupScreen({super.key});

  @override
  ConsumerState<VoiceSetupScreen> createState() => _VoiceSetupScreenState();
}

class _VoiceSetupScreenState extends ConsumerState<VoiceSetupScreen> with WidgetsBindingObserver {
  _Step _step = _Step.explain;
  CameraController? _camera;
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera?.dispose();
    super.dispose();
  }

  /// Never hold the camera while the app is in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _step == _Step.camera) {
      _closeCamera();
      setState(() => _step = _Step.explain);
    }
  }

  void _closeCamera() {
    _camera?.dispose();
    _camera = null;
  }

  Future<void> _openCamera() async {
    setState(() => _problem = null);
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw CameraException('NoCamera', null);
      final front = cameras.where((c) => c.lensDirection == CameraLensDirection.front).firstOrNull;
      final controller = CameraController(front ?? cameras.first, ResolutionPreset.medium, enableAudio: false);
      await controller.initialize();
      if (!mounted) return controller.dispose();
      setState(() {
        _camera = controller;
        _step = _Step.camera;
      });
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() => _problem = e.code.contains('AccessDenied') || e.code.contains('NotAllowed')
          ? 'Camera access is off. Allow it in your device settings, or continue without the camera.'
          : 'The camera is not available. You can continue without it.');
    }
  }

  Future<void> _capture() async {
    final picture = _camera!.takePicture();
    // Nothing is uploaded or kept: the live capture itself is the step. The file
    // goes even if it arrives after we stopped waiting.
    final captured = picture.then((photo) async {
      if (!kIsWeb) await File(photo.path).delete();
    });
    try {
      await captured.timeout(const Duration(seconds: 15));
    } on Exception {
      captured.ignore();
      _closeCamera();
      if (mounted) {
        setState(() {
          _step = _Step.explain;
          _problem = 'The camera did not respond. Try again, or continue without it.';
        });
      }
      return;
    }
    await _activate('camera');
    _closeCamera();
  }

  Future<void> _activate(String method) async {
    await ref.read(backendProvider).call('setVoiceAccess', {'enabled': true, 'method': method});
    ref.read(voiceOnProvider.notifier).set(true);
    if (mounted) setState(() => _step = _Step.done);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Voice assistant')),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Constrained(
          maxWidth: 480,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: Column(
              key: ValueKey(_step),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: switch (_step) {
                _Step.explain => _explain(context),
                _Step.camera => _cameraStep(context),
                _Step.accessible => _accessible(context),
                _Step.done => _done(context),
              },
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _explain(BuildContext context) => [
    Text('Take one live photo to turn it on', style: context.text.headlineSmall),
    const SizedBox(height: 10),
    Text('This confirms that someone is holding the device before the microphone can be used.', style: context.text.bodyLarge),
    const SizedBox(height: 20),
    const _Fact(Icons.photo_camera_outlined, 'The photo is taken here, with your camera. Gallery photos are not accepted.'),
    const _Fact(Icons.delete_outline, 'It is deleted straight away. It is never uploaded, stored or analysed.'),
    const _Fact(Icons.info_outline, 'It does not check who you are or how old you are.'),
    const _Fact(Icons.tune, 'You can turn the assistant off at any time in Settings.'),
    if (_problem != null) ...[const SizedBox(height: 8), Semantics(liveRegion: true, child: Text(_problem!, style: context.text.bodyMedium?.copyWith(color: context.colors.error)))],
    const SizedBox(height: 22),
    AsyncButton(label: 'Open the camera', icon: Icons.photo_camera_outlined, onPressed: _openCamera),
    const SizedBox(height: 10),
    OutlinedButton(onPressed: () => setState(() => _step = _Step.accessible), child: const Text('I cannot use the camera')),
  ];

  List<Widget> _cameraStep(BuildContext context) => [
    Text('Look at the camera', style: context.text.headlineSmall),
    const SizedBox(height: 16),
    ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
        child: Semantics(label: 'Camera preview', image: true, child: Center(child: CameraPreview(_camera!))),
      ),
    ),
    const SizedBox(height: 20),
    AsyncButton(label: 'Take the photo', icon: Icons.camera, onPressed: _capture),
    TextButton(onPressed: () => setState(() { _closeCamera(); _step = _Step.explain; }), child: const Text('Cancel')),
  ];

  List<Widget> _accessible(BuildContext context) => [
    Text('Turn it on without a photo', style: context.text.headlineSmall),
    const SizedBox(height: 10),
    Text('You get exactly the same assistant. By continuing you confirm that you want this device to listen when you press the microphone button.', style: context.text.bodyLarge),
    const SizedBox(height: 24),
    AsyncButton(label: 'Confirm and turn on', icon: Icons.check, onPressed: () => _activate('accessible')),
    TextButton(onPressed: () => setState(() => _step = _Step.explain), child: const Text('Back')),
  ];

  List<Widget> _done(BuildContext context) => [
    Icon(Icons.check_circle_outline, size: 56, color: context.app.good),
    const SizedBox(height: 14),
    Text('The voice assistant is ready', textAlign: TextAlign.center, style: context.text.headlineSmall),
    const SizedBox(height: 10),
    Text('Your device will ask for the microphone the first time. Say "help" to hear what you can do.', textAlign: TextAlign.center, style: context.text.bodyLarge),
    const SizedBox(height: 22),
    SegmentedButton<String>(
      segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'ar', label: Text('العربية'))],
      selected: {ref.watch(voiceLanguageProvider)},
      onSelectionChanged: (s) => ref.read(voiceLanguageProvider.notifier).set(s.first),
    ),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Relaxed timing'), subtitle: const Text('Three times longer to answer, without the speed bonus'),
      value: ref.watch(relaxedTimingProvider), onChanged: ref.read(relaxedTimingProvider.notifier).set,
    ),
    const SizedBox(height: 14),
    FilledButton.icon(
      icon: const Icon(Icons.mic), label: const Text('Start talking'),
      onPressed: () {
        context.pop();
        ref.read(voiceProvider).listen();
      },
    ),
  ];
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Icon(icon, color: context.colors.primary), const SizedBox(width: 14), Expanded(child: Text(text, style: context.text.bodyMedium))],
    ),
  );
}
