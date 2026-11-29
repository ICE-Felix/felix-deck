import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio_info.dart';
import '../panel_windows.dart';
import '../playlist_file.dart';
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
  static const shadeDownFallback = Sprite('eqmain', 254, 152, 9, 9);
  static Sprite on({required bool on, required bool down}) =>
      Sprite('eqmain', on ? (down ? 187 : 69) : (down ? 128 : 10), 119, 26, 12);
  static Sprite auto({required bool on, required bool down}) =>
      Sprite('eqmain', on ? (down ? 213 : 95) : (down ? 154 : 36), 119, 32, 12);
  static const presets = Sprite('eqmain', 224, 164, 44, 12);
  static const presetsDown = Sprite('eqmain', 224, 176, 44, 12);
  static const graph = Sprite('eqmain', 0, 294, 113, 19);
  static const preampLine = Sprite('eqmain', 0, 314, 113, 1);
  static const thumb = Sprite('eqmain', 0, 164, 11, 11);
  static const thumbDown = Sprite('eqmain', 0, 176, 11, 11);

  // eq_ex.bmp: the rolled-up equalizer.
  static const shadeBackground = Sprite('eq_ex', 0, 15, 275, 14);
  static const shadeBackgroundFocused = Sprite('eq_ex', 0, 0, 275, 14);
  static const shadeButtonDown = Sprite('eq_ex', 1, 38, 9, 9);
  static const unshadeButtonDown = Sprite('eq_ex', 1, 47, 9, 9);
  static const shadeClose = Sprite('eq_ex', 11, 38, 9, 9);
  static const shadeCloseDown = Sprite('eq_ex', 11, 47, 9, 9);
  static Sprite shadeVolumeThumb(double v) =>
      Sprite('eq_ex', v < 1 / 3 ? 1 : (v < 2 / 3 ? 4 : 7), 30, 3, 7);
  static Sprite shadeBalanceThumb(double b) =>
      Sprite('eq_ex', b < -1 / 3 ? 11 : (b < 1 / 3 ? 14 : 17), 30, 3, 7);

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

/// Equalizer presets, gains in dB for the ten bands (60 Hz .. 16 kHz).
const Map<String, List<double>> eqPresets = {
  'Flat': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  'Rock': [5, 3, -3, -5, -2, 2, 5, 6, 6, 6],
  'Pop': [-1, 2, 4, 5, 3, 0, -1, -1, -1, -1],
  'Dance': [6, 4, 1, 0, 0, -3, -4, -4, 0, 0],
  'Techno': [5, 4, 0, -4, -3, 0, 5, 6, 6, 5],
  'Jazz': [3, 2, 0, 2, -2, -2, 0, 2, 3, 4],
  'Classical': [0, 0, 0, 0, 0, 0, -4, -4, -4, -6],
  'Live': [-3, 0, 2, 3, 3, 3, 2, 1, 1, 1],
  'Vocal': [-3, -3, -1, 2, 5, 5, 3, 0, -2, -3],
  'Soft': [3, 1, 0, -1, 0, 3, 5, 6, 7, 8],
  'Full bass': [7, 7, 7, 4, 1, -3, -6, -7, -8, -8],
  'Full treble': [-8, -8, -8, -3, 2, 7, 10, 10, 10, 11],
};

/// What the equalizer window can ask the player to do.
class EqualizerActions {
  const EqualizerActions({
    required this.setEqualizer,
    required this.setPreamp,
    required this.setAuto,
    required this.setVolume,
    required this.setBalance,
    required this.toggleShade,
  });

  final void Function({required bool enabled, required List<double> gainsDb})
  setEqualizer;
  final ValueChanged<double> setPreamp;
  final ValueChanged<bool> setAuto;
  final ValueChanged<double> setVolume;
  final ValueChanged<double> setBalance;
  final VoidCallback toggleShade;
}

/// The equalizer window drawn from a classic skin.
class SkinEqualizerWindow extends StatefulWidget {
  const SkinEqualizerWindow({
    super.key,
    required this.skin,
    required this.state,
    required this.actions,
    required this.onClose,
    required this.onDrag,
    this.shaded = false,
    this.focused = false,
  });

