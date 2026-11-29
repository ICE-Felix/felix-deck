import 'dart:io';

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
  static const balanceCentre = Sprite('balance', 9, 0, 38, 13);

  static const mono = Sprite('monoster', 29, 12, 27, 12);
  static const stereo = Sprite('monoster', 0, 12, 29, 12);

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
  });

  final VoidCallback openFiles;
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
  });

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
          ValueListenableBuilder<Duration>(
            valueListenable: _engine.position,
            builder: (context, position, _) =>
                SkinText(_skin, _clockString(position), width: 30),
          ),
        ),
      ],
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
        if (widget.onTop)
          placed(
            10,
            33,
            IgnorePointer(child: SpriteView(_skin, MainSprites.clutterOnTop)),
          ),
        placed(
          10,
          25,
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => widget.actions.showOptions(d.globalPosition),
            child: const SizedBox(width: 8, height: 8),
          ),
        ),
        placed(
          10,
          33,
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.actions.toggleOnTop,
            child: const SizedBox(width: 8, height: 7),
          ),
        ),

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
          IgnorePointer(
            child: SkinVisualizer(skin: _skin, engine: _engine),
          ),
        ),
        placed(
          111,
          27,
          IgnorePointer(child: SkinMarquee(_skin, title, width: 154)),
        ),
        placed(111, 43, SkinText(_skin, _kbps(track), width: 15)),
        placed(156, 43, SkinText(_skin, track == null ? '' : '44', width: 10)),
        placed(212, 41, SpriteView(_skin, MainSprites.mono)),
        placed(239, 41, SpriteView(_skin, MainSprites.stereo)),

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
        if (_skin.sheet('balance') != null) ...[
          placed(177, 57, SpriteView(_skin, MainSprites.balanceCentre)),
          placed(189, 58, SpriteView(_skin, MainSprites.balanceThumb)),
        ],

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

  /// Bit rate of the current file, estimated from its size and length.
  String _kbps(Track? track) {
    if (track == null || _engine.duration == Duration.zero) return '';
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

/// The classic 76x16 analyser: 19 bars, coloured row by row from
/// `viscolor.txt`, with peak dots.
class SkinVisualizer extends StatefulWidget {
  const SkinVisualizer({super.key, required this.skin, required this.engine});

  static const int bars = 19;

  final WszSkin skin;
  final PlayerEngine engine;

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
    size: const Size(76, 16),
    painter: _VisPainter(
      widget.skin.visColors,
      List<double>.of(_meter.levels),
      List<double>.of(_meter.peaks),
    ),
  );
}

class _VisPainter extends CustomPainter {
  _VisPainter(this.colors, this.levels, this.peaks);

  final List<Color> colors;
  final List<double> levels;
  final List<double> peaks;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = colors[0]);
    final dots = Paint()..color = colors[1];
    for (var y = 1.0; y < 16; y += 2) {
      for (var x = 1.0; x < 76; x += 2) {
        canvas.drawRect(Rect.fromLTWH(x, y, 1, 1), dots);
      }
    }
    for (var i = 0; i < levels.length; i++) {
      final x = i * 4.0;
      final height = (levels[i] * 16).round();
      for (var row = 0; row < height; row++) {
        // Row 0 is the bottom; viscolor 2 is the top colour, 17 the bottom.
        final y = 15.0 - row;
        canvas.drawRect(
          Rect.fromLTWH(x, y, 3, 1),
          Paint()..color = colors[17 - row],
        );
      }
      final peak = (peaks[i] * 16).round();
      if (peak > 0) {
        canvas.drawRect(
          Rect.fromLTWH(x, 16.0 - peak, 3, 1),
          Paint()..color = colors[23],
        );
      }
    }
  }

  @override
  bool shouldRepaint(_VisPainter old) => true;
}
