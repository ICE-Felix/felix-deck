import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:icefelix_window_manager/icefelix_window_manager.dart';

import '../clock.dart';
import '../player_engine.dart';
import '../spectrum.dart';
import 'skin_widgets.dart';
import 'wsz_skin.dart';

/// Sprites of the main window, at their positions in the classic layout.
abstract final class MainSprites {
  static const background = Sprite('main', 0, 0, 275, 116);
  static const title = Sprite('titlebar', 27, 15, 275, 14);
  static const titleFocused = Sprite('titlebar', 27, 0, 275, 14);
  static const shade = Sprite('titlebar', 27, 42, 275, 14);
  static const shadeFocused = Sprite('titlebar', 27, 29, 275, 14);
  static const options = Sprite('titlebar', 0, 0, 9, 9);
  static const optionsDown = Sprite('titlebar', 0, 9, 9, 9);
  static const minimize = Sprite('titlebar', 9, 0, 9, 9);
  static const minimizeDown = Sprite('titlebar', 9, 9, 9, 9);
  static const shadeButton = Sprite('titlebar', 0, 18, 9, 9);
  static const shadeButtonDown = Sprite('titlebar', 9, 18, 9, 9);
  static const unshadeButton = Sprite('titlebar', 0, 27, 9, 9);
  static const unshadeButtonDown = Sprite('titlebar', 9, 27, 9, 9);
  static const close = Sprite('titlebar', 18, 0, 9, 9);
  static const closeDown = Sprite('titlebar', 18, 9, 9, 9);
  static const clutter = Sprite('titlebar', 304, 0, 8, 43);
  static const clutterOnTop = Sprite('titlebar', 312, 55, 8, 7);
  static const clutterOptions = Sprite('titlebar', 304, 47, 8, 8);
  static const clutterInfo = Sprite('titlebar', 320, 62, 8, 7);
  static const clutterDouble = Sprite('titlebar', 328, 69, 8, 8);
  static const clutterVis = Sprite('titlebar', 336, 77, 8, 7);
  static const shadePositionThumb = Sprite('titlebar', 20, 36, 3, 7);
  static const shadePositionThumbLeft = Sprite('titlebar', 17, 36, 3, 7);
  static const shadePositionThumbRight = Sprite('titlebar', 23, 36, 3, 7);

  static const playing = Sprite('playpaus', 0, 0, 9, 9);
  static const paused = Sprite('playpaus', 9, 0, 9, 9);
  static const stopped = Sprite('playpaus', 18, 0, 9, 9);
  static const working = Sprite('playpaus', 39, 0, 3, 9);

  static const positionBar = Sprite('posbar', 0, 0, 248, 10);
  static const positionThumb = Sprite('posbar', 248, 0, 29, 10);
  static const positionThumbDown = Sprite('posbar', 278, 0, 29, 10);

  static const volumeThumb = Sprite('volume', 15, 422, 14, 11);
  static const volumeThumbDown = Sprite('volume', 0, 422, 14, 11);
  static Sprite volumeFrame(double value) =>
      Sprite('volume', 0, (value * 27).round() * 15.0, 68, 13);
  static const balanceThumb = Sprite('balance', 15, 422, 14, 11);
  static const balanceThumbDown = Sprite('balance', 0, 422, 14, 11);
  static Sprite balanceFrame(double balance) =>
      Sprite('balance', 9, (balance.abs() * 27).round() * 15.0, 38, 13);

  static Sprite mono({required bool on}) =>
      Sprite('monoster', 29, on ? 0 : 12, 27, 12);
  static Sprite stereo({required bool on}) =>
      Sprite('monoster', 0, on ? 0 : 12, 29, 12);

  static const previous = Sprite('cbuttons', 0, 0, 23, 18);
  static const play = Sprite('cbuttons', 23, 0, 23, 18);
  static const pause = Sprite('cbuttons', 46, 0, 23, 18);
  static const stop = Sprite('cbuttons', 69, 0, 23, 18);
  static const next = Sprite('cbuttons', 92, 0, 22, 18);
  static const eject = Sprite('cbuttons', 114, 0, 22, 16);

