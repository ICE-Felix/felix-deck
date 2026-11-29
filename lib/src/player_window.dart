import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:icefelix_window_manager/icefelix_window_manager.dart';

import 'clock.dart';
import 'deck_ui.dart';
import 'dev_tools.dart';
import 'panel_coordinator.dart';
import 'player_engine.dart';
import 'protocol.dart';

const XTypeGroup audioFiles = XTypeGroup(
  label: 'Audio',
  extensions: <String>['mp3', 'wav', 'ogg', 'flac'],
);

/// What the player window is made of once it is running.
typedef PlayerRuntime = ({PlayerEngine engine, PanelCoordinator panels});

/// Starts the player window: the only window that owns audio.
Future<PlayerRuntime> runPlayerWindow() async {
  WidgetsFlutterBinding.ensureInitialized();
  final wm = WindowManager.instance;
  await wm.ensureInitialized();
  await wm.setTitle('Felix Deck');
  await wm.setFrameless(true);
  const size = Size(Deck.width, Deck.playerHeight);
  await wm.setMinSize(const Size(Deck.width, Deck.titleBarHeight));
  await wm.setMaxSize(size);
  await wm.setSize(size);

  final engine = PlayerEngine();
  await engine.init(outputDevice: DevTools.outputDevice);
  final panels = PanelCoordinator(engine)..start();

  if (DevTools.autoplay.isNotEmpty) {
    engine.addTracks(DevTools.autoplay.split(':'));
    unawaited(engine.playIndex(0));
  }
  runApp(
    DeckApp(
      child: PlayerWindow(engine: engine, panels: panels),
    ),
  );
  if (DevTools.openPanels) {
    await panels.toggle(PanelKind.equalizer);
    await panels.toggle(PanelKind.playlist);
  }
  DevTools.scheduleCapture('player');
  return (engine: engine, panels: panels);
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
  const PlayerWindow({super.key, required this.engine, required this.panels});

  final PlayerEngine engine;
  final PanelCoordinator panels;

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

  Future<void> _toggleShade() async {
    final shaded = !_shaded;
    final height = shaded ? Deck.titleBarHeight : Deck.playerHeight;
    final delta = height - (shaded ? Deck.playerHeight : Deck.titleBarHeight);
    setState(() => _shaded = shaded);
    await _wm.setSize(Size(Deck.width, height));
    await widget.panels.playerHeightChanged(delta);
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
      ],
    );
  }
}
