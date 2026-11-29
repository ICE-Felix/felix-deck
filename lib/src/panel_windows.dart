import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:icefelix_window_manager/icefelix_window_manager.dart';

import 'deck_layout.dart';
import 'deck_ui.dart';
import 'dev_tools.dart';
import 'player_window.dart';
import 'protocol.dart';
import 'skin/skin_panels.dart';
import 'skin/wsz_skin.dart';

/// Link from a panel window to the player window that opened it.
///
/// A panel owns no audio state. It asks the player for the current state,
/// renders what it gets back, and reports its own moves so the player can
/// decide whether it docks.
class PanelLink extends ChangeNotifier {
  PanelLink(this._player);

  final WindowId _player;
  final WindowManager _wm = WindowManager.instance;

  DeckState _state = const DeckState();

  /// Whether the player asks for the classic-skin look.
  bool skinned = false;

  /// Skin pixels to logical pixels when [skinned].
  double scale = DeckLayout.skinScale;

  /// Playing position, as last reported by the player.
  final ValueNotifier<Duration> position = ValueNotifier<Duration>(
    Duration.zero,
  );

  /// Bumped every time the player switches the look.
  final ValueNotifier<int> themeChanges = ValueNotifier<int>(0);
  DeckState get state => _state;

  StreamSubscription<WindowMessage>? _messagesSub;
  StreamSubscription<WindowEvent>? _eventsSub;
  StreamSubscription<List<WindowId>>? _changesSub;
  Timer? _moveDebounce;

  Future<void> start() async {
    _messagesSub = _wm.windows.messages.listen(_onMessage);
    _eventsSub = _wm.events.listen((event) {
      if (event is WindowMoveEvent || event is WindowResizeEvent) {
        // Report once the window has stopped moving: snapping while the
        // user is still dragging would fight the drag.
        _moveDebounce?.cancel();
        _moveDebounce = Timer(const Duration(milliseconds: 160), _reportRect);
      }
    });
    // A panel has no purpose without its player.
    _changesSub = _wm.windows.changes.listen((open) {
      if (!open.contains(_player)) unawaited(_wm.destroy());
    });
    await send(<String, Object?>{Msg.type: Msg.hello});
  }

  Future<void> send(Map<String, Object?> message) async {
    try {
      await _wm.windows.send(_player, message);
    } on PlatformException catch (error) {
      if (error.code != 'window_not_found') rethrow;
    }
  }

  void _reportRect() {
    final bounds = _wm.snapshot.value.bounds;
    final position = bounds.position;
    if (position == null) return;
    unawaited(send(rectToMessage(Msg.moved, position & bounds.size)));
  }

  Future<void> _onMessage(WindowMessage message) async {
    final data = message.data;
    if (message.from != _player || data is! Map) return;
    switch (data[Msg.type]) {
      case Msg.state:
        _state = DeckState.fromMessage(data);
        notifyListeners();
      case Msg.snapTo:
        await _wm.setPosition(rectFromMessage(data).topLeft);
      case Msg.position:
        position.value = Duration(milliseconds: data['ms']! as int);
      case Msg.theme:
        skinned = data['skinned']! as bool;
        scale = (data['scale'] as num?)?.toDouble() ?? scale;
        themeChanges.value++;
    }
  }

  @override
  void dispose() {
    _moveDebounce?.cancel();
    unawaited(_messagesSub?.cancel());
    unawaited(_eventsSub?.cancel());
    unawaited(_changesSub?.cancel());
    super.dispose();
  }
}

/// Sizes a panel window for the current look. [shaded] rolls it up to its
/// title bar; [playlistHeight] keeps a resized playlist's height.
Future<void> _applyPanelLayout(
  String kind, {
  required bool skinned,
  required double scale,
  bool shaded = false,
  double? playlistHeight,
}) async {
  final wm = WindowManager.instance;
  final layout = skinned ? DeckLayout.forSkin(scale) : DeckLayout.builtIn;
  if (shaded) {
    final size = Size(layout.width, layout.shadeHeight);
    await wm.setMinSize(size);
    await wm.setMaxSize(size);
    await wm.setSize(size);
  } else if (kind == PanelKind.equalizer) {
    final size = Size(layout.width, layout.equalizerHeight);
    await wm.setMinSize(size);
    await wm.setMaxSize(size);
    await wm.setSize(size);
  } else {
    await wm.setMinSize(Size(layout.width, layout.playlistMinHeight));
    await wm.setMaxSize(Size(layout.width, layout.playlistMaxHeight));
    await wm.setSize(
      Size(
        layout.width,
        (playlistHeight ?? layout.playlistHeight).clamp(
          layout.playlistMinHeight,
          layout.playlistMaxHeight,
        ),
      ),
    );
  }
}

