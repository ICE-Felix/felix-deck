import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:icefelix_window_manager/icefelix_window_manager.dart';

import '../protocol.dart';
import 'skin_widgets.dart';
import 'wsz_skin.dart';

// ------------------------------------------------------------------ equalizer

abstract final class EqSprites {
  static const background = Sprite('eqmain', 0, 0, 275, 116);
  static const title = Sprite('eqmain', 0, 149, 275, 14);
  static const titleFocused = Sprite('eqmain', 0, 134, 275, 14);
  static const close = Sprite('eqmain', 0, 116, 9, 9);
  static const closeDown = Sprite('eqmain', 0, 125, 9, 9);
  static Sprite on({required bool on, required bool down}) =>
      Sprite('eqmain', on ? (down ? 187 : 69) : (down ? 128 : 10), 119, 26, 12);
  static const auto = Sprite('eqmain', 36, 119, 32, 12);
  static const graph = Sprite('eqmain', 0, 294, 113, 19);
  static const preampLine = Sprite('eqmain', 0, 314, 113, 1);
  static const thumb = Sprite('eqmain', 0, 164, 11, 11);
  static const thumbDown = Sprite('eqmain', 0, 176, 11, 11);

  /// Background of a slider at [value] (0 = -12 dB, 1 = +12 dB): one of 28
  /// frames, 14 to a row.
  static Sprite sliderFrame(double value) {
    final frame = (value.clamp(0.0, 1.0) * 27).round();
    return Sprite(
      'eqmain',
      13 + (frame % 14) * 15.0,
      164 + (frame ~/ 14) * 65.0,
      14,
      63,
    );
  }

  /// One pixel of the graph's colour strip, for row [y] (0..18).
  static Sprite graphColor(int y) =>
      Sprite('eqmain', 115, 294 + y.toDouble(), 1, 1);
}

/// The equalizer window drawn from a classic skin.
class SkinEqualizerWindow extends StatefulWidget {
  const SkinEqualizerWindow({
    super.key,
    required this.skin,
    required this.state,
    required this.onChanged,
  });

  final WszSkin skin;
  final DeckState state;
  final void Function({required bool enabled, required List<double> gainsDb})
  onChanged;

  @override
  State<SkinEqualizerWindow> createState() => _SkinEqualizerWindowState();
}

class _SkinEqualizerWindowState extends State<SkinEqualizerWindow> {
  final WindowManager _wm = WindowManager.instance;
  bool _onDown = false;
  int? _dragging;

  WszSkin get _skin => widget.skin;

  void _setBand(int band, double localY) {
    // The thumb (11 px) travels the 63-pixel slider; top is +12 dB.
    final value = (1 - (localY - 5.5) / (63 - 11)).clamp(0.0, 1.0);
    final gains = List<double>.of(widget.state.eqGainsDb);
    gains[band] = value * 2 * eqRangeDb - eqRangeDb;
    widget.onChanged(enabled: widget.state.eqEnabled, gainsDb: gains);
  }