  static Sprite shuffle({required bool on, required bool down}) =>
      Sprite('shufrep', 28, (on ? 30 : 0) + (down ? 15 : 0), 47, 15);
  static Sprite repeat({required bool on, required bool down}) =>
      Sprite('shufrep', 0, (on ? 30 : 0) + (down ? 15 : 0), 28, 15);
  static Sprite eqButton({required bool on, required bool down}) =>
      Sprite('shufrep', down ? 46 : 0, on ? 73 : 61, 23, 12);
  static Sprite plButton({required bool on, required bool down}) =>
      Sprite('shufrep', down ? 69 : 23, on ? 73 : 61, 23, 12);
}

/// Everything the main window can ask the player to do.
class MainWindowActions {
  const MainWindowActions({
    required this.openFiles,
    required this.toggleShade,
    required this.toggleEqualizer,
    required this.togglePlaylist,
    required this.toggleOnTop,
    required this.showOptions,
    required this.showInfo,
    required this.toggleDoubleSize,
    required this.showAbout,
  });

  final VoidCallback openFiles;
  final VoidCallback showInfo;
  final VoidCallback toggleDoubleSize;
  final VoidCallback showAbout;
  final VoidCallback toggleShade;
  final VoidCallback toggleEqualizer;
  final VoidCallback togglePlaylist;
  final VoidCallback toggleOnTop;
  final void Function(Offset globalPosition) showOptions;
}

/// The player window drawn from a classic skin.
class SkinMainWindow extends StatefulWidget {
  const SkinMainWindow({
    super.key,
    required this.skin,
    required this.engine,
    required this.actions,
    required this.shaded,
    required this.onTop,
    required this.equalizerOpen,
    required this.playlistOpen,
    this.doubleSize = true,
  });

  final bool doubleSize;
  final WszSkin skin;
  final PlayerEngine engine;
  final MainWindowActions actions;
  final bool shaded;
  final bool onTop;
  final bool equalizerOpen;
  final bool playlistOpen;

  @override
  State<SkinMainWindow> createState() => _SkinMainWindowState();
}

class _SkinMainWindowState extends State<SkinMainWindow> {
  final WindowManager _wm = WindowManager.instance;
  ClockMode _clockMode = ClockMode.elapsed;
  double? _scrubbing;
  bool _volumeDragging = false;
  bool _balanceDragging = false;
  VisMode _visMode = VisMode.analyzer;

  void _cycleVis() => setState(() => _visMode = _visMode.next);
  final Map<String, bool> _down = {};

  WszSkin get _skin => widget.skin;
  PlayerEngine get _engine => widget.engine;

