import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:icefelix_window_manager/icefelix_window_manager.dart';

import 'deck_ui.dart';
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
  }

  @override
  void dispose() {
    _engine.removeListener(_broadcastState);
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
          ? Deck.equalizerHeight
          : Deck.playlistHeight;
      final rect = _nextDockSlot(height);
      final id = await _wm.windows.create(
        entrypoint: kind == PanelKind.equalizer
            ? 'equalizerMain'
            : 'playlistMain',
        // Who to talk to, and where to settle once styled.
        arguments: '${_wm.windows.current.value}|${rect.left}|${rect.top}',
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
    return Rect.fromLTWH(player.left, bottom, Deck.width, height);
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
    _panelRects[id] = rect;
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
    }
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