  final WszSkin skin;
  final DeckState state;
  final EqualizerActions actions;
  final bool shaded;
  final bool focused;
  final VoidCallback onClose;
  final VoidCallback onDrag;

  @override
  State<SkinEqualizerWindow> createState() => _SkinEqualizerWindowState();
}

class _SkinEqualizerWindowState extends State<SkinEqualizerWindow> {
  final Map<String, bool> _down = {};

  /// Band being dragged: 0..9, or -1 for the preamp.
  int? _dragging;

  WszSkin get _skin => widget.skin;
  DeckState get _state => widget.state;
  bool get _canShade => _skin.sheet('eq_ex') != null;

  Widget _press(
    String id,
    Widget Function(bool down) child,
    VoidCallback onTap,
  ) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (_) => setState(() => _down[id] = true),
    onTapCancel: () => setState(() => _down[id] = false),
    onTapUp: (_) => setState(() => _down[id] = false),
    onTap: onTap,
    child: child(_down[id] ?? false),
  );

  /// Slider value (0..1) under [localY] in a 63-pixel slider.
  double _valueAt(double localY) =>
      (1 - (localY - 5.5) / (63 - 11)).clamp(0.0, 1.0);

  double _toDb(double value) => value * 2 * eqRangeDb - eqRangeDb;

  void _setBand(int band, double localY) {
    final db = _toDb(_valueAt(localY));
    if (band < 0) {
      widget.actions.setPreamp(db);
      return;
    }
    final gains = List<double>.of(_state.eqGainsDb)..[band] = db;
    widget.actions.setEqualizer(enabled: _state.eqEnabled, gainsDb: gains);
  }

  Widget _slider(int band, double db, Key key) {
    final value = (db + eqRangeDb) / (2 * eqRangeDb);
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onVerticalDragDown: (d) {
        setState(() => _dragging = band);
        _setBand(band, d.localPosition.dy);
      },
      onVerticalDragUpdate: (d) => _setBand(band, d.localPosition.dy),
      onVerticalDragEnd: (_) => setState(() => _dragging = null),
      onVerticalDragCancel: () => setState(() => _dragging = null),
      // Double-click a slider to centre it, as in the classic player.
      onDoubleTap: () => _setBand(band, 5.5 + (63 - 11) / 2),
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

  Future<void> _showPresets(Offset globalPosition) async {
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPosition.dx,
        globalPosition.dy,
        globalPosition.dx,
        globalPosition.dy,
      ),
      items: [
        for (final name in eqPresets.keys)
          PopupMenuItem(value: name, child: Text(name)),
      ],
    );
    if (choice == null) return;
    widget.actions.setEqualizer(
      enabled: true,
      gainsDb: List<double>.of(eqPresets[choice]!),
    );
  }

  Widget _dragArea() => Positioned.fill(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => widget.onDrag(),
      onDoubleTap: _canShade ? widget.actions.toggleShade : null,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final focused = widget.focused;
    if (widget.shaded) return _buildShaded(focused);
    return SkinCanvas(
      size: const Size(275, 116),
      children: [
        SpriteView(_skin, EqSprites.background),
        _dragArea(),
        placed(
          0,
          0,
          IgnorePointer(
            child: SpriteView(
              _skin,
              focused ? EqSprites.titleFocused : EqSprites.title,
            ),
          ),
        ),
        if (_canShade)
          placed(
            254,
            3,
            _press(
              'shade',
              (down) => down
                  ? SpriteView(_skin, EqSprites.shadeButtonDown)
                  : const SizedBox(width: 9, height: 9),
              widget.actions.toggleShade,
            ),
          )
        else
          placed(
            254,
            3,
            IgnorePointer(
              child: _down['shade'] ?? false
                  ? SpriteView(_skin, EqSprites.shadeDownFallback)
                  : const SizedBox(width: 9, height: 9),
            ),
          ),
        placed(
          264,
          3,
          SkinButton(
            skin: _skin,
            normal: EqSprites.close,
            pressed: EqSprites.closeDown,
            onTap: widget.onClose,
          ),
        ),
        placed(
          14,
          18,
          KeyedSubtree(
            key: const Key('skin-eq-on'),
            child: _press(
              'on',
              (down) => SpriteView(
                _skin,
                EqSprites.on(on: _state.eqEnabled, down: down),
              ),
              () => widget.actions.setEqualizer(
                enabled: !_state.eqEnabled,
                gainsDb: _state.eqGainsDb,
              ),
            ),
          ),
        ),
        placed(
          40,
          18,
          KeyedSubtree(
            key: const Key('skin-eq-auto'),
            child: _press(
              'auto',
              (down) => SpriteView(
                _skin,
                EqSprites.auto(on: _state.eqAuto, down: down),
              ),
              () => widget.actions.setAuto(!_state.eqAuto),
            ),
          ),
        ),
        placed(
          217,
          18,
          Builder(
            builder: (context) => GestureDetector(
              key: const Key('skin-eq-presets'),
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => setState(() => _down['presets'] = true),
              onTapCancel: () => setState(() => _down['presets'] = false),
              onTapUp: (d) {
                setState(() => _down['presets'] = false);
                unawaited(_showPresets(d.globalPosition));
              },
              child: SpriteView(
                _skin,
                _down['presets'] ?? false
                    ? EqSprites.presetsDown
                    : EqSprites.presets,
              ),
            ),
          ),
        ),
        placed(
          86,
          17,
          IgnorePointer(
            child: CustomPaint(
              size: const Size(113, 19),
              painter: _GraphPainter(_skin, _state.eqGainsDb, _state.preampDb),
            ),
          ),
        ),
        placed(
          21,
          38,
          _slider(-1, _state.preampDb, const Key('skin-eq-preamp')),
        ),
        for (var band = 0; band < eqFrequencies.length; band++)
          placed(
            78 + band * 18.0,
            38,
            _slider(band, _state.eqGainsDb[band], Key('skin-eq-band-$band')),
          ),
      ],
    );
  }

  Widget _buildShaded(bool focused) {
    double volumeAt(double dx) => ((dx - 1.5) / (97 - 3)).clamp(0.0, 1.0);
    double balanceAt(double dx) =>
        (((dx - 1.5) / (43 - 3)).clamp(0.0, 1.0)) * 2 - 1;
    return SkinCanvas(
      size: const Size(275, 14),
      children: [
        SpriteView(
          _skin,
          focused
              ? EqSprites.shadeBackgroundFocused
              : EqSprites.shadeBackground,
        ),
        _dragArea(),
        placed(
          61,
          4,
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragDown: (d) =>
                widget.actions.setVolume(volumeAt(d.localPosition.dx)),
            onHorizontalDragUpdate: (d) =>
                widget.actions.setVolume(volumeAt(d.localPosition.dx)),
            child: SizedBox(
              width: 97,
              height: 7,
              child: Stack(
                children: [
                  Positioned(
                    left: _state.volume * (97 - 3),
                    child: SpriteView(
                      _skin,
                      EqSprites.shadeVolumeThumb(_state.volume),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        placed(
          164,
          4,
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragDown: (d) =>
                widget.actions.setBalance(balanceAt(d.localPosition.dx)),
            onHorizontalDragUpdate: (d) =>
                widget.actions.setBalance(balanceAt(d.localPosition.dx)),
            onDoubleTap: () => widget.actions.setBalance(0),
            child: SizedBox(
              width: 43,
              height: 7,
              child: Stack(
                children: [
                  Positioned(
                    left: (_state.balance + 1) / 2 * (43 - 3),
                    child: SpriteView(
                      _skin,
                      EqSprites.shadeBalanceThumb(_state.balance),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        placed(
          254,
          3,
          _press(
            'unshade',
            (down) => down
                ? SpriteView(_skin, EqSprites.unshadeButtonDown)
                : const SizedBox(width: 9, height: 9),
            widget.actions.toggleShade,
          ),
        ),
        placed(
          264,
          3,
          SkinButton(
            skin: _skin,
            normal: EqSprites.shadeClose,
            pressed: EqSprites.shadeCloseDown,
            onTap: widget.onClose,
          ),
        ),
      ],
    );
  }
}

/// The response curve above the sliders, coloured from the skin's strip.
class _GraphPainter extends CustomPainter {
  _GraphPainter(this.skin, this.gainsDb, this.preampDb);

  final WszSkin skin;
  final List<double> gainsDb;
  final double preampDb;

  @override
  void paint(Canvas canvas, Size size) {
    paintSprite(canvas, skin, EqSprites.graph, Offset.zero);
    int rowFor(double db) => (9 - db / eqRangeDb * 9).round().clamp(0, 18);
    paintSprite(
      canvas,
      skin,
      EqSprites.preampLine,
      Offset(0, rowFor(preampDb).toDouble()),
    );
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
  static const shadeDown = Sprite('pledit', 62, 42, 9, 9);
  static const unshadeDown = Sprite('pledit', 150, 42, 9, 9);
  static const shadeLeft = Sprite('pledit', 72, 42, 25, 14);
  static const shadeTile = Sprite('pledit', 72, 57, 25, 14);
  static const shadeRight = Sprite('pledit', 99, 57, 50, 14);
  static const shadeRightFocused = Sprite('pledit', 99, 42, 50, 14);
}

/// One entry of a playlist button menu: a sprite pair and what it does.
class _MenuItem {
  const _MenuItem(this.normal, this.id);

  final Sprite normal;
  final String id;

  Sprite get selected => normal.shift(23, 0);
}

/// The five menus along the bottom of the playlist, entries top to bottom.
/// Each opens upwards from its button, with its bar to the left.
const Map<String, (Sprite bar, List<_MenuItem> items)> _menus = {
  'add': (
    Sprite('pledit', 48, 111, 3, 54),
    [
      _MenuItem(Sprite('pledit', 0, 111, 22, 18), 'addUrl'),
      _MenuItem(Sprite('pledit', 0, 130, 22, 18), 'addDir'),
      _MenuItem(Sprite('pledit', 0, 149, 22, 18), 'addFile'),
    ],
  ),
  'remove': (
    Sprite('pledit', 100, 111, 3, 72),
    [
      _MenuItem(Sprite('pledit', 54, 111, 22, 18), 'removeAll'),
      _MenuItem(Sprite('pledit', 54, 130, 22, 18), 'crop'),
      _MenuItem(Sprite('pledit', 54, 149, 22, 18), 'removeSelected'),
      _MenuItem(Sprite('pledit', 54, 168, 22, 18), 'removeMissing'),
    ],
  ),
  'select': (
    Sprite('pledit', 150, 111, 3, 54),
    [
      _MenuItem(Sprite('pledit', 104, 111, 22, 18), 'invert'),
      _MenuItem(Sprite('pledit', 104, 130, 22, 18), 'selectNone'),
      _MenuItem(Sprite('pledit', 104, 149, 22, 18), 'selectAll'),
    ],
  ),
  'misc': (
    Sprite('pledit', 200, 111, 3, 54),
    [
      _MenuItem(Sprite('pledit', 154, 111, 22, 18), 'sort'),
      _MenuItem(Sprite('pledit', 154, 130, 22, 18), 'info'),
      _MenuItem(Sprite('pledit', 154, 149, 22, 18), 'randomize'),
    ],
  ),
  'list': (
    Sprite('pledit', 250, 111, 3, 54),
    [
      _MenuItem(Sprite('pledit', 204, 111, 22, 18), 'newList'),
      _MenuItem(Sprite('pledit', 204, 130, 22, 18), 'saveList'),
      _MenuItem(Sprite('pledit', 204, 149, 22, 18), 'loadList'),
    ],
  ),
};

/// What the playlist window can ask for: commands to the player and the file
/// dialogs it runs itself.
class PlaylistActions {
  PlaylistActions({
    required this.link,
    required this.send,
    required this.toggleShade,
    required this.startResize,
  });

  final PanelLink link;
  final void Function(String type, [Map<String, Object?> data]) send;
  final VoidCallback toggleShade;
  final VoidCallback startResize;
}

/// The playlist window drawn from a classic skin.
class SkinPlaylistWindow extends StatefulWidget {
  const SkinPlaylistWindow({
    super.key,
    required this.skin,
    required this.state,
    required this.size,
    required this.actions,
    required this.onClose,
    required this.onDrag,
    this.position = Duration.zero,
    this.shaded = false,
    this.focused = false,
  });

  final bool focused;
  final VoidCallback onClose;
  final VoidCallback onDrag;

  final WszSkin skin;
  final DeckState state;

  /// Size of the window in skin pixels.
  final Size size;
  final PlaylistActions actions;
  final Duration position;
  final bool shaded;

  @override
  State<SkinPlaylistWindow> createState() => _SkinPlaylistWindowState();
}

class _SkinPlaylistWindowState extends State<SkinPlaylistWindow> {
  static const double _rowHeight = 13;

  final FocusNode _focus = FocusNode(debugLabel: 'playlist');
  final Map<String, bool> _down = {};
  final Set<int> _selected = {};
  int? _anchor;
  double _scroll = 0;
  String? _openMenu;
  String? _hoverItem;

  WszSkin get _skin => widget.skin;
  DeckState get _state => widget.state;
  Size get _size => widget.size;
  Rect get _listArea =>
      Rect.fromLTRB(12, 20, _size.width - 20, _size.height - 38);

  double get _maxScroll =>
      math.max(0, _state.titles.length * _rowHeight - _listArea.height);

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SkinPlaylistWindow old) {
    super.didUpdateWidget(old);
    final count = _state.titles.length;
    _selected.removeWhere((i) => i >= count);
    _scroll = _scroll.clamp(0.0, _maxScroll);
  }

  void _scrollBy(double dy) =>
      setState(() => _scroll = (_scroll + dy).clamp(0.0, _maxScroll));

  int? _rowAt(Offset local) {
    final index = ((local.dy + _scroll) / _rowHeight).floor();
    return index >= 0 && index < _state.titles.length ? index : null;
  }

  /// Modifier keys held when the pointer went down. The tap itself is only
  /// reported after the double-click timeout, when the user may already have
  /// let go of Shift or Command.
  bool _shiftAtDown = false;
  bool _toggleAtDown = false;

  void _rememberModifiers() {
    final keys = HardwareKeyboard.instance;
    _shiftAtDown = keys.isShiftPressed;
    _toggleAtDown = keys.isMetaPressed || keys.isControlPressed;
  }

  void _click(int? row) {
    _focus.requestFocus();
    setState(() {
      if (row == null) {
        _selected.clear();
        return;
      }
      if (_shiftAtDown && _anchor != null) {
        final from = math.min(_anchor!, row);
        final to = math.max(_anchor!, row);
        _selected
          ..clear()
          ..addAll([for (var i = from; i <= to; i++) i]);
      } else if (_toggleAtDown) {
        if (!_selected.remove(row)) _selected.add(row);
        _anchor = row;
      } else {
        _selected
          ..clear()
          ..add(row);
        _anchor = row;
      }
    });
  }

  List<int> get _sortedSelection => _selected.toList()..sort();

  // ------------------------------------------------------------ actions

  Future<void> _run(String id) async {
    final send = widget.actions.send;
    final count = _state.titles.length;
    switch (id) {
      case 'addFile':
        await addFilesToPlaylist(widget.actions.link);
      case 'addDir':
        await _addDirectory();
      case 'addUrl':
        await _addUrl();
      case 'removeAll' || 'newList':
        send(Msg.clearTracks);
        setState(_selected.clear);
      case 'crop':
        send(Msg.cropTracks, {'indices': _sortedSelection});
        setState(_selected.clear);
      case 'removeSelected':
        send(Msg.removeTracks, {'indices': _sortedSelection});
        setState(_selected.clear);
      case 'removeMissing':
        send(Msg.removeMissing);
      case 'invert':
        setState(() {
          final inverted = {
            for (var i = 0; i < count; i++)
              if (!_selected.contains(i)) i,
          };
          _selected
            ..clear()
            ..addAll(inverted);
        });
      case 'selectNone':
        setState(_selected.clear);
      case 'selectAll':
        setState(() => _selected.addAll([for (var i = 0; i < count; i++) i]));
      case 'sort':
        send(Msg.sortTracks);
      case 'randomize':
        final paths = List<String>.of(_state.paths)..shuffle();
        send(Msg.replaceTracks, {'paths': paths});
      case 'info':
        final index = _selected.isEmpty
            ? _state.currentIndex
            : _sortedSelection.first;
        if (index >= 0 && index < _state.paths.length) {
          await showTrackInfo(
            context,
            _state.paths[index],
            _state.titles[index],
            index < _state.durationsMs.length ? _state.durationsMs[index] : -1,
          );
        }
      case 'saveList':
        await _saveList();
      case 'loadList':
        await _loadList();
    }
  }

  Future<void> _addDirectory() async {
    final directory = await getDirectoryPath();
    if (directory == null) return;
    final paths = audioFilesIn(Directory(directory));
    if (paths.isEmpty) return;
    widget.actions.send(Msg.addTracks, {'paths': paths});
  }

  Future<void> _addUrl() async {
    final controller = TextEditingController(text: 'https://');
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add an internet address'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'https://example.com/song.mp3',
          ),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    controller.dispose();
    final uri = Uri.tryParse(url?.trim() ?? '');
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return;
    }
    widget.actions.send(Msg.addTracks, {
      'paths': [uri.toString()],
    });
  }

  Future<void> _saveList() async {
    final location = await getSaveLocation(
      suggestedName: 'playlist.m3u',
      acceptedTypeGroups: const [m3uFiles],
    );
    if (location == null) return;
    final text = writeM3u(_state.paths, _state.titles, _state.durationsMs);
    await File(location.path).writeAsString(text);
  }

  Future<void> _loadList() async {
    final file = await openFile(acceptedTypeGroups: const [m3uFiles]);
    if (file == null) return;
    final paths = parseM3u(
      await file.readAsString(),
      baseDir: File(file.path).parent.path,
    );
    if (paths.isEmpty) return;
    // The sandbox only lets the app read files the user picked. Ask once for
    // the folder that holds the list's files when some cannot be opened.
    final blocked = paths.where((p) => !p.startsWith('http') && !canOpen(p));
    if (blocked.isNotEmpty && mounted) {
      final folder = commonFolder(blocked);
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Allow access to the songs'),
          content: Text(
            'Felix Deck needs permission to read the folder with the songs '
            'of this list:\n$folder',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Choose folder'),
            ),
          ],
        ),
      );
      await getDirectoryPath(initialDirectory: folder);
    }
    widget.actions.send(Msg.replaceTracks, {'paths': paths});
  }

  // ------------------------------------------------------------- build

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final keys = HardwareKeyboard.instance;
    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      unawaited(_run('removeSelected'));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter && _selected.isNotEmpty) {
      widget.actions.send(Msg.selectTrack, {'index': _sortedSelection.first});
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyA &&
        (keys.isMetaPressed || keys.isControlPressed)) {
      unawaited(_run('selectAll'));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _press(
    String id,
    Widget Function(bool down) child,
    VoidCallback onTap,
  ) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (_) => setState(() => _down[id] = true),
    onTapCancel: () => setState(() => _down[id] = false),
    onTapUp: (_) => setState(() => _down[id] = false),
    onTap: onTap,
    child: child(_down[id] ?? false),
  );

  @override
  Widget build(BuildContext context) {
    final focused = widget.focused;
    if (widget.shaded) return _buildShaded(focused);
    final area = _listArea;
    final w = _size.width;
    final h = _size.height;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: SkinCanvas(
        size: _size,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _PlaylistFramePainter(_skin, focused: focused),
            ),
          ),
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => widget.onDrag(),
              onDoubleTap: widget.actions.toggleShade,
            ),
          ),
          Positioned.fromRect(
            rect: area,
            child: Listener(
              onPointerDown: (_) => _rememberModifiers(),
              onPointerSignal: (event) {
                if (event is PointerScrollEvent) {
                  _scrollBy(event.scrollDelta.dy);
                }
              },
              child: GestureDetector(
                key: const Key('skin-playlist-list'),
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => _click(_rowAt(d.localPosition)),
                onDoubleTapDown: (d) {
                  final row = _rowAt(d.localPosition);
                  if (row != null) {
                    widget.actions.send(Msg.selectTrack, {'index': row});
                  }
                },
                onDoubleTap: () {},
                onVerticalDragUpdate: (d) => _scrollBy(-d.delta.dy),
                child: CustomPaint(
                  size: area.size,
                  painter: _PlaylistRowsPainter(
                    colors: _skin.playlistColors,
                    state: _state,
                    selected: Set<int>.of(_selected),
                    scroll: _scroll,
                    rowHeight: _rowHeight,
                  ),
                ),
              ),
            ),
          ),
          // Scroll thumb in the right edge's groove: drag it to scroll.
          placed(
            w - 15,
            area.top +
                (_maxScroll == 0 ? 0 : _scroll / _maxScroll) *
                    (area.height - 18),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (_) => setState(() => _down['thumb'] = true),
              onVerticalDragUpdate: (d) => _scrollBy(
                d.delta.dy * (_maxScroll / math.max(1, area.height - 18)),
              ),
              onVerticalDragEnd: (_) => setState(() => _down['thumb'] = false),
              child: SpriteView(
                _skin,
                _down['thumb'] ?? false
                    ? PlaylistSprites.scrollThumbDown
                    : PlaylistSprites.scrollThumb,
              ),
            ),
          ),
          placed(
            w - 21,
            3,
            _press(
              'shade',
              (down) => down
                  ? SpriteView(_skin, PlaylistSprites.shadeDown)
                  : const SizedBox(width: 9, height: 9),
              widget.actions.toggleShade,
            ),
          ),
          placed(
            w - 11,
            3,
            _press(
              'close',
              (down) => down
                  ? SpriteView(_skin, PlaylistSprites.closeDown)
                  : const SizedBox(width: 9, height: 9),
              widget.onClose,
            ),
          ),
          // Menu buttons along the bottom.
          for (final (menu, x) in [
            ('add', 14.0),
            ('remove', 43.0),
            ('select', 72.0),
            ('misc', 101.0),
            ('list', w - 44),
          ])
            placed(
              x,
              h - 30,
              GestureDetector(
                key: Key('skin-playlist-$menu'),
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    setState(() => _openMenu = _openMenu == menu ? null : menu),
                child: const SizedBox(width: 22, height: 18),
              ),
            ),
          // Running time and the small transport and position display.
          placed(
            w - 150 + 7,
            h - 38 + 10,
            IgnorePointer(child: SkinText(_skin, _runningTime(), width: 70)),
          ),
          for (final (i, action) in [
            'previous',
            'play',
            'pause',
            'stop',
            'next',
            'eject',
          ].indexed)
            placed(
              w - 150 + 3 + i * 10.0,
              h - 38 + 22,
              GestureDetector(
                key: Key('skin-playlist-$action'),
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    widget.actions.send(Msg.transport, {'action': action}),
                child: const SizedBox(width: 10, height: 10),
              ),
            ),
          placed(
            w - 150 + 66,
            h - 38 + 23,
            IgnorePointer(child: SkinText(_skin, _miniTime(), width: 25)),
          ),
          // Bottom-right corner: drag to make the list taller or shorter.
          placed(
            w - 20,
            h - 20,
            MouseRegion(
              cursor: SystemMouseCursors.resizeUpDown,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => widget.actions.startResize(),
                child: const SizedBox(width: 20, height: 20),
              ),
            ),
          ),
          if (_openMenu != null) ..._buildMenu(_openMenu!),
        ],
      ),
    );
  }

  List<Widget> _buildMenu(String menu) {
    final (bar, items) = _menus[menu]!;
    final x = switch (menu) {
      'add' => 14.0,
      'remove' => 43.0,
      'select' => 72.0,
      'misc' => 101.0,
      _ => _size.width - 44,
    };
    final bottom = _size.height - 12;
    final top = bottom - items.length * 18;
    return [
      // A click anywhere else closes the menu.
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _openMenu = null),
        ),
      ),
      placed(x - 3, bottom - bar.height, SpriteView(_skin, bar)),
      for (final (i, item) in items.indexed)
        placed(
          x,
          top + i * 18,
          MouseRegion(
            onEnter: (_) => setState(() => _hoverItem = item.id),
            onExit: (_) => setState(() => _hoverItem = null),
            child: GestureDetector(
              key: Key('skin-playlist-item-${item.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                setState(() {
                  _openMenu = null;
                  _hoverItem = null;
                });
                unawaited(_run(item.id));
              },
              child: SpriteView(
                _skin,
                _hoverItem == item.id ? item.selected : item.normal,
              ),
            ),
          ),
        ),
    ];
  }

  Widget _buildShaded(bool focused) {
    final w = _size.width;
    final index = _state.currentIndex;
    final title = index >= 0 && index < _state.titles.length
        ? '${index + 1}. ${_state.titles[index]}'
        : '';
    final time = _miniTime().trim();
    return SkinCanvas(
      size: Size(w, 14),
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _PlaylistShadePainter(_skin, focused: focused),
          ),
        ),
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => widget.onDrag(),
            onDoubleTap: widget.actions.toggleShade,
          ),
        ),
        placed(
          5,
          4,
          IgnorePointer(child: SkinText(_skin, title, width: w - 60)),
        ),
        placed(
          w - 30 - time.length * SkinFont.charWidth,
          4,
          IgnorePointer(child: SkinText(_skin, time, width: 30)),
        ),
        placed(
          w - 21,
          3,
          _press(
            'unshade',
            (down) => down
                ? SpriteView(_skin, PlaylistSprites.unshadeDown)
                : const SizedBox(width: 9, height: 9),
            widget.actions.toggleShade,
          ),
        ),
        placed(
          w - 11,
          3,
          _press(
            'close',
            (down) => down
                ? SpriteView(_skin, PlaylistSprites.closeDown)
                : const SizedBox(width: 9, height: 9),
            widget.onClose,
          ),
        ),
      ],
    );
  }

  String _miniTime() {
    if (_state.currentIndex < 0) return '';
    final p = widget.position;
    return '${p.inMinutes.toString().padLeft(2)}:'
        '${(p.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  String _runningTime() {
    final known = _state.durationsMs.where((ms) => ms >= 0);
    final totalMs = known.fold<int>(0, (sum, ms) => sum + ms);
    var selectedMs = 0;
    for (final i in _selected) {
      if (i < _state.durationsMs.length) {
        selectedMs += math.max(0, _state.durationsMs[i]);
      }
    }
    String clock(int ms) {
      final s = ms ~/ 1000;
      return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    }

    final complete = known.length == _state.durationsMs.length;
    return '${clock(selectedMs)}/${clock(totalMs)}${complete ? '' : '+'}';
  }
}

