import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:icefelix_window_manager/icefelix_window_manager.dart';

import 'clock.dart';
import 'deck_layout.dart';
import 'deck_ui.dart';
import 'dev_tools.dart';
import 'panel_coordinator.dart';
import 'player_engine.dart';
import 'protocol.dart';
import 'skin/skin_main.dart';
import 'skin/skin_panels.dart' show showTrackInfo;
import 'skin/wsz_skin.dart';

const XTypeGroup audioFiles = XTypeGroup(
  label: 'Audio',
  extensions: <String>['mp3', 'wav', 'ogg', 'flac'],
);

/// What the player window is made of once it is running.
typedef PlayerRuntime = ({PlayerEngine engine, PanelCoordinator panels});

/// Starts the player window: the only window that owns audio.
///
/// With [useSavedSkin] false the built-in look is used whatever the user
/// chose last time; tests rely on that.
Future<PlayerRuntime> runPlayerWindow({bool useSavedSkin = true}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final wm = WindowManager.instance;
  await wm.ensureInitialized();
  await wm.setTitle('Felix Deck');
  await wm.setFrameless(true);

  final engine = PlayerEngine();
  await engine.init(outputDevice: DevTools.outputDevice);
  final panels = PanelCoordinator(engine)..start();

  WszSkin? skin;
  if (DevTools.skin.isNotEmpty) {
    ThemeStore.save(File(DevTools.skin).readAsBytesSync());
  }
  final saved = useSavedSkin ? ThemeStore.read() : null;
  if (saved != null) {
    try {
      skin = await WszSkin.decode(saved);
    } on SkinException {
      // A skin that no longer loads falls back to the built-in look.
      ThemeStore.clear();
    }
  }
  panels
    ..skinned = skin != null
    ..layout = skin != null ? DeckLayout.skinned : DeckLayout.builtIn;
  await applyPlayerLayout(panels.layout, shaded: false);

  if (DevTools.autoplay.isNotEmpty) {
    engine.addTracks(DevTools.autoplay.split(':'));
    unawaited(engine.playIndex(0));
  }
  runApp(
    DeckApp(
      child: PlayerWindow(engine: engine, panels: panels, initialSkin: skin),
    ),
  );
  if (DevTools.openPanels) {
    await panels.toggle(PanelKind.equalizer);
    await panels.toggle(PanelKind.playlist);
  }
  DevTools.scheduleCapture('player');
  return (engine: engine, panels: panels);
}

/// Sizes the player window for [layout].
Future<void> applyPlayerLayout(
  DeckLayout layout, {
  required bool shaded,
}) async {
  final wm = WindowManager.instance;
  final size = Size(
    layout.width,
    shaded ? layout.shadeHeight : layout.playerHeight,
  );
  await wm.setMinSize(Size(layout.width, layout.shadeHeight));
  await wm.setMaxSize(Size(layout.width, layout.playerHeight));
  await wm.setSize(size);
  // The snapshot catches up asynchronously; docking reads it, so wait until
  // it shows the new size (bounded, in case the system adjusts it).
  final deadline = DateTime.now().add(const Duration(seconds: 1));
  while (wm.snapshot.value.bounds.size != size &&
      DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 16));
  }
}

/// Shared MaterialApp shell for all three windows.
class DeckApp extends StatelessWidget {
  const DeckApp({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true),
    home: Material(color: Deck.chassis, child: child),
  );
}

class PlayerWindow extends StatefulWidget {
  const PlayerWindow({
    super.key,
    required this.engine,
    required this.panels,
    this.initialSkin,
  });

  final PlayerEngine engine;
  final PanelCoordinator panels;
  final WszSkin? initialSkin;

  @override
  State<PlayerWindow> createState() => _PlayerWindowState();
}

class _PlayerWindowState extends State<PlayerWindow> {
  final WindowManager _wm = WindowManager.instance;
  bool _shaded = false;
  bool _onTop = false;
  ClockMode _clockMode = ClockMode.elapsed;

  /// Seek position while the user drags the seek bar, null otherwise.
  double? _scrubbing;

  PlayerEngine get _engine => widget.engine;

  late WszSkin? _skin = widget.initialSkin;

  @override
  void initState() {
    super.initState();
    // The playlist's small eject button asks the player to open files.
    widget.panels.onEject = () => unawaited(_openFiles());
  }

  DeckLayout get _layout => widget.panels.layout;

