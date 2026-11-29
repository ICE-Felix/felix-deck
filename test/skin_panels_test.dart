// Drives every control of the skinned equalizer and playlist with a real
// classic skin. Set FELIX_DECK_TEST_SKIN to a .wsz file to run; skipped
// otherwise (no skin ships with the repository).
import 'dart:io';

import 'package:felix_deck/src/panel_windows.dart';
import 'package:felix_deck/src/protocol.dart';
import 'package:felix_deck/src/skin/skin_panels.dart';
import 'package:felix_deck/src/skin/wsz_skin.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icefelix_window_manager/icefelix_window_manager.dart';

final String _skinPath = Platform.environment['FELIX_DECK_TEST_SKIN'] ?? '';
final bool _noSkin = _skinPath.isEmpty || !File(_skinPath).existsSync();

DeckState _state({int tracks = 5, int current = 1}) => DeckState(
  titles: [for (var i = 0; i < tracks; i++) 'Track $i'],
  paths: [for (var i = 0; i < tracks; i++) '/music/$i.mp3'],
  durationsMs: [for (var i = 0; i < tracks; i++) 60000 * (i + 1)],
  currentIndex: current,
  isPlaying: true,
  eqGainsDb: List<double>.filled(10, 0),
);

void main() {
  late WszSkin skin;
  late List<(String, Map<String, Object?>)> sent;
  late List<String> calls;

  void expectSent(String type, Map<String, Object?> data) {
    expect(sent.last.$1, type);
    expect(sent.last.$2, equals(data));
  }

  Future<void> loadSkin(WidgetTester tester) async {
    skin = (await tester.runAsync(
      () => WszSkin.decode(File(_skinPath).readAsBytesSync()),
    ))!;
    addTearDown(skin.dispose);
    sent = [];
    calls = [];
  }

  /// Pumps [child] at 1x skin pixels, top-left at the origin.
  Future<void> pumpAt(WidgetTester tester, Size size, Widget child) async {
    await tester.binding.setSurfaceSize(const Size(800, 600));
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox.fromSize(size: size, child: child),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  // ------------------------------------------------------------- playlist

  group('skinned playlist', () {
    const size = Size(275, 174);
    final listTop = 20.0;

    Widget playlist(DeckState state, {bool shaded = false}) =>
        SkinPlaylistWindow(
          skin: skin,
          state: state,
          size: shaded ? const Size(275, 14) : size,
          shaded: shaded,
          onClose: () => calls.add('close'),
          onDrag: () => calls.add('drag'),
          actions: PlaylistActions(
            link: PanelLink(const WindowId(1)),
            send: (type, [data = const {}]) => sent.add((type, data)),
            toggleShade: () => calls.add('shade'),
            startResize: () => calls.add('resize'),
          ),
        );

    Offset row(int i) => Offset(60, listTop + i * 13 + 6);

    Future<void> openMenu(WidgetTester tester, double x) =>
        tester.tapAt(Offset(x + 11, size.height - 30 + 9));

    Future<void> tapItem(WidgetTester tester, double x, int index, int count) =>
        tester.tapAt(
          Offset(x + 11, size.height - 12 - count * 18 + index * 18 + 9),
        );

    testWidgets('click selects, Delete removes it', (tester) async {
      await loadSkin(tester);
      await pumpAt(tester, size, playlist(_state()));
      await tester.tapAt(row(2));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      expectSent(Msg.removeTracks, {
        'indices': [2],
      });
    }, skip: _noSkin);

    testWidgets('double-click plays the row', (tester) async {
      await loadSkin(tester);
      await pumpAt(tester, size, playlist(_state()));
      await tester.tapAt(row(3));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(row(3));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        sent.any((m) => m.$1 == Msg.selectTrack && m.$2['index'] == 3),
        isTrue,
      );
    }, skip: _noSkin);

    testWidgets('shift-click selects a range; REM > selected removes it', (
      tester,
    ) async {
      await loadSkin(tester);
      await pumpAt(tester, size, playlist(_state()));
      await tester.tapAt(row(1));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tapAt(row(3));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump(const Duration(milliseconds: 400));
      await openMenu(tester, 43);
      await tester.pump();
      await tapItem(tester, 43, 2, 4); // all, crop, selected, misc
      await tester.pump();
      expectSent(Msg.removeTracks, {
        'indices': [1, 2, 3],
      });
    }, skip: _noSkin);

    testWidgets('SEL > all then REM > crop keeps everything', (tester) async {
      await loadSkin(tester);
      await pumpAt(tester, size, playlist(_state()));
      await openMenu(tester, 72);
      await tester.pump();
      await tapItem(tester, 72, 2, 3); // invert, none, all
      await tester.pump();
      await openMenu(tester, 43);
      await tester.pump();
      await tapItem(tester, 43, 1, 4);
      await tester.pump();
      expectSent(Msg.cropTracks, {
        'indices': [0, 1, 2, 3, 4],
      });
    }, skip: _noSkin);

    testWidgets('SEL > invert selects the others', (tester) async {
      await loadSkin(tester);
      await pumpAt(tester, size, playlist(_state()));
      await tester.tapAt(row(0));
      await tester.pump(const Duration(milliseconds: 400));
      await openMenu(tester, 72);
      await tester.pump();
      await tapItem(tester, 72, 0, 3);
      await tester.pump();
      await openMenu(tester, 43);
      await tester.pump();
      await tapItem(tester, 43, 2, 4);
      await tester.pump();
      expectSent(Msg.removeTracks, {
        'indices': [1, 2, 3, 4],
      });
    }, skip: _noSkin);

    testWidgets('REM > all, REM > misc, MISC > sort, LIST > new', (
      tester,
    ) async {
      await loadSkin(tester);
      await pumpAt(tester, size, playlist(_state()));
      Future<void> pick(double x, int index, int count) async {
        await openMenu(tester, x);
        await tester.pump();
        await tapItem(tester, x, index, count);
        await tester.pump();
      }

      await pick(43, 0, 4);
      expect(sent.last.$1, Msg.clearTracks);
      await pick(43, 3, 4);
      expect(sent.last.$1, Msg.removeMissing);
      await pick(101, 0, 3);
      expect(sent.last.$1, Msg.sortTracks);
      await pick(size.width - 44, 0, 3);
      expect(sent.last.$1, Msg.clearTracks);
    }, skip: _noSkin);

    testWidgets('MISC > randomize reorders the same tracks', (tester) async {
      await loadSkin(tester);
      final state = _state(tracks: 20);
      await pumpAt(tester, size, playlist(state));
      await openMenu(tester, 101);
      await tester.pump();
      await tapItem(tester, 101, 2, 3);
      await tester.pump();
      final (type, data) = sent.last;
      expect(type, Msg.replaceTracks);
      final paths = (data['paths']! as List).cast<String>();
      expect(paths.toSet(), state.paths.toSet());
      expect(paths, isNot(state.paths));
    }, skip: _noSkin);

    testWidgets('the small transport buttons send their action', (
      tester,
    ) async {
      await loadSkin(tester);
      await pumpAt(tester, size, playlist(_state()));
      const actions = ['previous', 'play', 'pause', 'stop', 'next', 'eject'];
      for (var i = 0; i < actions.length; i++) {
        await tester.tapAt(
          Offset(size.width - 150 + 3 + i * 10 + 5, size.height - 38 + 22 + 5),
        );
        await tester.pump();
        expectSent(Msg.transport, {'action': actions[i]});
      }
    }, skip: _noSkin);

    testWidgets('shade, close, resize and drag', (tester) async {
      await loadSkin(tester);
      await pumpAt(tester, size, playlist(_state()));
      await tester.tapAt(Offset(size.width - 21 + 4, 3 + 4));
      await tester.tapAt(Offset(size.width - 11 + 4, 3 + 4));
      await tester.dragFrom(
        Offset(size.width - 10, size.height - 10),
        const Offset(0, 30),
      );
      await tester.dragFrom(const Offset(140, 10), const Offset(30, 0));
      expect(calls, containsAllInOrder(['shade', 'close', 'resize', 'drag']));
      await tester.pump(const Duration(seconds: 1));
    }, skip: _noSkin);

    testWidgets('rolled up: unshade and close', (tester) async {
      await loadSkin(tester);
      await pumpAt(
        tester,
        const Size(275, 14),
        playlist(_state(), shaded: true),
      );
      await tester.tapAt(const Offset(275 - 21 + 4, 3 + 4));
      await tester.tapAt(const Offset(275 - 11 + 4, 3 + 4));
      expect(calls, ['shade', 'close']);
    }, skip: _noSkin);
  });

  // ------------------------------------------------------------ equalizer

  group('skinned equalizer', () {
    late List<double>? lastGains;
    late bool? lastEnabled;
    late List<(String, double)> values;
    late List<bool> autos;

    Widget equalizer(DeckState state, {bool shaded = false}) =>
        SkinEqualizerWindow(
          skin: skin,
          state: state,
          shaded: shaded,
          onClose: () => calls.add('close'),
          onDrag: () => calls.add('drag'),
          actions: EqualizerActions(
            setEqualizer: ({required enabled, required gainsDb}) {
              lastEnabled = enabled;
              lastGains = gainsDb;
            },
            setPreamp: (db) => values.add(('preamp', db)),
            setAuto: autos.add,
            setVolume: (v) => values.add(('volume', v)),
            setBalance: (v) => values.add(('balance', v)),
            toggleShade: () => calls.add('shade'),
          ),
        );

    setUp(() {
      lastGains = null;
      lastEnabled = null;
      values = [];
      autos = [];
    });

    testWidgets('dragging a band to the top sets +12 dB on that band only', (
      tester,
    ) async {
      await loadSkin(tester);
      await pumpAt(tester, const Size(275, 116), equalizer(_state()));
      // Band 3 sits at x = 78 + 3 * 18, sliders from y = 38, 63 tall.
      await tester.dragFrom(
        const Offset(78 + 54 + 7, 38 + 31),
        const Offset(0, -60),
      );
      expect(lastGains![3], 12);
      expect(lastGains!.where((g) => g != 0), hasLength(1));
      await tester.pump(const Duration(seconds: 1));
    }, skip: _noSkin);

    testWidgets('double-clicking a band centres it', (tester) async {
      await loadSkin(tester);
      final state = DeckState(eqGainsDb: List<double>.filled(10, 9));
      await pumpAt(tester, const Size(275, 116), equalizer(state));
      await tester.tapAt(const Offset(78 + 7, 38 + 10));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(const Offset(78 + 7, 38 + 10));
      await tester.pump(const Duration(milliseconds: 400));
      expect(lastGains![0], closeTo(0, 0.01));
    }, skip: _noSkin);

    testWidgets('the preamp slider sets the preamp', (tester) async {
      await loadSkin(tester);
      await pumpAt(tester, const Size(275, 116), equalizer(_state()));
      await tester.dragFrom(const Offset(21 + 7, 38 + 31), const Offset(0, 60));
      expect(values.last.$1, 'preamp');
      expect(values.last.$2, -12);
      await tester.pump(const Duration(seconds: 1));
    }, skip: _noSkin);

    testWidgets('ON turns the equalizer off; AUTO turns auto on', (
      tester,
    ) async {
      await loadSkin(tester);
      await pumpAt(tester, const Size(275, 116), equalizer(_state()));
      await tester.tapAt(const Offset(14 + 13, 18 + 6));
      expect(lastEnabled, isFalse);
      await tester.tapAt(const Offset(40 + 16, 18 + 6));
      expect(autos, [true]);
    }, skip: _noSkin);

    testWidgets('PRESETS applies the chosen preset', (tester) async {
      await loadSkin(tester);
      await pumpAt(tester, const Size(275, 116), equalizer(_state()));
      await tester.tapAt(const Offset(217 + 22, 18 + 6));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rock'));
      await tester.pumpAndSettle();
      expect(lastGains, eqPresets['Rock']);
      expect(lastEnabled, isTrue);
    }, skip: _noSkin);

    testWidgets('close; shade when the skin can draw it', (tester) async {
      await loadSkin(tester);
      await pumpAt(tester, const Size(275, 116), equalizer(_state()));
      await tester.tapAt(const Offset(264 + 4, 3 + 4));
      await tester.tapAt(const Offset(254 + 4, 3 + 4));
      expect(calls.first, 'close');
      expect(calls.contains('shade'), skin.sheet('eq_ex') != null);
    }, skip: _noSkin);

    testWidgets('rolled up: volume, balance, unshade, close', (tester) async {
      await loadSkin(tester);
      if (skin.sheet('eq_ex') == null) return;
      await pumpAt(
        tester,
        const Size(275, 14),
        equalizer(_state(), shaded: true),
      );
      await tester.dragFrom(
        const Offset(61 + 50, 4 + 3),
        const Offset(-200, 0),
      );
      expect(values.where((v) => v.$1 == 'volume').last.$2, 0);
      await tester.tapAt(const Offset(164 + 20, 4 + 3));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(const Offset(164 + 20, 4 + 3));
      await tester.pump(const Duration(milliseconds: 400));
      expect(values.last, ('balance', 0.0));
      await tester.tapAt(const Offset(254 + 4, 3 + 4));
      await tester.tapAt(const Offset(264 + 4, 3 + 4));
      expect(calls, ['shade', 'close']);
    }, skip: _noSkin);
  });
}