  Widget _slider(int band) {
    final value = (widget.state.eqGainsDb[band] + eqRangeDb) / (2 * eqRangeDb);
    return GestureDetector(
      key: Key('skin-eq-band-$band'),
      behavior: HitTestBehavior.opaque,
      onVerticalDragDown: (d) {
        setState(() => _dragging = band);
        _setBand(band, d.localPosition.dy);
      },
      onVerticalDragUpdate: (d) => _setBand(band, d.localPosition.dy),
      onVerticalDragEnd: (_) => setState(() => _dragging = null),
      onVerticalDragCancel: () => setState(() => _dragging = null),
      child: SizedBox(
        width: 14,
        height: 63,
        child: Stack(
          children: [
            SpriteView(_skin, EqSprites.sliderFrame(value)),
            Positioned(
              left: 1,
              top: (1 - value) * (63 - 11),
              child: SpriteView(
                _skin,
                _dragging == band ? EqSprites.thumbDown : EqSprites.thumb,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<WindowSnapshot>(
      valueListenable: _wm.snapshot,
      builder: (context, snapshot, _) => SkinCanvas(
        size: const Size(275, 116),
        children: [
          SpriteView(_skin, EqSprites.background),
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => _wm.startDrag(),
            ),
          ),
          placed(
            0,
            0,
            IgnorePointer(
              child: SpriteView(
                _skin,
                snapshot.isFocused ? EqSprites.titleFocused : EqSprites.title,
              ),
            ),
          ),
          placed(
            264,
            3,
            SkinButton(
              skin: _skin,
              normal: EqSprites.close,
              pressed: EqSprites.closeDown,
              onTap: _wm.close,
            ),
          ),
          placed(
            14,
            18,
            GestureDetector(
              key: const Key('skin-eq-on'),
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => setState(() => _onDown = true),
              onTapCancel: () => setState(() => _onDown = false),
              onTapUp: (_) => setState(() => _onDown = false),
              onTap: () => widget.onChanged(
                enabled: !widget.state.eqEnabled,
                gainsDb: widget.state.eqGainsDb,
              ),
              child: SpriteView(
                _skin,
                EqSprites.on(on: widget.state.eqEnabled, down: _onDown),
              ),
            ),
          ),
          placed(40, 18, SpriteView(_skin, EqSprites.auto)),
          placed(
            86,
            17,
            IgnorePointer(
              child: CustomPaint(
                size: const Size(113, 19),
                painter: _GraphPainter(_skin, widget.state.eqGainsDb),
              ),
            ),
          ),
          // Preamp: the engine has none, so it stays at 0 dB.
          placed(
            21,
            38,
            IgnorePointer(
              child: SizedBox(
                width: 14,
                height: 63,
                child: Stack(
                  children: [
                    SpriteView(_skin, EqSprites.sliderFrame(0.5)),
                    Positioned(
                      left: 1,
                      top: 0.5 * (63 - 11),
                      child: SpriteView(_skin, EqSprites.thumb),
                    ),
                  ],
                ),
              ),
            ),
          ),
          for (var band = 0; band < eqFrequencies.length; band++)
            placed(78 + band * 18.0, 38, _slider(band)),
        ],
      ),
    );
  }
}

/// The response curve above the sliders, coloured from the skin's strip.
class _GraphPainter extends CustomPainter {
  _GraphPainter(this.skin, this.gainsDb);

  final WszSkin skin;
  final List<double> gainsDb;

  @override
  void paint(Canvas canvas, Size size) {
    paintSprite(canvas, skin, EqSprites.graph, Offset.zero);
    paintSprite(canvas, skin, EqSprites.preampLine, const Offset(0, 9));
    int rowFor(double db) => (9 - db / eqRangeDb * 9).round().clamp(0, 18);
    // Bands sit at even spacing across the 113-pixel graph, from x = 2.
    const first = 2.0;
    const last = 110.0;
    final step = (last - first) / (gainsDb.length - 1);
    int? previous;
    for (var x = first; x <= last; x++) {
      final position = (x - first) / step;
      final i = position.floor().clamp(0, gainsDb.length - 2);
      final t = position - i;
      final db = gainsDb[i] * (1 - t) + gainsDb[i + 1] * t;
      final row = rowFor(db);
      final from = previous == null ? row : math.min(previous, row);
      final to = previous == null ? row : math.max(previous, row);
      for (var y = from; y <= to; y++) {
        paintSprite(
          canvas,
          skin,
          EqSprites.graphColor(y),
          Offset(x, y.toDouble()),
        );
      }
      previous = row;
    }
  }

  @override
  bool shouldRepaint(_GraphPainter old) => true;
}

// ------------------------------------------------------------------- playlist

abstract final class PlaylistSprites {
  static const topLeft = Sprite('pledit', 0, 21, 25, 20);
  static const topLeftFocused = Sprite('pledit', 0, 0, 25, 20);
  static const titleBar = Sprite('pledit', 26, 21, 100, 20);
  static const titleBarFocused = Sprite('pledit', 26, 0, 100, 20);
  static const topTile = Sprite('pledit', 127, 21, 25, 20);
  static const topTileFocused = Sprite('pledit', 127, 0, 25, 20);
  static const topRight = Sprite('pledit', 153, 21, 25, 20);
  static const topRightFocused = Sprite('pledit', 153, 0, 25, 20);
  static const leftTile = Sprite('pledit', 0, 42, 12, 29);
  static const rightTile = Sprite('pledit', 31, 42, 20, 29);
  static const bottomLeft = Sprite('pledit', 0, 72, 125, 38);
  static const bottomRight = Sprite('pledit', 126, 72, 150, 38);
  static const bottomTile = Sprite('pledit', 179, 0, 25, 38);
  static const scrollThumb = Sprite('pledit', 52, 53, 8, 18);
  static const scrollThumbDown = Sprite('pledit', 61, 53, 8, 18);
  static const closeDown = Sprite('pledit', 52, 42, 9, 9);
  static const addFile = Sprite('pledit', 0, 149, 22, 18);
  static const addFileDown = Sprite('pledit', 23, 149, 22, 18);
  static const removeSelected = Sprite('pledit', 54, 149, 22, 18);
  static const removeSelectedDown = Sprite('pledit', 77, 149, 22, 18);
  static const removeAll = Sprite('pledit', 54, 111, 22, 18);
  static const removeAllDown = Sprite('pledit', 77, 111, 22, 18);
}

/// The playlist window drawn from a classic skin.
class SkinPlaylistWindow extends StatefulWidget {
  const SkinPlaylistWindow({
    super.key,
    required this.skin,
    required this.state,
    required this.size,
    required this.onAddFiles,
    required this.onPlay,
    required this.onRemove,
    required this.onClear,
    this.miniTime = '',
  });

  /// Current position, shown in the small display at the bottom right.
  final String miniTime;

  final WszSkin skin;
  final DeckState state;

  /// Size of the window in skin pixels.
  final Size size;
  final VoidCallback onAddFiles;
  final ValueChanged<int> onPlay;
  final ValueChanged<int> onRemove;
  final VoidCallback onClear;

  @override
  State<SkinPlaylistWindow> createState() => _SkinPlaylistWindowState();
}

class _SkinPlaylistWindowState extends State<SkinPlaylistWindow> {
  static const double _rowHeight = 13;

  final WindowManager _wm = WindowManager.instance;
  int? _selected;
  double _scroll = 0;
  bool _closeDown = false;

  WszSkin get _skin => widget.skin;
  Size get _size => widget.size;
  Rect get _listArea =>
      Rect.fromLTRB(12, 20, _size.width - 20, _size.height - 38);

  double get _maxScroll =>
      math.max(0, widget.state.titles.length * _rowHeight - _listArea.height);

  void _scrollBy(double dy) =>
      setState(() => _scroll = (_scroll + dy).clamp(0.0, _maxScroll));

  int? _rowAt(Offset local) {
    final index = ((local.dy + _scroll) / _rowHeight).floor();
    return index >= 0 && index < widget.state.titles.length ? index : null;
  }

  @override
  void didUpdateWidget(SkinPlaylistWindow old) {
    super.didUpdateWidget(old);
    final count = widget.state.titles.length;
    if (_selected != null && _selected! >= count) _selected = null;
    _scroll = _scroll.clamp(0.0, _maxScroll);
  }

  @override
  Widget build(BuildContext context) {
    final area = _listArea;
    return ValueListenableBuilder<WindowSnapshot>(
      valueListenable: _wm.snapshot,
      builder: (context, snapshot, _) => SkinCanvas(
        size: _size,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _PlaylistFramePainter(
                _skin,
                focused: snapshot.isFocused,
              ),
            ),
          ),
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => _wm.startDrag(),
            ),
          ),
          Positioned.fromRect(
            rect: area,
            child: Listener(
              onPointerSignal: (event) {
                if (event is PointerScrollEvent) {
                  _scrollBy(event.scrollDelta.dy);
                }
              },
              child: GestureDetector(
                key: const Key('skin-playlist-list'),
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) =>
                    setState(() => _selected = _rowAt(d.localPosition)),
                onDoubleTapDown: (d) {
                  final row = _rowAt(d.localPosition);
                  if (row != null) widget.onPlay(row);
                },
                onDoubleTap: () {},
                onVerticalDragUpdate: (d) => _scrollBy(-d.delta.dy),
                child: CustomPaint(
                  size: area.size,
                  painter: _PlaylistRowsPainter(
                    colors: _skin.playlistColors,
                    state: widget.state,
                    selected: _selected,
                    scroll: _scroll,
                    rowHeight: _rowHeight,
                  ),
                ),
              ),
            ),
          ),
          // Scroll thumb in the right edge's groove.
          placed(
            _size.width - 15,
            area.top +
                (_maxScroll == 0 ? 0 : _scroll / _maxScroll) *
                    (area.height - 18),
            IgnorePointer(
              child: SpriteView(_skin, PlaylistSprites.scrollThumb),
            ),
          ),
          // Close.
          placed(
            _size.width - 11,
            3,
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => setState(() => _closeDown = true),
              onTapCancel: () => setState(() => _closeDown = false),
              onTapUp: (_) => setState(() => _closeDown = false),
              onTap: _wm.close,
              child: _closeDown
                  ? SpriteView(_skin, PlaylistSprites.closeDown)
                  : const SizedBox(width: 9, height: 9),
            ),
          ),
          // ADD adds files; REM removes the selected track, or all of them
          // when none is selected. The other menus have no actions here.
          placed(
            14,
            _size.height - 30,
            SkinButton(
              key: const Key('skin-playlist-add'),
              skin: _skin,
              normal: PlaylistSprites.addFile,
              pressed: PlaylistSprites.addFileDown,
              onTap: widget.onAddFiles,
            ),
          ),
          placed(
            43,
            _size.height - 30,
            SkinButton(
              skin: _skin,
              normal: _selected == null
                  ? PlaylistSprites.removeAll
                  : PlaylistSprites.removeSelected,
              pressed: _selected == null
                  ? PlaylistSprites.removeAllDown
                  : PlaylistSprites.removeSelectedDown,
              onTap: () {
                final selected = _selected;
                if (selected == null) {
                  widget.onClear();
                } else {
                  widget.onRemove(selected);
                  setState(() => _selected = null);
                }
              },
            ),
          ),
          placed(
            _size.width - 150 + 7,
            _size.height - 38 + 10,
            SkinText(_skin, _runningTime(), width: 70),
          ),
          placed(
            _size.width - 150 + 66,
            _size.height - 38 + 23,
            SkinText(_skin, widget.miniTime, width: 25),
          ),
        ],
      ),
    );
  }

  String _runningTime() {
    final known = widget.state.durationsMs.where((ms) => ms >= 0);
    final totalMs = known.fold<int>(0, (sum, ms) => sum + ms);
    final selectedMs =
        _selected == null || _selected! >= widget.state.durationsMs.length
        ? 0
        : math.max(0, widget.state.durationsMs[_selected!]);
    String clock(int ms) {
      final s = ms ~/ 1000;
      return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    }

    final complete = known.length == widget.state.durationsMs.length;
    return '${clock(selectedMs)}/${clock(totalMs)}${complete ? '' : '+'}';
  }
}