  Future<void> _toggleShade() async {
    final shaded = !_shaded;
    final full = _layout.playerHeight;
    final rolled = _layout.shadeHeight;
    final delta = shaded ? rolled - full : full - rolled;
    setState(() => _shaded = shaded);
    await _wm.setSize(Size(_layout.width, shaded ? rolled : full));
    await widget.panels.playerHeightChanged(delta);
  }

  void _showInfo() {
    final track = _engine.currentTrack;
    if (track == null) return;
    unawaited(
      showTrackInfo(
        context,
        track.path,
        track.title,
        _engine.duration.inMilliseconds,
      ),
    );
  }

  /// Switches a skinned look between its natural size and double size.
  Future<void> _toggleDoubleSize() async {
    if (_skin == null) return;
    final scale = widget.panels.layout.scale >= 2 ? 1.0 : 2.0;
    widget.panels.layout = DeckLayout.forSkin(scale);
    setState(() {});
    await applyPlayerLayout(widget.panels.layout, shaded: _shaded);
    await widget.panels.themeChanged();
  }

  void _showAbout() => showAboutDialog(
    context: context,
    applicationName: 'Felix Deck',
    applicationLegalese:
        'A case study for icefelix_window_manager.\n'
        'Skins are the work of their authors.',
  );

  Future<void> _showOptions(Offset globalPosition) async {
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPosition.dx,
        globalPosition.dy,
        globalPosition.dx,
        globalPosition.dy,
      ),
      items: [
        const PopupMenuItem(value: 'load', child: Text('Load skin (.wsz)…')),
        PopupMenuItem(
          value: 'builtin',
          enabled: _skin != null,
          child: const Text('Built-in look'),
        ),
      ],
    );
    switch (choice) {
      case 'load':
        await _pickSkin();
      case 'builtin':
        await _applySkin(null);
    }
  }

  Future<void> _pickSkin() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Classic skin', extensions: <String>['wsz', 'zip']),
      ],
    );
    if (file == null) return;
    await _applySkinBytes(await file.readAsBytes());
  }

  /// Decodes, saves and applies a skin; reports a skin that cannot be used.
  Future<void> _applySkinBytes(Uint8List bytes) async {
    final WszSkin skin;
    try {
      skin = await WszSkin.decode(bytes);
    } on SkinException catch (error) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Cannot use this skin'),
          content: Text(error.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    ThemeStore.save(bytes);
    await _applySkin(skin);
  }

  /// Switches every window to [skin], or to the built-in look when null.
  Future<void> _applySkin(WszSkin? skin) async {
    if (skin == null) ThemeStore.clear();
    final previous = _skin;
    widget.panels
      ..skinned = skin != null
      ..layout = skin != null ? DeckLayout.skinned : DeckLayout.builtIn;
    setState(() => _skin = skin);
    await applyPlayerLayout(widget.panels.layout, shaded: _shaded);
    await widget.panels.themeChanged();
    // Drawn with the new skin from the next frame on.
    WidgetsBinding.instance.addPostFrameCallback((_) => previous?.dispose());
  }

  Future<void> _toggleOnTop() async {
    final onTop = !_onTop;
    await _wm.setAlwaysOnTop(onTop);
    setState(() => _onTop = onTop);
  }

  Future<void> _openFiles() async {
    final files = await openFiles(acceptedTypeGroups: const [audioFiles]);
    if (files.isEmpty) return;
    final wasEmpty = _engine.tracks.isEmpty;
    _engine.addTracks(files.map((file) => file.path));
    if (wasEmpty) await _engine.playIndex(0);
  }

  @override
  Widget build(BuildContext context) {
    final skin = _skin;
    if (skin != null) {
      return ListenableBuilder(
        listenable: widget.panels,
        builder: (context, _) => SkinMainWindow(
          skin: skin,
          engine: _engine,
          shaded: _shaded,
          onTop: _onTop,
          equalizerOpen: widget.panels.isOpen(PanelKind.equalizer),
          playlistOpen: widget.panels.isOpen(PanelKind.playlist),
          actions: MainWindowActions(
            openFiles: _openFiles,
            toggleShade: _toggleShade,
            toggleEqualizer: () =>
                unawaited(widget.panels.toggle(PanelKind.equalizer)),
            togglePlaylist: () =>
                unawaited(widget.panels.toggle(PanelKind.playlist)),
            toggleOnTop: _toggleOnTop,
            showOptions: _showOptions,
            showInfo: _showInfo,
            toggleDoubleSize: _toggleDoubleSize,
            showAbout: _showAbout,
          ),
          doubleSize: widget.panels.layout.scale >= 2,
        ),
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([_engine, widget.panels]),
      builder: (context, _) => DeckWindow(
        title: 'FELIX DECK',
        onShade: _toggleShade,
        onClose: _wm.close,
        showBody: !_shaded,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
          child: Column(
            children: [
              SizedBox(height: 62, child: _buildDisplay()),
              const SizedBox(height: 8),
              SizedBox(height: 14, child: _buildSeekBar()),
              const SizedBox(height: 8),
              SizedBox(height: 24, child: _buildControls()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDisplay() {
    final track = _engine.currentTrack;
    final headline = _engine.lastError ?? track?.title ?? 'NO TRACK LOADED';
    final number = track == null
        ? ''
        : '${_engine.currentIndex + 1}/${_engine.tracks.length}  ';
    return Bevel(
      sunken: true,
      color: Deck.display,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Row(
        children: [
          SizedBox(
            width: 104,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      _engine.isPlaying ? Icons.play_arrow : Icons.pause,
                      size: 12,
                      color: _engine.currentTrack == null
                          ? Deck.phosphorDim
                          : Deck.phosphor,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: GestureDetector(
                        key: const Key('clock'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () =>
                            setState(() => _clockMode = _clockMode.next),
                        child: ValueListenableBuilder<Duration>(
                          valueListenable: _engine.position,
                          builder: (context, position, _) => FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              clockText(
                                _clockMode,
                                position: position,
                                duration: _engine.duration,
                                playlistRemaining: _engine.playlistRemaining(
                                  position,
                                ),
                              ),
                              style: Deck.lcd(24),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  _clockMode.label,
                  style: Deck.lcd(10, color: Deck.phosphorDim),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '$number$headline',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Deck.lcd(
                    11,
                    color: _engine.lastError == null
                        ? Deck.phosphor
                        : Deck.accent,
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(child: SpectrumBars(spectrum: _engine.spectrum)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSeekBar() {
    final durationMs = _engine.duration.inMilliseconds;
    return ValueListenableBuilder<Duration>(
      valueListenable: _engine.position,
      builder: (context, position, _) {
        final live = durationMs == 0
            ? 0.0
            : position.inMilliseconds / durationMs;
        return DeckSlider(
          value: _scrubbing ?? live,
          fillColor: Deck.accent,
          onChanged: (value) => setState(() => _scrubbing = value),
          onChangeEnd: (value) {
            _engine.seek(Duration(milliseconds: (value * durationMs).round()));
            setState(() => _scrubbing = null);
          },
        );
      },
    );
  }

  Widget _buildControls() {
    Widget transport(IconData icon, String tip, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(right: 3),
      child: DeckButton(
        width: 30,
        height: 24,
        tooltip: tip,
        onTap: onTap,
        child: Icon(icon, size: 16, color: Deck.label),
      ),
    );

    return Row(
      children: [
        transport(Icons.skip_previous, 'Previous', _engine.previous),
        transport(
          _engine.isPlaying ? Icons.pause : Icons.play_arrow,
          _engine.isPlaying ? 'Pause' : 'Play',
          _engine.togglePlay,
        ),
        transport(Icons.stop, 'Stop', _engine.stop),
        transport(Icons.skip_next, 'Next', _engine.next),
        transport(Icons.eject, 'Open files', _openFiles),
        const SizedBox(width: 6),
        const Icon(Icons.volume_up, size: 12, color: Deck.label),
        const SizedBox(width: 4),
        Expanded(
          child: DeckSlider(
            value: _engine.volume,
            onChanged: _engine.setVolume,
          ),
        ),
        const SizedBox(width: 8),
        DeckToggle(
          label: 'EQ',
          tooltip: 'Equalizer window',
          active: widget.panels.isOpen(PanelKind.equalizer),
          onTap: () => unawaited(widget.panels.toggle(PanelKind.equalizer)),
        ),
        const SizedBox(width: 3),
        DeckToggle(
          label: 'PL',
          tooltip: 'Playlist window',
          active: widget.panels.isOpen(PanelKind.playlist),
          onTap: () => unawaited(widget.panels.toggle(PanelKind.playlist)),
        ),
        const SizedBox(width: 3),
        DeckToggle(
          label: 'TOP',
          tooltip: 'Always on top',
          active: _onTop,
          onTap: _toggleOnTop,
        ),
        const SizedBox(width: 3),
        Builder(
          builder: (context) => DeckToggle(
            label: 'SKIN',
            tooltip: 'Load a classic skin (.wsz)',
            active: false,
            onTap: () {
              final box = context.findRenderObject()! as RenderBox;
              unawaited(
                _showOptions(
                  box.localToGlobal(box.size.bottomLeft(Offset.zero)),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
