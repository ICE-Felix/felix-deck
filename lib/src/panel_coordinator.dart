import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:icefelix_window_manager/icefelix_window_manager.dart';

import 'deck_layout.dart';
import 'docking.dart';
import 'player_engine.dart';
import 'protocol.dart';

/// Runs in the player window. Opens and closes the panel windows, keeps them
/// docked, feeds them state and executes the commands they send.
class PanelCoordinator extends ChangeNotifier {
  PanelCoordinator(this._engine);

  final PlayerEngine _engine;
  final WindowManager _wm = WindowManager.instance;

  final Map<String, WindowId> _panels = <String, WindowId>{};
  final Map<WindowId, Rect> _panelRects = <WindowId, Rect>{};
  final Set<WindowId> _docked = <WindowId>{};

  /// Panels being opened right now, so a double click cannot open two.
  final Set<String> _opening = <String>{};

  StreamSubscription<WindowMessage>? _messagesSub;
  StreamSubscription<List<WindowId>>? _changesSub;

  bool isOpen(String kind) => _panels.containsKey(kind);

  /// Window sizes of the current look.
  DeckLayout layout = DeckLayout.builtIn;

  /// Whether the windows are drawn from a classic skin.
  bool skinned = false;

  /// Switches every open panel to the current look and re-stacks the docked
  /// ones under the player at their new sizes.
  Future<void> themeChanged() async {
    final player = _playerRect;
    final docked = _docked.toList()
      ..sort((a, b) => _panelRects[a]!.top.compareTo(_panelRects[b]!.top));
    for (final entry in _panels.entries) {
      final height = entry.key == PanelKind.equalizer
          ? layout.equalizerHeight
          : layout.playlistHeight;
      final old = _panelRects[entry.value]!;
      _panelRects[entry.value] = old.topLeft & Size(layout.width, height);
      await _send(entry.value, <String, Object?>{
        Msg.type: Msg.theme,
        'skinned': skinned,
        'scale': layout.scale,
      });
    }
    var top = player.bottom;
    for (final id in docked) {
      final rect = Offset(player.left, top) & _panelRects[id]!.size;
      _panelRects[id] = rect;
      top = rect.bottom;
      await _send(id, rectToMessage(Msg.snapTo, rect));
    }
  }

  /// Whether the panel is open and currently docked.
  bool isDocked(String kind) => _docked.contains(_panels[kind]);

  /// Where the panel last reported itself, in global coordinates.
  Rect? panelRect(String kind) => _panelRects[_panels[kind]];

  /// Asks a panel to move, exactly as a snap does. The panel then reports its
  /// new position, which goes through the normal docking decision. Used by
  /// the integration tests to stand in for the user dragging a panel.
  @visibleForTesting
  Future<void> debugMovePanel(String kind, Offset position) async {
    final id = _panels[kind]!;
    final size = _panelRects[id]!.size;
    await _send(id, rectToMessage(Msg.snapTo, position & size));
  }

  void start() {
    _messagesSub = _wm.windows.messages.listen(_onMessage);
    _changesSub = _wm.windows.changes.listen(_onWindowsChanged);
    _engine.addListener(_broadcastState);
    _engine.position.addListener(_broadcastPosition);
  }

  @override
  void dispose() {
    _engine.removeListener(_broadcastState);
    _engine.position.removeListener(_broadcastPosition);
    unawaited(_messagesSub?.cancel());
    unawaited(_changesSub?.cancel());
    super.dispose();
  }

  Rect get _playerRect {
    final bounds = _wm.snapshot.value.bounds;
    return (bounds.position ?? Offset.zero) & bounds.size;
  }

  // ------------------------------------------------------------ open / close

  Future<void> toggle(String kind) async {
    final open = _panels[kind];
    if (open != null) {
      await _wm.windows.close(open);
      return;
    }
    if (!_opening.add(kind)) return;
    try {
      final height = kind == PanelKind.equalizer
          ? layout.equalizerHeight
          : layout.playlistHeight;
      final rect = _nextDockSlot(height);
      final id = await _wm.windows.create(
        entrypoint: kind == PanelKind.equalizer
            ? 'equalizerMain'
            : 'playlistMain',
        // Who to talk to, where to settle once styled, and which look.
        arguments:
            '${_wm.windows.current.value}|${rect.left}|${rect.top}|'
            '${skinned ? 1 : 0}|${layout.scale}',
        bounds: WindowBounds(position: rect.topLeft, size: rect.size),
        visible: false,
      );
      _panels[kind] = id;
      _panelRects[id] = rect;
      await _wm.windows.attach(id);
      _docked.add(id);
      notifyListeners();
    } finally {
      _opening.remove(kind);
    }
  }

  /// The free slot directly under the player and the panels docked below it.
  Rect _nextDockSlot(double height) {
    final player = _playerRect;
    var bottom = player.bottom;
    for (final id in _docked) {
      final rect = _panelRects[id];
      if (rect != null && rect.bottom > bottom) bottom = rect.bottom;
    }
    return Rect.fromLTWH(player.left, bottom, layout.width, height);
  }