class _PlaylistFramePainter extends CustomPainter {
  _PlaylistFramePainter(this.skin, {required this.focused});

  final WszSkin skin;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    // Top: corners, tiles, and the title centred.
    tileSprite(
      canvas,
      skin,
      focused ? PlaylistSprites.topTileFocused : PlaylistSprites.topTile,
      Rect.fromLTWH(25, 0, w - 50, 20),
    );
    paintSprite(
      canvas,
      skin,
      focused ? PlaylistSprites.titleBarFocused : PlaylistSprites.titleBar,
      Offset(((w - 100) / 2).roundToDouble(), 0),
    );
    paintSprite(
      canvas,
      skin,
      focused ? PlaylistSprites.topLeftFocused : PlaylistSprites.topLeft,
      Offset.zero,
    );
    paintSprite(
      canvas,
      skin,
      focused ? PlaylistSprites.topRightFocused : PlaylistSprites.topRight,
      Offset(w - 25, 0),
    );
    // Sides.
    tileSprite(
      canvas,
      skin,
      PlaylistSprites.leftTile,
      Rect.fromLTWH(0, 20, 12, h - 58),
    );
    tileSprite(
      canvas,
      skin,
      PlaylistSprites.rightTile,
      Rect.fromLTWH(w - 20, 20, 20, h - 58),
    );
    // Bottom.
    tileSprite(
      canvas,
      skin,
      PlaylistSprites.bottomTile,
      Rect.fromLTWH(125, h - 38, w - 275, 38),
    );
    paintSprite(canvas, skin, PlaylistSprites.bottomLeft, Offset(0, h - 38));
    paintSprite(
      canvas,
      skin,
      PlaylistSprites.bottomRight,
      Offset(w - 150, h - 38),
    );
  }

  @override
  bool shouldRepaint(_PlaylistFramePainter old) =>
      old.skin != skin || old.focused != focused;
}