/// The saved skin, or null when there is none or it no longer loads.
Future<WszSkin?> _loadSavedSkin() async {
  final bytes = ThemeStore.read();
  if (bytes == null) return null;
  try {
    return await WszSkin.decode(bytes);
  } on SkinException {
    return null;
  }
}

/// Common start-up of a panel window: style it, connect it, then show it.
Future<void> _runPanel(String kind) async {
  WidgetsFlutterBinding.ensureInitialized();
  final wm = WindowManager.instance;
  await wm.ensureInitialized();
  await wm.setFrameless(true);

  // Arguments are "<player window id>|<x>|<y>|<1 if skinned>|<skin scale>".
  // Dropping the system title bar shifts the window, so it moves to its slot
  // only after being styled.
  final launch = wm.windows.arguments!.split('|');
  final player = WindowId(int.parse(launch[0]));
  final link = PanelLink(player)
    ..skinned = launch.length > 3 && launch[3] == '1'
    ..scale = launch.length > 4
        ? double.parse(launch[4])
        : DeckLayout.skinScale;
  final skin = link.skinned ? await _loadSavedSkin() : null;
  await _applyPanelLayout(kind, skinned: skin != null, scale: link.scale);
  await wm.setPosition(
    Offset(double.parse(launch[1]), double.parse(launch[2])),
  );
  await link.start();
  runApp(
    DeckApp(
      child: PanelHost(kind: kind, link: link, initialSkin: skin),
    ),
  );
  // The window was created hidden so it never appears with a system frame.
  await wm.show();
  DevTools.scheduleCapture(kind);
}

Future<void> runEqualizerWindow() => _runPanel(PanelKind.equalizer);

Future<void> runPlaylistWindow() => _runPanel(PanelKind.playlist);

/// Shows a panel in the current look and follows the player when it changes.
class PanelHost extends StatefulWidget {
  const PanelHost({
    super.key,
    required this.kind,
    required this.link,
    this.initialSkin,
  });

  final String kind;
  final PanelLink link;
  final WszSkin? initialSkin;

  @override
  State<PanelHost> createState() => _PanelHostState();
}

class _PanelHostState extends State<PanelHost> {
  final WindowManager _wm = WindowManager.instance;
  late WszSkin? _skin = widget.initialSkin;
  bool _shaded = false;
  StreamSubscription<WindowEvent>? _resizeSub;
  Timer? _snapRows;

  PanelLink get _link => widget.link;
  double get _scale => _link.scale;

  @override
  void initState() {
    super.initState();
    _link.themeChanges.addListener(_onThemeChanged);
    // A skinned playlist grows and shrinks in whole 29-pixel rows: snap to
    // the nearest row once the user stops resizing.
    _resizeSub = _wm.events.listen((event) {
      if (event is! WindowResizeEvent ||
          _skin == null ||
          _shaded ||
          widget.kind != PanelKind.playlist) {
        return;
      }
      _snapRows?.cancel();
      _snapRows = Timer(const Duration(milliseconds: 250), _snapToRows);
    });
  }

  @override
  void dispose() {
    _snapRows?.cancel();
    unawaited(_resizeSub?.cancel());
    _link.themeChanges.removeListener(_onThemeChanged);
    super.dispose();
  }

  Future<void> _snapToRows() async {
    final height = _wm.snapshot.value.bounds.size.height / _scale;
    final rows = ((height - 58) / 29).round().clamp(2, 24);
    final snapped = DeckLayout.playlistHeightForRows(rows) * _scale;
    if ((snapped - height * _scale).abs() < 0.5) return;
    await _wm.setSize(Size(275 * _scale, snapped));
  }