  void _onWindowsChanged(List<WindowId> open) {
    final closed = _panels.entries
        .where((entry) => !open.contains(entry.value))
        .map((entry) => entry.key)
        .toList();
    if (closed.isEmpty) return;
    for (final kind in closed) {
      final id = _panels.remove(kind)!;
      _panelRects.remove(id);
      _docked.remove(id);
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------- docking

  /// Moves the panels docked below the player when its height changes, as it
  /// does when the player is rolled up into its title bar.
  Future<void> playerHeightChanged(double delta) async {
    final playerTop = _playerRect.top;
    for (final id in _docked) {
      final rect = _panelRects[id];
      if (rect == null || rect.top < playerTop) continue;
      final moved = rect.shift(Offset(0, delta));
      _panelRects[id] = moved;
      await _send(id, rectToMessage(Msg.snapTo, moved));
    }
  }

  Future<void> _onPanelMoved(WindowId id, Rect rect) async {
    final previous = _panelRects[id];
    _panelRects[id] = rect;
    // A docked panel that only changed height (rolled up or down) pushes or
    // pulls the docked panels below it, like the player does.
    if (previous != null &&
        _docked.contains(id) &&
        previous.topLeft == rect.topLeft &&
        previous.height != rect.height) {
      final delta = rect.height - previous.height;
      for (final other in _docked) {
        final r = _panelRects[other];
        if (other == id || r == null || r.top < previous.bottom - 0.5) continue;
        final moved = r.shift(Offset(0, delta));
        _panelRects[other] = moved;
        await _send(other, rectToMessage(Msg.snapTo, moved));
      }
      return;
    }
    final anchors = <Rect>[
      _playerRect,
      for (final other in _docked)
        if (other != id && _panelRects[other] != null) _panelRects[other]!,
    ];
    final snap = snapToAnchors(rect, anchors);
    if (snap == null) {
      if (_docked.remove(id)) await _wm.windows.detach(id);
      return;
    }
    if (snap.position != rect.topLeft) {
      _panelRects[id] = snap.position & rect.size;
      await _send(id, rectToMessage(Msg.snapTo, _panelRects[id]!));
    }
    if (_docked.add(id)) await _wm.windows.attach(id);
  }

  // --------------------------------------------------------------- messages

  Future<void> _onMessage(WindowMessage message) async {
    final data = message.data;
    if (data is! Map) return;
    switch (data[Msg.type]) {
      case Msg.hello:
        await _send(message.from, _engine.deckState.toMessage());
      case Msg.moved:
        await _onPanelMoved(message.from, rectFromMessage(data));
      case Msg.addTracks:
        _engine.addTracks((data['paths']! as List<Object?>).cast<String>());
      case Msg.selectTrack:
        await _engine.playIndex(data['index']! as int);
      case Msg.removeTrack:
        await _engine.removeTrack(data['index']! as int);
      case Msg.clearTracks:
        await _engine.clearTracks();
      case Msg.setEq:
        _engine.setEqualizer(
          enabled: data['enabled']! as bool,
          gainsDb: (data['gainsDb']! as List<Object?>)
              .map((value) => (value! as num).toDouble())
              .toList(growable: false),
        );
      case Msg.removeTracks:
        await _engine.removeTracks(_indices(data));
      case Msg.cropTracks:
        await _engine.cropTracks(_indices(data));
      case Msg.sortTracks:
        _engine.sortByTitle();
      case Msg.removeMissing:
        await _engine.removeMissing();
      case Msg.replaceTracks:
        await _engine.clearTracks();
        _engine.addTracks((data['paths']! as List<Object?>).cast<String>());
      case Msg.setVolume:
        _engine.setVolume((data['value']! as num).toDouble());
      case Msg.setBalance:
        _engine.setBalance((data['value']! as num).toDouble());
      case Msg.setPreamp:
        _engine.setPreamp((data['value']! as num).toDouble());
      case Msg.setEqAuto:
        _engine.setEqAuto(data['value']! as bool);
      case Msg.transport:
        await _transport(data['action']! as String);
    }
  }

  List<int> _indices(Map<Object?, Object?> data) =>
      (data['indices']! as List<Object?>).cast<int>();

  /// Opens files for the user; set by the player window, which owns the UI.
  VoidCallback? onEject;

  Future<void> _transport(String action) async {
    switch (action) {
      case 'previous':
        await _engine.previous();
      case 'play':
        if (_engine.isPlaying) {
          _engine.seek(Duration.zero);
        } else {
          await _engine.togglePlay();
        }
      case 'pause':
        if (_engine.currentTrack != null) await _engine.togglePlay();
      case 'stop':
        await _engine.stop();
      case 'next':
        await _engine.next();
      case 'eject':
        onEject?.call();
    }
  }

  /// The playlist shows the playing position in its small display.
  void _broadcastPosition() {
    final playlist = _panels[PanelKind.playlist];
    if (playlist == null) return;
    unawaited(
      _send(playlist, <String, Object?>{
        Msg.type: Msg.position,
        'ms': _engine.position.value.inMilliseconds,
      }),
    );
  }

  void _broadcastState() {
    final message = _engine.deckState.toMessage();
    for (final id in _panels.values) {
      unawaited(_send(id, message));
    }
  }

  /// Sends to a panel, ignoring the race where it closed a moment ago.
  Future<void> _send(WindowId id, Map<String, Object?> message) async {
    try {
      await _wm.windows.send(id, message);
    } on PlatformException catch (error) {
      if (error.code != 'window_not_found') rethrow;
    }
  }
}