class _PlaylistRowsPainter extends CustomPainter {
  _PlaylistRowsPainter({
    required this.colors,
    required this.state,
    required this.selected,
    required this.scroll,
    required this.rowHeight,
  });

  final PlaylistColors colors;
  final DeckState state;
  final int? selected;
  final double scroll;
  final double rowHeight;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = colors.normalBackground,
    );
    for (var i = 0; i < state.titles.length; i++) {
      final top = i * rowHeight - scroll;
      if (top + rowHeight < 0 || top > size.height) continue;
      if (i == selected) {
        canvas.drawRect(
          Rect.fromLTWH(0, top, size.width, rowHeight),
          Paint()..color = colors.selectedBackground,
        );
      }
      final color = i == state.currentIndex ? colors.current : colors.normal;
      final ms = i < state.durationsMs.length ? state.durationsMs[i] : -1;
      final length = ms < 0
          ? ''
          : '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';
      final style = TextStyle(
        color: color,
        fontSize: 9,
        fontFamily: 'Arial',
        height: 1,
      );
      final lengthPainter = TextPainter(
        text: TextSpan(text: length, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      lengthPainter.paint(
        canvas,
        Offset(size.width - lengthPainter.width - 3, top + 2),
      );
      final titlePainter = TextPainter(
        text: TextSpan(text: '${i + 1}. ${state.titles[i]}', style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: size.width - lengthPainter.width - 10);
      titlePainter.paint(canvas, Offset(3, top + 2));
    }
  }

  @override
  bool shouldRepaint(_PlaylistRowsPainter old) => true;
}
