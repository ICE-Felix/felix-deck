// The player and its panels drawn from a classic skin, with real windows.
//
//     flutter drive --driver=test_driver/integration_test.dart \
//       --target=integration_test/skin_test.dart -d macos
//
// Needs a classic skin at `demo/skin_under_test.wsz` in the app's sandbox
// container; skipped otherwise. The user's saved skin is restored afterwards.

import 'dart:io';

import 'package:felix_deck/src/deck_layout.dart';
import 'package:felix_deck/src/panel_windows.dart';
import 'package:felix_deck/src/player_window.dart';
import 'package:felix_deck/src/protocol.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icefelix_window_manager/icefelix_window_manager.dart';
import 'package:integration_test/integration_test.dart';

@pragma('vm:entry-point')
void equalizerMain() => runEqualizerWindow();

@pragma('vm:entry-point')
void playlistMain() => runPlaylistWindow();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final home = Platform.environment['HOME'];
  final skinFile = File('$home/demo/skin_under_test.wsz');
  final music = File('$home/demo/real_mix.mp3');
  final wm = WindowManager.instance;
  final layout = DeckLayout.skinned;

  Future<void> waitUntil(bool Function() condition, String what) async {
    final deadline = DateTime.now().add(const Duration(seconds: 6));
    while (DateTime.now().isBefore(deadline)) {
      if (condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    fail('Timed out waiting for: $what');
  }

  testWidgets(
    'skinned windows: sizes, docking, clock, transport and panel buttons',
    (tester) async {
      final saved = ThemeStore.read();
      addTearDown(() {
        if (saved == null) {
          ThemeStore.clear();
        } else {
          ThemeStore.save(saved);
        }
      });
      ThemeStore.save(skinFile.readAsBytesSync());

      final rt = await runPlayerWindow();
      expect(rt.panels.skinned, isTrue);
      expect(
        wm.snapshot.value.bounds.size,
        Size(layout.width, layout.playerHeight),
      );
      // The marquee animates forever, so pump frames instead of settling.
      await tester.pump(const Duration(milliseconds: 200));

      // Clock: tap cycles to the remaining time, shown with a minus.
      rt.engine.addTracks([music.path]);
      await rt.engine.playIndex(0);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('skin-clock')), findsOneWidget);
      await tester.tap(find.byKey(const Key('skin-clock')));
      await tester.pump();

      // EQ and PL buttons open the panels, stacked under the player at the
      // skin's sizes. They sit at (219,58) and (242,58) in skin pixels.
      final origin = tester.getTopLeft(find.byType(PlayerWindow));
      Offset at(double x, double y) =>
          origin + Offset(x, y) * DeckLayout.skinScale;
      await tester.tapAt(at(219 + 11, 58 + 6));
      await waitUntil(
        () => rt.panels.isOpen(PanelKind.equalizer),
        'the equalizer to open',
      );
      await tester.tapAt(at(242 + 11, 58 + 6));
      await waitUntil(
        () => rt.panels.isOpen(PanelKind.playlist),
        'the playlist to open',
      );
      final player = wm.snapshot.value.bounds;
      final top = player.position!.dy + player.size.height;
      expect(
        rt.panels.panelRect(PanelKind.equalizer),
        Rect.fromLTWH(
          player.position!.dx,
          top,
          layout.width,
          layout.equalizerHeight,
        ),
      );
      expect(
        rt.panels.panelRect(PanelKind.playlist)!.top,
        top + layout.equalizerHeight,
      );
      expect(
        rt.panels.panelRect(PanelKind.playlist)!.height,
        layout.playlistHeight,
      );

      // Stop (85,88) and play (39,88).
      await tester.tapAt(at(85 + 11, 88 + 9));
      await waitUntil(() => !rt.engine.isPlaying, 'playback to stop');
      await tester.tapAt(at(39 + 11, 88 + 9));
      await waitUntil(() => rt.engine.isPlaying, 'playback to start');

      // Shuffle (164,89) and repeat (210,89) toggle.
      await tester.tapAt(at(164 + 20, 89 + 7));
      await tester.tapAt(at(210 + 14, 89 + 7));
      await tester.pump();
      expect(rt.engine.shuffle, isTrue);
      expect(rt.engine.repeat, isTrue);

      // Volume: drag the slider (107,57, 68 wide) to its left end.
      await tester.dragFrom(at(107 + 40, 57 + 6), const Offset(-200, 0));
      await tester.pump();
      expect(rt.engine.volume, lessThan(0.1));

      // Balance (177,57, 38 wide): drag right, double-click to centre.
      await tester.dragFrom(at(177 + 19, 57 + 6), const Offset(200, 0));
      await tester.pump();
      expect(rt.engine.balance, 1);

      // Mono/stereo and kHz come from the file header (48 kHz stereo MP3).
      expect(rt.engine.currentInfo!.isStereo, isTrue);
      expect(rt.engine.currentInfo!.sampleRate, 48000);

      // Clutter bar: A (always on top) toggles, V and a click on the
      // visualizer cycle its mode without errors.
      // The native snapshot arrives asynchronously, so wait for it.
      await tester.tapAt(at(10 + 4, 33 + 3));
      await waitUntil(
        () => wm.snapshot.value.alwaysOnTop,
        'always on top to turn on',
      );
      await tester.tapAt(at(10 + 4, 33 + 3));
      await waitUntil(
        () => !wm.snapshot.value.alwaysOnTop,
        'always on top to turn off',
      );
      await tester.tapAt(at(10 + 4, 55 + 3));
      await tester.tapAt(at(24 + 30, 43 + 8));
      await tester.pump(const Duration(milliseconds: 200));

      // D halves the size of every window and keeps them docked.
      await tester.tapAt(at(10 + 4, 47 + 4));
      await waitUntil(
        () => wm.snapshot.value.bounds.size == const Size(275, 116),
        'the player to switch to its natural size',
      );
      await waitUntil(
        () =>
            rt.panels.panelRect(PanelKind.equalizer)!.size ==
            const Size(275, 116),
        'the equalizer to follow',
      );
      final small = wm.snapshot.value.bounds;
      expect(
        rt.panels.panelRect(PanelKind.equalizer)!.top,
        small.position!.dy + 116,
      );
      final originSmall = tester.getTopLeft(find.byType(PlayerWindow));
      await tester.tapAt(originSmall + const Offset(10 + 4, 47 + 4));
      await waitUntil(
        () =>
            wm.snapshot.value.bounds.size ==
            Size(layout.width, layout.playerHeight),
        'the player to switch back to double size',
      );

      // Roll up: the panels follow the player's new bottom edge.
      await tester.tapAt(at(254 + 4, 3 + 4));
      await waitUntil(
        () => wm.snapshot.value.bounds.size.height == layout.shadeHeight,
        'the player to roll up',
      );
      await waitUntil(
        () =>
            rt.panels.panelRect(PanelKind.equalizer)!.top ==
            player.position!.dy + layout.shadeHeight,
        'the equalizer to follow',
      );

      // Rolled up: the small stop and play buttons work.
      await tester.pump(const Duration(milliseconds: 300));
      final originShaded = tester.getTopLeft(find.byType(PlayerWindow));
      Offset shadeAt(double x, double y) =>
          originShaded + Offset(x, y) * DeckLayout.skinScale;
      await tester.tapAt(shadeAt(195 + 4, 2 + 5));
      await waitUntil(() => !rt.engine.isPlaying, 'playback to stop');
      await tester.tapAt(shadeAt(176 + 5, 2 + 5));
      await waitUntil(() => rt.engine.isPlaying, 'playback to start');

      await rt.engine.stop();
    },
    skip: !skinFile.existsSync() || !music.existsSync(),
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