  /// A toggle drawn by [sprite], which depends on whether it is held down.
  Widget _toggle(
    String id,
    Sprite Function({required bool down}) sprite,
    VoidCallback onTap,
  ) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (_) => setState(() => _down[id] = true),
    onTapCancel: () => setState(() => _down[id] = false),
    onTapUp: (_) => setState(() => _down[id] = false),
    onTap: onTap,
    child: SpriteView(_skin, sprite(down: _down[id] ?? false)),
  );

  Widget _button(Sprite normal, VoidCallback onTap, {double pressedDy = 18}) =>
      SkinButton(
        skin: _skin,
        normal: normal,
        pressed: normal.shift(0, pressedDy),
        onTap: onTap,
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_engine, _wm.snapshot]),
      builder: (context, _) =>
          widget.shaded ? _buildShaded(context) : _buildFull(context),
    );
  }

  /// The parts of the title bar shared by the full and shaded window.
  List<Widget> _titleButtons({required bool shaded}) => [
    placed(
      6,
      3,
      Builder(
        builder: (context) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => widget.actions.showOptions(d.globalPosition),
          child: SpriteView(_skin, MainSprites.options),
        ),
      ),
    ),
    placed(
      244,
      3,
      SkinButton(
        skin: _skin,
        normal: MainSprites.minimize,
        pressed: MainSprites.minimizeDown,
        onTap: _wm.minimize,
      ),
    ),
    placed(
      254,
      3,
      SkinButton(
        skin: _skin,
        normal: shaded ? MainSprites.unshadeButton : MainSprites.shadeButton,
        pressed: shaded
            ? MainSprites.unshadeButtonDown
            : MainSprites.shadeButtonDown,
        onTap: widget.actions.toggleShade,
      ),
    ),
    placed(
      264,
      3,
      SkinButton(
        skin: _skin,
        normal: MainSprites.close,
        pressed: MainSprites.closeDown,
        onTap: _wm.close,
      ),
    ),
  ];

  /// Dragging the window by any part that is not a control.
  Widget _dragArea(Size size) => Positioned.fill(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => _wm.startDrag(),
      onDoubleTap: widget.actions.toggleShade,
    ),
  );

  Widget _buildShaded(BuildContext context) {
    final focused = _wm.snapshot.value.isFocused;
    return SkinCanvas(
      size: const Size(275, 14),
      children: [
        SpriteView(
          _skin,
          focused ? MainSprites.shadeFocused : MainSprites.shade,
        ),
        _dragArea(const Size(275, 14)),
        ..._titleButtons(shaded: true),
        placed(
          127,
          4,
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _clockMode = _clockMode.next),
            child: ValueListenableBuilder<Duration>(
              valueListenable: _engine.position,
              builder: (context, position, _) =>
                  SkinText(_skin, _clockString(position), width: 30),
            ),
          ),
        ),
        placed(
          79,
          5,
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _cycleVis,
            child: SkinVisualizer(
              skin: _skin,
              engine: _engine,
              mode: _visMode,
              size: const Size(38, 5),
            ),
          ),
        ),
        // The small transport buttons drawn into the shaded title bar.
        for (final (id, x, width, action) in [
          ('previous', 169.0, 7.0, _engine.previous),
          ('play', 176.0, 10.0, _play),
          ('pause', 186.0, 9.0, _pause),
          ('stop', 195.0, 9.0, _engine.stop),
          ('next', 204.0, 10.0, _engine.next),
          ('eject', 215.0, 10.0, () async => widget.actions.openFiles()),
        ])
          placed(
            x,
            2,
            GestureDetector(
              key: Key('skin-shade-$id'),
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(action()),
              child: SizedBox(width: width, height: 10),
            ),
          ),
        placed(226, 4, _buildShadePosition()),
      ],
    );
  }

  /// The 17-pixel seek bar of the shaded window.
  Widget _buildShadePosition() {
    final durationMs = _engine.duration.inMilliseconds;
    void seekAt(double dx) {
      if (durationMs == 0) return;
      final v = ((dx - 1.5) / (17 - 3)).clamp(0.0, 1.0);
      _engine.seek(Duration(milliseconds: (v * durationMs).round()));
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragDown: (d) => seekAt(d.localPosition.dx),
      onHorizontalDragUpdate: (d) => seekAt(d.localPosition.dx),
      child: ValueListenableBuilder<Duration>(
        valueListenable: _engine.position,
        builder: (context, position, _) {
          final v = durationMs == 0
              ? 0.0
              : position.inMilliseconds / durationMs;
          final sprite = v < 0.25
              ? MainSprites.shadePositionThumbLeft
              : (v > 0.75
                    ? MainSprites.shadePositionThumbRight
                    : MainSprites.shadePositionThumb);
          return SizedBox(
            width: 17,
            height: 7,
            child: Stack(
              children: [
                if (durationMs > 0)
                  Positioned(
                    left: v * (17 - 3),
                    child: SpriteView(_skin, sprite),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _clockString(Duration position) => clockText(
    _clockMode,
    position: position,
    duration: _engine.duration,
    playlistRemaining: _engine.playlistRemaining(position),
  );

  Widget _buildFull(BuildContext context) {
    final focused = _wm.snapshot.value.isFocused;
    final track = _engine.currentTrack;
    final playing = _engine.isPlaying;
    final hasHandle = track != null && _engine.duration > Duration.zero;

    final title = track == null
        ? 'Felix Deck'
        : '${_engine.currentIndex + 1}. ${track.title} '
              '(${formatClockShort(_engine.duration)})';

    return SkinCanvas(
      size: const Size(275, 116),
      children: [
        SpriteView(_skin, MainSprites.background),
        _dragArea(const Size(275, 116)),
        placed(
          0,
          0,
          IgnorePointer(
            child: SpriteView(
              _skin,
              focused ? MainSprites.titleFocused : MainSprites.title,
            ),
          ),
        ),
        ..._titleButtons(shaded: false),

        // Clutter bar: O opens the options menu, A keeps the player on top.
        placed(
          10,
          22,
          IgnorePointer(child: SpriteView(_skin, MainSprites.clutter)),
        ),
        // Lit while on: A (always on top) and D (double size); O, I and V
        // light while pressed.
        if (widget.onTop)
          placed(
            10,
            33,
            IgnorePointer(child: SpriteView(_skin, MainSprites.clutterOnTop)),
          ),
        if (widget.doubleSize)
          placed(
            10,
            47,
            IgnorePointer(child: SpriteView(_skin, MainSprites.clutterDouble)),
          ),
        for (final (id, top, _, sprite) in [
          ('o', 25.0, 8.0, MainSprites.clutterOptions),
          ('i', 40.0, 7.0, MainSprites.clutterInfo),
          ('v', 55.0, 7.0, MainSprites.clutterVis),
        ])
          if (_down['clutter-$id'] ?? false)
            placed(10, top, IgnorePointer(child: SpriteView(_skin, sprite))),
        _clutterButton('o', 25, 8, onTapUp: widget.actions.showOptions),
        _clutterButton('a', 33, 7, onTap: widget.actions.toggleOnTop),
        _clutterButton('i', 40, 7, onTap: widget.actions.showInfo),
        _clutterButton('d', 47, 8, onTap: widget.actions.toggleDoubleSize),
        _clutterButton('v', 55, 7, onTap: _cycleVis),

        // Status and time.
        placed(
          26,
          28,
          SpriteView(
            _skin,
            playing
                ? MainSprites.playing
                : (hasHandle ? MainSprites.paused : MainSprites.stopped),
          ),
        ),
        if (playing) placed(24, 28, SpriteView(_skin, MainSprites.working)),
        placed(
          36,
          26,
          GestureDetector(
            key: const Key('skin-clock'),
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _clockMode = _clockMode.next),
            child: ValueListenableBuilder<Duration>(
              valueListenable: _engine.position,
              builder: (context, position, _) => CustomPaint(
                size: const Size(63, 13),
                painter: _DigitsPainter(
                  _skin,
                  _clockMode,
                  position,
                  _engine.duration,
                  _engine.playlistRemaining(position),
                  visible: track != null,
                ),
              ),
            ),
          ),
        ),

        placed(
          24,
          43,
          GestureDetector(
            key: const Key('skin-vis'),
            behavior: HitTestBehavior.opaque,
            onTap: _cycleVis,
            child: SkinVisualizer(skin: _skin, engine: _engine, mode: _visMode),
          ),
        ),
        placed(
          111,
          27,
          IgnorePointer(child: SkinMarquee(_skin, title, width: 154)),
        ),
        placed(111, 43, SkinText(_skin, _kbps(track), width: 15)),
        placed(156, 43, SkinText(_skin, _khz(), width: 10)),
        if (_skin.sheet('monoster') != null) ...[
          placed(
            212,
            41,
            SpriteView(
              _skin,
              MainSprites.mono(on: _engine.currentInfo?.isMono ?? false),
            ),
          ),
          placed(
            239,
            41,
            SpriteView(
              _skin,
              MainSprites.stereo(on: _engine.currentInfo?.isStereo ?? false),
            ),
          ),
        ],

        // Volume and (fixed, centred) balance.
        placed(
          107,
          57,
          Stack(
            children: [
              SpriteView(_skin, MainSprites.volumeFrame(_engine.volume)),
              SkinHSlider(
                skin: _skin,
                trackWidth: 68,
                height: 13,
                thumb: MainSprites.volumeThumb,
                thumbPressed: MainSprites.volumeThumbDown,
                thumbTop: 1,
                value: _engine.volume,
                dragging: _volumeDragging,
                onChanged: (v) {
                  setState(() => _volumeDragging = true);
                  _engine.setVolume(v);
                },
                onChangeEnd: (_) => setState(() => _volumeDragging = false),
              ),
            ],
          ),
        ),
        if (_skin.sheet('balance') != null)
          placed(
            177,
            57,
            GestureDetector(
              key: const Key('skin-balance'),
              onDoubleTap: () => _engine.setBalance(0),
              child: Stack(
                children: [
                  SpriteView(_skin, MainSprites.balanceFrame(_engine.balance)),
                  SkinHSlider(
                    skin: _skin,
                    trackWidth: 38,
                    height: 13,
                    thumb: MainSprites.balanceThumb,
                    thumbPressed: MainSprites.balanceThumbDown,
                    thumbTop: 1,
                    value: (_engine.balance + 1) / 2,
                    dragging: _balanceDragging,
                    onChanged: (v) {
                      setState(() => _balanceDragging = true);
                      // Snap to the centre near the middle, as the classic
                      // player does.
                      final balance = v * 2 - 1;
                      _engine.setBalance(balance.abs() < 0.08 ? 0 : balance);
                    },
                    onChangeEnd: (_) =>
                        setState(() => _balanceDragging = false),
                  ),
                ],
              ),
            ),
          ),

        placed(
          219,
          58,
          _toggle(
            'eq',
            ({required down}) =>
                MainSprites.eqButton(on: widget.equalizerOpen, down: down),
            widget.actions.toggleEqualizer,
          ),
        ),
        placed(
          242,
          58,
          _toggle(
            'pl',
            ({required down}) =>
                MainSprites.plButton(on: widget.playlistOpen, down: down),
            widget.actions.togglePlaylist,
          ),
        ),

        // Seek bar.
        placed(16, 72, _buildPositionBar(hasHandle)),

        // Transport.
        placed(16, 88, _button(MainSprites.previous, _engine.previous)),
        placed(39, 88, _button(MainSprites.play, () => _play())),
        placed(62, 88, _button(MainSprites.pause, () => _pause())),
        placed(85, 88, _button(MainSprites.stop, _engine.stop)),
        placed(108, 88, _button(MainSprites.next, _engine.next)),
        placed(
          136,
          89,
          _button(MainSprites.eject, widget.actions.openFiles, pressedDy: 16),
        ),
        placed(
          253,
          91,
          GestureDetector(
            key: const Key('skin-about'),
            behavior: HitTestBehavior.opaque,
            onTap: widget.actions.showAbout,
            child: const SizedBox(width: 13, height: 15),
          ),
        ),
        placed(
          164,
          89,
          _toggle(
            'shuffle',
            ({required down}) =>
                MainSprites.shuffle(on: _engine.shuffle, down: down),
            () => _engine.shuffle = !_engine.shuffle,
          ),
        ),
        placed(
          210,
          89,
          _toggle(
            'repeat',
            ({required down}) =>
                MainSprites.repeat(on: _engine.repeat, down: down),
            () => _engine.repeat = !_engine.repeat,
          ),
        ),
      ],
    );
  }

  Future<void> _play() async {
    if (_engine.isPlaying) {
      _engine.seek(Duration.zero);
      return;
    }
    await _engine.togglePlay();
  }

  Future<void> _pause() async {
    if (_engine.currentTrack == null) return;
    await _engine.togglePlay();
  }

  Widget _buildPositionBar(bool hasHandle) {
    final durationMs = _engine.duration.inMilliseconds;
    return Stack(
      children: [
        SpriteView(_skin, MainSprites.positionBar),
        if (hasHandle)
          ValueListenableBuilder<Duration>(
            valueListenable: _engine.position,
            builder: (context, position, _) => SkinHSlider(
              skin: _skin,
              trackWidth: 248,
              height: 10,
              thumb: MainSprites.positionThumb,
              thumbPressed: MainSprites.positionThumbDown,
              thumbTop: 0,
              dragging: _scrubbing != null,
              value:
                  _scrubbing ??
                  (durationMs == 0 ? 0 : position.inMilliseconds / durationMs),
              onChanged: (v) => setState(() => _scrubbing = v),
              onChangeEnd: (v) {
                _engine.seek(Duration(milliseconds: (v * durationMs).round()));
                setState(() => _scrubbing = null);
              },
            ),
          ),
      ],
    );
  }

  /// The sample rate shown in the main window, in kHz.
  String _khz() {
    final rate = _engine.currentInfo?.sampleRate;
    if (_engine.currentTrack == null || rate == null) return '';
    return (rate / 1000).round().clamp(0, 99).toString().padLeft(2);
  }

  Widget _clutterButton(
    String id,
    double top,
    double height, {
    VoidCallback? onTap,
    void Function(Offset globalPosition)? onTapUp,
  }) => placed(
    10,
    top,
    GestureDetector(
      key: Key('skin-clutter-$id'),
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down['clutter-$id'] = true),
      onTapCancel: () => setState(() => _down['clutter-$id'] = false),
      onTapUp: (d) {
        setState(() => _down['clutter-$id'] = false);
        onTapUp?.call(d.globalPosition);
      },
      onTap: onTap,
      child: SizedBox(width: 8, height: height),
    ),
  );

  /// Bit rate of the current file: from its header when stated, otherwise
  /// estimated from its size and length.
  String _kbps(Track? track) {
    if (track == null || _engine.duration == Duration.zero) return '';
    final stated = _engine.currentInfo?.bitrateKbps;
    if (stated != null) return stated.clamp(0, 999).toString().padLeft(3);
    if (track.isUrl) return '';
    try {
      final bytes = File(track.path).lengthSync();
      final kbps = bytes * 8 / _engine.duration.inMilliseconds;
      return kbps.round().clamp(0, 999).toString().padLeft(3);
    } on FileSystemException {
      return '';
    }
  }
}

/// m:ss without a leading minus, for the marquee.
String formatClockShort(Duration value) {
  final minutes = value.inMinutes;
  final seconds = (value.inSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

/// The big time display, drawn with the skin's digits.
class _DigitsPainter extends CustomPainter {
  _DigitsPainter(
    this.skin,
    this.mode,
    this.position,
    this.duration,
    this.playlistRemaining, {
    required this.visible,
  });

  final WszSkin skin;
  final ClockMode mode;
  final Duration position;
  final Duration duration;
  final Duration? playlistRemaining;
  final bool visible;

  @override
  void paint(Canvas canvas, Size size) {
    if (!visible) return;
    final Duration? value = switch (mode) {
      ClockMode.elapsed => position,
      ClockMode.remaining =>
        duration - position < Duration.zero
            ? Duration.zero
            : duration - position,
      ClockMode.playlistRemaining => playlistRemaining,
    };
    final ex = skin.sheet('numbers') == null;
    final sheet = ex ? 'nums_ex' : 'numbers';
    if (mode != ClockMode.elapsed) {
      // The minus sign: a 5x1 dash in numbers.bmp, a full cell in nums_ex.
      paintSprite(
        canvas,
        skin,
        ex
            ? const Sprite('nums_ex', 99, 0, 9, 13)
            : const Sprite('numbers', 20, 6, 5, 1),
        ex ? Offset.zero : const Offset(2, 6),
      );
    }
    if (value == null) return;
    final minutes = value.inMinutes.clamp(0, 99);
    final seconds = value.inSeconds % 60;
    final digits = [minutes ~/ 10, minutes % 10, seconds ~/ 10, seconds % 10];
    // Offsets from the classic layout, relative to x = 36.
    const xs = <double>[12, 24, 42, 54];
    for (var i = 0; i < 4; i++) {
      paintSprite(
        canvas,
        skin,
        Sprite(sheet, digits[i] * 9.0, 0, 9, 13),
        Offset(xs[i], 0),
      );
    }
  }

  @override
  bool shouldRepaint(_DigitsPainter old) =>
      old.skin != skin ||
      old.mode != mode ||
      old.position != position ||
      old.duration != duration ||
      old.playlistRemaining != playlistRemaining ||
      old.visible != visible;
}

/// What the visualizer shows; clicking it (or V) cycles through them.
enum VisMode {
  analyzer,
  oscilloscope,
  off;

  VisMode get next => values[(index + 1) % values.length];
}

/// The classic visualizer: a 19-bar analyser coloured row by row from
/// `viscolor.txt` with peak dots, or an oscilloscope, or nothing.
///
/// Drawn at [size]: 76x16 in the main window, 38x5 when it is rolled up.
class SkinVisualizer extends StatefulWidget {
  const SkinVisualizer({
    super.key,
    required this.skin,
    required this.engine,
    this.mode = VisMode.analyzer,
    this.size = const Size(76, 16),
  });

  static const int bars = 19;

  final WszSkin skin;
  final PlayerEngine engine;
  final VisMode mode;
  final Size size;

  @override
  State<SkinVisualizer> createState() => _SkinVisualizerState();
}

class _SkinVisualizerState extends State<SkinVisualizer> {
  final BarMeter _meter = BarMeter(SkinVisualizer.bars);
  final Stopwatch _clock = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    widget.engine.spectrum.addListener(_onSpectrum);
  }

  @override
  void dispose() {
    widget.engine.spectrum.removeListener(_onSpectrum);
    super.dispose();
  }

  void _onSpectrum() {
    final raw = barLevels(widget.engine.spectrum.value, SkinVisualizer.bars);
    setState(() => _meter.update(raw, _clock.elapsedMicroseconds / 1e6));
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: widget.size,
    painter: _VisPainter(
      colors: widget.skin.visColors,
      mode: widget.mode,
      levels: List<double>.of(_meter.levels),
      peaks: List<double>.of(_meter.peaks),
      wave: widget.engine.wave.value,
      grid: widget.size.height >= 16,
    ),
  );
}

class _VisPainter extends CustomPainter {
  _VisPainter({
    required this.colors,
    required this.mode,
    required this.levels,
    required this.peaks,
    required this.wave,
    required this.grid,
  });

  final List<Color> colors;
  final VisMode mode;
  final List<double> levels;
  final List<double> peaks;
  final Float32List wave;
  final bool grid;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = colors[0]);
    if (grid) {
      final dots = Paint()..color = colors[1];
      for (var y = 1.0; y < h; y += 2) {
        for (var x = 1.0; x < w; x += 2) {
          canvas.drawRect(Rect.fromLTWH(x, y, 1, 1), dots);
        }
      }
    }
    switch (mode) {
      case VisMode.off:
        return;
      case VisMode.analyzer:
        final barWidth = w / levels.length; // 4 px: 3 lit and a gap
        final rows = h.round();
        for (var i = 0; i < levels.length; i++) {
          final x = (i * barWidth).floorToDouble();
          final width = math.max(1.0, barWidth - 1);
          final height = (levels[i] * rows).round();
          for (var row = 0; row < height; row++) {
            // Row 0 is the bottom; viscolor 2 is the top colour, 17 the
            // bottom, spread over however many rows there are.
            final colorIndex = 17 - (row * 16 / rows).floor();
            canvas.drawRect(
              Rect.fromLTWH(x, h - 1 - row, width, 1),
              Paint()..color = colors[colorIndex],
            );
          }
          final peak = (peaks[i] * rows).round();
          if (peak > 0 && grid) {
            canvas.drawRect(
              Rect.fromLTWH(x, h - peak, width, 1),
              Paint()..color = colors[23],
            );
          }
        }
      case VisMode.oscilloscope:
        if (wave.isEmpty) return;
        final mid = (h / 2).floorToDouble();
        int? previous;
        for (var x = 0; x < w; x++) {
          final sample = wave[(x * wave.length / w).floor()];
          final y = (mid - sample * mid * 1.8).round().clamp(0, h.round() - 1);
          final from = previous == null ? y : math.min(previous, y);
          final to = previous == null ? y : math.max(previous, y);
          for (var yy = from; yy <= to; yy++) {
            // Colours 18..22 go from the centre line outwards.
            final distance = ((yy - mid).abs() / math.max(1, mid) * 4).round();
            canvas.drawRect(
              Rect.fromLTWH(x.toDouble(), yy.toDouble(), 1, 1),
              Paint()..color = colors[18 + distance.clamp(0, 4)],
            );
          }
          previous = y;
        }
    }
  }

  @override
  bool shouldRepaint(_VisPainter old) => true;
}