/// A dialog with the technical facts of one track.
Future<void> showTrackInfo(
  BuildContext context,
  String path,
  String title,
  int durationMs,
) {
  final isUrl = path.startsWith('http');
  final info = isUrl ? null : readAudioInfo(path);
  int? size;
  if (!isUrl) {
    try {
      size = File(path).lengthSync();
    } on FileSystemException {
      size = null;
    }
  }
  String row(String label, Object? value) => '$label: ${value ?? 'unknown'}';
  final length = durationMs < 0
      ? null
      : '${durationMs ~/ 60000}:${(durationMs ~/ 1000 % 60).toString().padLeft(2, '0')}';
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
      content: SelectableText(
        [
          row('Location', path),
          row('Format', info?.format ?? (isUrl ? 'stream' : null)),
          row('Length', length),
          row(
            'Channels',
            info?.channels == null
                ? null
                : (info!.channels == 1 ? 'mono' : '${info.channels} (stereo)'),
          ),
          row(
            'Sample rate',
            info?.sampleRate == null ? null : '${info!.sampleRate} Hz',
          ),
          row(
            'Bit rate',
            info?.bitrateKbps == null ? null : '${info!.bitrateKbps} kbps',
          ),
          row(
            'Size',
            size == null
                ? null
                : '${(size / 1024 / 1024).toStringAsFixed(2)} MB',
          ),
        ].join('\n'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

class _PlaylistFramePainter extends CustomPainter {
  _PlaylistFramePainter(this.skin, {required this.focused});

  final WszSkin skin;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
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

class _PlaylistShadePainter extends CustomPainter {
  _PlaylistShadePainter(this.skin, {required this.focused});

  final WszSkin skin;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    tileSprite(
      canvas,
      skin,
      PlaylistSprites.shadeTile,
      Rect.fromLTWH(25, 0, w - 75, 14),
    );
    paintSprite(canvas, skin, PlaylistSprites.shadeLeft, Offset.zero);
    paintSprite(
      canvas,
      skin,
      focused ? PlaylistSprites.shadeRightFocused : PlaylistSprites.shadeRight,
      Offset(w - 50, 0),
    );
  }

  @override
  bool shouldRepaint(_PlaylistShadePainter old) =>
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
  final Set<int> selected;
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
      if (selected.contains(i)) {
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
