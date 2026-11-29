import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

/// Development helpers, switched on with `--dart-define` and inert otherwise.
abstract final class DevTools {
  /// `FELIX_DECK_AUTOPLAY=/a.wav:/b.wav` loads and plays those files at
  /// start-up. The app is sandboxed, so they must be inside its container.
  static const String autoplay = String.fromEnvironment('FELIX_DECK_AUTOPLAY');

  /// `FELIX_DECK_OUTPUT_DEVICE=BlackHole` plays through the first output
  /// device whose name contains that text instead of the system default.
  /// Useful for recording the output through a loopback device.
  static const String outputDevice = String.fromEnvironment(
    'FELIX_DECK_OUTPUT_DEVICE',
  );

  /// `FELIX_DECK_SKIN=/path/skin.wsz` applies that skin at start-up, as if
  /// it had been chosen from the options menu.
  static const String skin = String.fromEnvironment('FELIX_DECK_SKIN');

  /// `FELIX_DECK_OPEN_PANELS=true` opens the equalizer and playlist at
  /// start-up.
  static const bool openPanels = bool.fromEnvironment('FELIX_DECK_OPEN_PANELS');

  /// `FELIX_DECK_CAPTURE_DIR=/dir` makes every window save a PNG of itself
  /// there a few seconds after it starts. Debug builds only: it reads the
  /// render tree's debug layer.
  static const String captureDir = String.fromEnvironment(
    'FELIX_DECK_CAPTURE_DIR',
  );

  /// Saves `<captureDir>/<name>.png` after [delay], if capturing is enabled.
  static void scheduleCapture(
    String name, {
    Duration delay = const Duration(seconds: 5),
  }) {
    if (!kDebugMode || captureDir.isEmpty) return;
    Timer(delay, () => unawaited(_capture(name)));
  }

  static Future<void> _capture(String name) async {
    final view = RendererBinding.instance.renderViews.first;
    // ignore: invalid_use_of_protected_member
    final layer = view.layer! as OffsetLayer;
    final ratio = view.flutterView.devicePixelRatio;
    // The root layer is already in physical pixels.
    final image = await layer.toImage(Offset.zero & (view.size * ratio));
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$captureDir/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    debugPrint('DevTools: captured $name.png');
  }
}