  Future<void> _onThemeChanged() async {
    final skin = _link.skinned ? await _loadSavedSkin() : null;
    _shaded = false;
    await _applyPanelLayout(widget.kind, skinned: skin != null, scale: _scale);
    if (!mounted) return;
    final previous = _skin;
    setState(() => _skin = skin);
    WidgetsBinding.instance.addPostFrameCallback((_) => previous?.dispose());
  }

  Future<void> _toggleShade() async {
    final shaded = !_shaded;
    final keepHeight = _wm.snapshot.value.bounds.size.height;
    setState(() => _shaded = shaded);
    await _applyPanelLayout(
      widget.kind,
      skinned: true,
      scale: _scale,
      shaded: shaded,
      playlistHeight: shaded ? null : _unshadedHeight,
    );
    if (shaded) _unshadedHeight = keepHeight;
  }

  double? _unshadedHeight;

  void _send(String type, [Map<String, Object?> data = const {}]) =>
      unawaited(_link.send(<String, Object?>{Msg.type: type, ...data}));

  @override
  Widget build(BuildContext context) {
    final skin = _skin;
    if (skin == null) {
      return widget.kind == PanelKind.equalizer
          ? EqualizerWindow(link: _link)
          : PlaylistWindow(link: _link);
    }
    return ListenableBuilder(
      listenable: Listenable.merge([_link, _wm.snapshot]),
      builder: (context, _) {
        final state = _link.state;
        if (widget.kind == PanelKind.equalizer) {
          return SkinEqualizerWindow(
            skin: skin,
            state: state,
            shaded: _shaded,
            focused: _wm.snapshot.value.isFocused,
            onClose: _wm.close,
            onDrag: _wm.startDrag,
            actions: EqualizerActions(
              setEqualizer: ({required enabled, required gainsDb}) =>
                  _send(Msg.setEq, {'enabled': enabled, 'gainsDb': gainsDb}),
              setPreamp: (db) => _send(Msg.setPreamp, {'value': db}),
              setAuto: (on) => _send(Msg.setEqAuto, {'value': on}),
              setVolume: (v) => _send(Msg.setVolume, {'value': v}),
              setBalance: (v) => _send(Msg.setBalance, {'value': v}),
              toggleShade: _toggleShade,
            ),
          );
        }
        final windowSize = _wm.snapshot.value.bounds.size;
        return ValueListenableBuilder<Duration>(
          valueListenable: _link.position,
          builder: (context, position, _) => SkinPlaylistWindow(
            skin: skin,
            state: state,
            shaded: _shaded,
            focused: _wm.snapshot.value.isFocused,
            onClose: _wm.close,
            onDrag: _wm.startDrag,
            size: Size(275, windowSize.height / _scale),
            position: position,
            actions: PlaylistActions(
              link: _link,
              send: _send,
              toggleShade: _toggleShade,
              startResize: () => _wm.startResize(ResizeDirection.bottom),
            ),
          ),
        );
      },
    );
  }
}

/// Lets the user pick audio files and adds them to the player's playlist.
Future<void> addFilesToPlaylist(PanelLink link) async {
  final files = await openFiles(acceptedTypeGroups: const [audioFiles]);
  if (files.isEmpty) return;
  await link.send(<String, Object?>{
    Msg.type: Msg.addTracks,
    'paths': files.map((file) => file.path).toList(),
  });
}

// ------------------------------------------------------------------ equalizer

class EqualizerWindow extends StatelessWidget {
  const EqualizerWindow({super.key, required this.link});

  final PanelLink link;

  void _apply({bool? enabled, List<double>? gainsDb}) {
    unawaited(
      link.send(<String, Object?>{
        Msg.type: Msg.setEq,
        'enabled': enabled ?? link.state.eqEnabled,
        'gainsDb': gainsDb ?? link.state.eqGainsDb,
      }),
    );
  }

