import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:felix_deck/src/skin/skin_widgets.dart';
import 'package:felix_deck/src/skin/wsz_skin.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _zip(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach(
    (name, bytes) => archive.addFile(ArchiveFile.bytes(name, bytes)),
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('WszSkin.decode rejects', () {
    Future<void> expectRejected(Uint8List bytes, String reason) => expectLater(
      WszSkin.decode(bytes),
      throwsA(
        isA<SkinException>().having(
          (e) => e.message,
          'message',
          contains(reason),
        ),
      ),
    );

    test('a file that is not a zip', () async {
      await expectRejected(Uint8List.fromList([1, 2, 3, 4]), 'not a valid');
    });

    test('an archive over the size limit', () async {
      await expectRejected(Uint8List(WszSkin.maxArchiveBytes + 1), 'too large');
    });

    test('a skin missing required bitmaps, naming them', () async {
      await expectRejected(
        _zip({
          'skin/MAIN.BMP': [0],
        }),
        'missing: titlebar, cbuttons',
      );
    });

    test('a single file over the per-file limit', () async {
      await expectRejected(
        _zip({'main.bmp': Uint8List(WszSkin.maxFileBytes + 1)}),
        'main.bmp is too large',
      );
    });
  });

  group('viscolor.txt', () {
    test('reads r,g,b lines and ignores comments after them', () {
      final colors = parseVisColors(
        '0,0,0, // background\n24,33,41 // grid\n239,49,16\n',
      );
      expect(colors[1], const Color(0xFF182129));
      expect(colors[2], const Color(0xFFEF3110));
      expect(colors, hasLength(24));
    });

    test('falls back to the default palette', () {
      expect(parseVisColors(null), defaultVisColors);
      expect(parseVisColors('garbage'), defaultVisColors);
    });
  });

  group('pledit.txt', () {
    test('reads the text colours, case-insensitively', () {
      final colors = parsePlaylistColors(
        '[Text]\r\nNormal=#00FFFF\r\ncurrent=#ffffff\r\nNormalBG=#000000\r\n'
        'SelectedBG=#123456\r\nFont=Arial\r\n',
      );
      expect(colors.normal, const Color(0xFF00FFFF));
      expect(colors.current, const Color(0xFFFFFFFF));
      expect(colors.selectedBackground, const Color(0xFF123456));
    });

    test('keeps defaults for missing keys', () {
      expect(parsePlaylistColors('[Text]').normal, const Color(0xFF00FF00));
    });
  });

  group('text.bmp font', () {
    test('maps letters, digits and punctuation to their cells', () {
      expect(SkinFont.cell('a'), (0, 0));
      expect(SkinFont.cell('Z'), (0, 25));
      expect(SkinFont.cell('0'), (1, 0));
      expect(SkinFont.cell(':'), (1, 12));
      expect(SkinFont.cell('-'), (1, 15));
      expect(SkinFont.cell('?'), (2, 3));
      expect(SkinFont.cell('<'), (1, 22));
    });

    test('unknown characters become a space', () {
      expect(SkinFont.cell('ș'), (0, 30));
    });
  });

  // Decodes a real classic skin when one is available locally. Skins are
  // not shipped with the repository; see the README.
  final sample = Platform.environment['FELIX_DECK_TEST_SKIN'] ?? '';
  testWidgets('decodes a real classic skin', (tester) async {
    final skin = await tester.runAsync(
      () => WszSkin.decode(File(sample).readAsBytesSync()),
    );
    expect(skin!.sheet('main')!.width, greaterThanOrEqualTo(275));
    expect(skin.sheet('cbuttons'), isNotNull);
    expect(skin.visColors, hasLength(24));
    skin.dispose();
  }, skip: sample.isEmpty || !File(sample).existsSync());
}
