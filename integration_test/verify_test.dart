// End-to-end checks against the real app, real windows and real audio files.
//
//     flutter drive --driver=test_driver/integration_test.dart \
//       --target=integration_test/verify_test.dart -d macos
//
// The audio files are read from `demo/` inside the app's sandbox container
// (see the README); tests that need a missing file are skipped.

import 'dart:io';
import 'dart:typed_data';

import 'package:felix_deck/src/deck_ui.dart';
import 'package:felix_deck/src/panel_windows.dart';
import 'package:felix_deck/src/player_window.dart';
import 'package:felix_deck/src/protocol.dart';
import 'package:felix_deck/src/spectrum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icefelix_window_manager/icefelix_window_manager.dart';
import 'package:integration_test/integration_test.dart';

// Panel entrypoints must be declared in the library that holds `main`.
@pragma('vm:entry-point')
void equalizerMain() => runEqualizerWindow();

@pragma('vm:entry-point')
void playlistMain() => runPlaylistWindow();

/// Width of one bin of the live output spectrum.
final double _binHz = binWidthHz(spectrumWindow ~/ 2);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final demo = '${Platform.environment['HOME']}/demo';
  final wm = WindowManager.instance;
  late PlayerRuntime rt;

  bool missing(String name) => !File('$demo/$name').existsSync();
  bool files3Missing() =>
      missing('real_mix.mp3') ||
      missing('real_instrumental.flac') ||
      missing('real_mix.wav');

  setUpAll(() async {
    rt = await runPlayerWindow(useSavedSkin: false);
  });

  Future<void> waitUntil(
    bool Function() condition,
    String description, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    fail('Timed out waiting for: $description');
  }

  /// Average magnitude around [hz] in the live output spectrum over [window].
  Future<double> magnitudeAt(
    double hz, {
    Duration window = const Duration(milliseconds: 1200),
  }) async {
    final bin = (hz / _binHz).round();
    var sum = 0.0;
    var samples = 0;
    void sample() {
      final Float32List fft = rt.engine.spectrum.value;
      if (fft.length <= bin + 1) return;
      var peak = 0.0;
      for (var i = bin - 1; i <= bin + 1; i++) {
        if (fft[i] > peak) peak = fft[i];
      }
      sum += peak;
      samples++;
    }

    rt.engine.spectrum.addListener(sample);
    await Future<void>.delayed(window);
    rt.engine.spectrum.removeListener(sample);
    expect(samples, greaterThan(10), reason: 'no spectrum data arrived');
    return sum / samples;
  }

  Future<void> playOnly(String name) async {
    await rt.engine.clearTracks();
    rt.engine.addTracks(['$demo/$name']);
    await rt.engine.playIndex(0);
    await waitUntil(
      () => rt.engine.isPlaying && rt.engine.duration > Duration.zero,
      '$name to start playing',
    );
    expect(rt.engine.lastError, isNull);
  }

  // ------------------------------------------------------------------ audio

  for (final file in [
    'real_mix.wav',
    'real_mix.mp3',
    'real_instrumental.flac',
  ]) {
    testWidgets(
      'plays $file: duration known, position advances, output has signal',
      (tester) async {
        await playOnly(file);
        expect(rt.engine.duration.inSeconds, inInclusiveRange(35, 45));

        final before = rt.engine.position.value;
        final levels = <double>[];
        void sample() =>
            levels.addAll(barLevels(rt.engine.spectrum.value, spectrumBars));
        rt.engine.spectrum.addListener(sample);
        await Future<void>.delayed(const Duration(seconds: 3));
        rt.engine.spectrum.removeListener(sample);

        final advanced = rt.engine.position.value - before;
        expect(advanced.inMilliseconds, inInclusiveRange(2400, 3600));
        levels.sort();
        double pct(double p) => levels[(levels.length * p).floor()];
        // ignore: avoid_print
        print(
          'SPECTRUM $file bars: p50=${pct(0.5).toStringAsFixed(2)} '
          'p90=${pct(0.9).toStringAsFixed(2)} '
          'p99=${pct(0.99).toStringAsFixed(2)} '
          'saturated=${(levels.where((l) => l >= 0.99).length / levels.length * 100).toStringAsFixed(1)}%',
        );
        expect(pct(0.9), greaterThan(0.05), reason: 'output is silent');
        await rt.engine.stop();
      },
      skip: missing(file),
    );
  }

  testWidgets('the equalizer changes the sound: cutting 1 kHz lowers 1 kHz only', (
    tester,
  ) async {
    await playOnly('tones.wav');
    // Below full scale, so the tones do not clip at the top of the scale.
    rt.engine.setVolume(0.4);
    final flat = List<double>.filled(eqFrequencies.length, 0);
    rt.engine.setEqualizer(enabled: true, gainsDb: flat);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final low0 = await magnitudeAt(1000);
    final high0 = await magnitudeAt(6000);

    final cut = List<double>.of(flat)..[eqFrequencies.indexOf(1000)] = -12;
    rt.engine.setEqualizer(enabled: true, gainsDb: cut);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final low1 = await magnitudeAt(1000);
    final high1 = await magnitudeAt(6000);

    rt.engine.setEqualizer(enabled: false, gainsDb: cut);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final low2 = await magnitudeAt(1000);

    // ignore: avoid_print
    print(
      'EQ 1kHz: flat=${low0.toStringAsFixed(3)} cut=${low1.toStringAsFixed(3)} '
      'off=${low2.toStringAsFixed(3)} | 6kHz: flat=${high0.toStringAsFixed(3)} '
      'cut=${high1.toStringAsFixed(3)}',
    );
    // The spectrum is on a logarithmic scale: a 12 dB change in level moves
    // a bin by 12/40 = 0.30 (see the volume test, which applies exactly that).
    expect(low0, greaterThan(0.5));
    expect(low0 - low1, inInclusiveRange(0.24, 0.36));
    expect((high1 - high0).abs(), lessThan(0.02));
    expect((low2 - low0).abs(), lessThan(0.02));

    rt.engine.setEqualizer(enabled: true, gainsDb: flat);
    rt.engine.setVolume(0.8);
    await rt.engine.stop();
  }, skip: missing('tones.wav'));

  testWidgets('the volume control scales the output', (tester) async {
    await playOnly('tones.wav');
    rt.engine.setVolume(0.4);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final loud = await magnitudeAt(1000);
    rt.engine.setVolume(0.1);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final quiet = await magnitudeAt(1000);
    rt.engine.setVolume(0.8);
    // ignore: avoid_print
    print(
      'VOLUME 1kHz: 0.4=${loud.toStringAsFixed(3)} '
      '0.1=${quiet.toStringAsFixed(3)}',
    );
    // 0.4 -> 0.1 is a factor of four, i.e. 12 dB.
    expect(loud - quiet, inInclusiveRange(0.24, 0.36));
    await rt.engine.stop();
  }, skip: missing('tones.wav'));

  testWidgets(
    'the playlist advances to the next track when one ends, then stops',
    (tester) async {
      await rt.engine.clearTracks();
      rt.engine.addTracks(['$demo/tones.wav', '$demo/real_mix.mp3']);
      await rt.engine.playIndex(0);
      await waitUntil(() => rt.engine.isPlaying, 'first track to play');
      rt.engine.seek(rt.engine.duration - const Duration(seconds: 1));

      await waitUntil(
        () => rt.engine.currentIndex == 1 && rt.engine.isPlaying,
        'the second track to start',
      );
      rt.engine.seek(rt.engine.duration - const Duration(seconds: 1));
      await waitUntil(
        () => !rt.engine.isPlaying,
        'playback to stop at the end of the playlist',
      );
      expect(rt.engine.currentIndex, 1);
    },
    skip: missing('tones.wav') || missing('real_mix.mp3'),
  );

  testWidgets(
    'clicking the clock cycles elapsed, remaining and playlist remaining',
    (tester) async {
      await rt.engine.clearTracks();
      final files = ['real_mix.mp3', 'real_instrumental.flac', 'real_mix.wav'];
      rt.engine.addTracks([for (final f in files) '$demo/$f']);
      await rt.engine.playIndex(0);
      await waitUntil(
        () => rt.engine.playlistRemaining(Duration.zero) != null,
        'the length of every track to be known',
      );
      await tester.pumpWidget(
        DeckApp(
          child: PlayerWindow(engine: rt.engine, panels: rt.panels),
        ),
      );
      final clock = find.byKey(const Key('clock'));

      String shown() => tester
          .widget<Text>(find.descendant(of: clock, matching: find.byType(Text)))
          .data!;
      int seconds(String text) {
        final parts = text.replaceFirst('-', '').split(':');
        return int.parse(parts[0]) * 60 + int.parse(parts[1]);
      }

      await tester.pump();
      expect(shown(), isNot(startsWith('-')));
      expect(find.text('ELAPSED'), findsOneWidget);

      await tester.tap(clock);
      await tester.pump();
      expect(find.text('REMAINING'), findsOneWidget);
      final trackLeft = seconds(shown());
      final trackExpected =
          (rt.engine.duration - rt.engine.position.value).inSeconds;
      expect(shown(), startsWith('-'));
      expect((trackLeft - trackExpected).abs(), lessThanOrEqualTo(1));

      await tester.tap(clock);
      await tester.pump();
      expect(find.text('LIST LEFT'), findsOneWidget);
      final listLeft = seconds(shown());
      // Three 40-second clips, minus what has played of the first.
      final listExpected = 120 - rt.engine.position.value.inSeconds;
      expect((listLeft - listExpected).abs(), lessThanOrEqualTo(2));

      await tester.tap(clock);
      await tester.pump();
      expect(find.text('ELAPSED'), findsOneWidget);
      await rt.engine.stop();
    },
    skip: files3Missing(),
  );

  // ---------------------------------------------------------------- windows

  Rect playerRect() {
    final bounds = wm.snapshot.value.bounds;
    return bounds.position! & bounds.size;
  }

  Future<void> movePlayerTo(Offset position) async {
    await wm.setPosition(position);
    await waitUntil(
      () => wm.snapshot.value.bounds.position == position,
      'the player to reach $position',
    );
  }

  Future<void> waitForPanelAt(String kind, Offset position) => waitUntil(
    () => rt.panels.panelRect(kind)?.topLeft == position,
    '$kind to report $position (last: ${rt.panels.panelRect(kind)})',
  );

  testWidgets('panels open docked under the player and travel with it', (
    tester,
  ) async {
    await movePlayerTo(const Offset(200, 120));
    await rt.panels.toggle(PanelKind.equalizer);
    await rt.panels.toggle(PanelKind.playlist);
    expect(rt.panels.isOpen(PanelKind.equalizer), isTrue);
    expect(rt.panels.isOpen(PanelKind.playlist), isTrue);

    final player = playerRect();
    expect(player.size, const Size(Deck.width, Deck.playerHeight));
    expect(
      rt.panels.panelRect(PanelKind.equalizer),
      Rect.fromLTWH(200, player.bottom, Deck.width, Deck.equalizerHeight),
    );
    expect(
      rt.panels.panelRect(PanelKind.playlist),
      Rect.fromLTWH(
        200,
        player.bottom + Deck.equalizerHeight,
        Deck.width,
        Deck.playlistHeight,
      ),
    );
    // Give the panels time to style, place and show themselves.
    await Future<void>.delayed(const Duration(seconds: 2));

    await movePlayerTo(const Offset(260, 160));
    await waitForPanelAt(
      PanelKind.equalizer,
      const Offset(260, 160 + Deck.playerHeight),
    );
    await waitForPanelAt(
      PanelKind.playlist,
      const Offset(260, 160 + Deck.playerHeight + Deck.equalizerHeight),
    );
  });

  testWidgets(
    'a panel moved away undocks; moved back near, it snaps and docks',
    (tester) async {
      const away = Offset(760, 500);
      await rt.panels.debugMovePanel(PanelKind.playlist, away);
      await waitForPanelAt(PanelKind.playlist, away);
      await waitUntil(
        () => !rt.panels.isDocked(PanelKind.playlist),
        'the playlist to undock',
      );

      await movePlayerTo(const Offset(220, 140));
      await waitForPanelAt(
        PanelKind.equalizer,
        const Offset(220, 140 + Deck.playerHeight),
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(rt.panels.panelRect(PanelKind.playlist)!.topLeft, away);

      // Drop it 7 px right of and 9 px below its slot: inside the magnet range.
      final slot = Offset(220, 140 + Deck.playerHeight + Deck.equalizerHeight);
      await rt.panels.debugMovePanel(
        PanelKind.playlist,
        slot + const Offset(7, 9),
      );
      await waitForPanelAt(PanelKind.playlist, slot);
      await waitUntil(
        () => rt.panels.isDocked(PanelKind.playlist),
        'the playlist to dock again',
      );

      await movePlayerTo(const Offset(240, 150));
      await waitForPanelAt(PanelKind.playlist, slot + const Offset(20, 10));
    },
  );

  testWidgets('rolling the player up pulls the docked panels up with it', (
    tester,
  ) async {
    final eqBefore = rt.panels.panelRect(PanelKind.equalizer)!.topLeft;
    const delta = Deck.playerHeight - Deck.titleBarHeight;

    // The test binding clears the widget tree between tests, so put the
    // player's own UI back before tapping its title-bar button.
    await tester.pumpWidget(
      DeckApp(
        child: PlayerWindow(engine: rt.engine, panels: rt.panels),
      ),
    );

    await tester.tap(find.byIcon(Icons.remove));
    await waitUntil(
      () => wm.snapshot.value.bounds.size.height == Deck.titleBarHeight,
      'the player to shrink to its title bar',
    );
    await waitForPanelAt(
      PanelKind.equalizer,
      eqBefore - const Offset(0, delta),
    );

    await tester.tap(find.byIcon(Icons.remove));
    await waitUntil(
      () => wm.snapshot.value.bounds.size.height == Deck.playerHeight,
      'the player to open again',
    );
    await waitForPanelAt(PanelKind.equalizer, eqBefore);
  });

  testWidgets('panels show the player state and close on demand', (
    tester,
  ) async {
    await rt.panels.toggle(PanelKind.equalizer);
    await waitUntil(
      () => !rt.panels.isOpen(PanelKind.equalizer),
      'the equalizer to close',
    );
    await rt.panels.toggle(PanelKind.playlist);
    await waitUntil(
      () => !rt.panels.isOpen(PanelKind.playlist),
      'the playlist to close',
    );
    expect(await wm.windows.list(), [wm.windows.current]);
  });
}