  static String _frequencyLabel(int hz) => hz >= 1000
      ? '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)}K'
      : '$hz';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: link,
      builder: (context, _) {
        final state = link.state;
        return DeckWindow(
          title: 'EQUALIZER',
          onClose: WindowManager.instance.close,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    DeckToggle(
                      label: 'ON',
                      active: state.eqEnabled,
                      onTap: () => _apply(enabled: !state.eqEnabled),
                    ),
                    const SizedBox(width: 4),
                    DeckButton(
                      width: 44,
                      height: 16,
                      tooltip: 'Set every band to 0 dB',
                      onTap: () => _apply(
                        gainsDb: List<double>.filled(eqFrequencies.length, 0),
                      ),
                      child: const Text('RESET', style: Deck.labelStyle),
                    ),
                    const Spacer(),
                    Text(
                      '+${eqRangeDb.toInt()} / -${eqRangeDb.toInt()} dB',
                      style: Deck.labelStyle,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Bevel(
                    sunken: true,
                    color: Deck.chassisDark,
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
                    child: Row(
                      children: [
                        for (var i = 0; i < eqFrequencies.length; i++)
                          Expanded(
                            child: Column(
                              children: [
                                Expanded(
                                  child: DeckSlider(
                                    vertical: true,
                                    fillColor: state.eqEnabled
                                        ? Deck.phosphor
                                        : Deck.phosphorDim,
                                    value:
                                        (state.eqGainsDb[i] + eqRangeDb) /
                                        (2 * eqRangeDb),
                                    onChanged: (value) {
                                      final gains = List<double>.of(
                                        state.eqGainsDb,
                                      );
                                      gains[i] =
                                          value * 2 * eqRangeDb - eqRangeDb;
                                      _apply(gainsDb: gains);
                                    },
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  _frequencyLabel(eqFrequencies[i]),
                                  style: Deck.labelStyle.copyWith(
                                    fontSize: 7,
                                    letterSpacing: 0,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------------- playlist

class PlaylistWindow extends StatelessWidget {
  const PlaylistWindow({super.key, required this.link});

  final PanelLink link;

  Future<void> _addFiles() => addFilesToPlaylist(link);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: link,
      builder: (context, _) {
        final state = link.state;
        return DeckWindow(
          title: 'PLAYLIST',
          onClose: WindowManager.instance.close,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
            child: Column(
              children: [
                Expanded(
                  child: Bevel(
                    sunken: true,
                    color: Deck.display,
                    child: state.titles.isEmpty
                        ? Center(
                            child: Text(
                              'EMPTY - PRESS ADD',
                              style: Deck.lcd(11, color: Deck.phosphorDim),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            itemExtent: 18,
                            itemCount: state.titles.length,
                            itemBuilder: (context, index) => _TrackRow(
                              index: index,
                              title: state.titles[index],
                              current: index == state.currentIndex,
                              onPlay: () => link.send(<String, Object?>{
                                Msg.type: Msg.selectTrack,
                                'index': index,
                              }),
                              onRemove: () => link.send(<String, Object?>{
                                Msg.type: Msg.removeTrack,
                                'index': index,
                              }),
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    DeckButton(
                      width: 40,
                      height: 16,
                      tooltip: 'Add audio files',
                      onTap: _addFiles,
                      child: const Text('ADD', style: Deck.labelStyle),
                    ),
                    const SizedBox(width: 4),
                    DeckButton(
                      width: 46,
                      height: 16,
                      tooltip: 'Remove every track',
                      onTap: () => link.send(<String, Object?>{
                        Msg.type: Msg.clearTracks,
                      }),
                      child: const Text('CLEAR', style: Deck.labelStyle),
                    ),
                    const Spacer(),
                    Text(
                      '${state.titles.length} TRACKS',
                      style: Deck.labelStyle,
                    ),
                  ],
                ),
                // Bottom edge: drag to make the playlist taller or shorter.
                MouseRegion(
                  cursor: SystemMouseCursors.resizeUpDown,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) => WindowManager.instance.startResize(
                      ResizeDirection.bottom,
                    ),
                    child: const SizedBox(
                      height: 10,
                      child: Center(
                        child: SizedBox(
                          width: 40,
                          height: 3,
                          child: ColoredBox(color: Deck.chassisLight),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({
    required this.index,
    required this.title,
    required this.current,
    required this.onPlay,
    required this.onRemove,
  });

  final int index;
  final String title;
  final bool current;
  final VoidCallback onPlay;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final color = current ? Deck.accent : Deck.phosphor;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: onPlay,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              child: Text('${index + 1}.', style: Deck.lcd(11, color: color)),
            ),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Deck.lcd(11, color: color),
              ),
            ),
            GestureDetector(
              onTap: onRemove,
              child: const Padding(
                padding: EdgeInsets.only(left: 6),
                child: Icon(Icons.close, size: 11, color: Deck.phosphorDim),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
