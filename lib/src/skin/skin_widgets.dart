import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'wsz_skin.dart';

/// A rectangle of a skin bitmap.
@immutable
class Sprite {
  const Sprite(this.sheet, this.x, this.y, this.width, this.height);

  final String sheet;
  final double x;
  final double y;
  final double width;
  final double height;

  Rect get source => Rect.fromLTWH(x, y, width, height);
  Size get size => Size(width, height);

  Sprite shift(double dx, double dy) =>
      Sprite(sheet, x + dx, y + dy, width, height);
}

/// Draws [sprite] at [at] (1x skin pixels). Pixel art: no smoothing.
void paintSprite(Canvas canvas, WszSkin skin, Sprite sprite, Offset at) {
  final image = skin.sheet(sprite.sheet);
  if (image == null) return;
  canvas.drawImageRect(
    image,
    sprite.source,
    at & sprite.size,
    Paint()..filterQuality = FilterQuality.none,
  );
}

/// Draws [sprite] repeated across [area], clipping the last copy.
void tileSprite(Canvas canvas, WszSkin skin, Sprite sprite, Rect area) {
  canvas.save();
  canvas.clipRect(area);
  for (var y = area.top; y < area.bottom; y += sprite.height) {
    for (var x = area.left; x < area.right; x += sprite.width) {
      paintSprite(canvas, skin, sprite, Offset(x, y));
    }
  }
  canvas.restore();
}

/// A widget showing one sprite at its natural (1x) size.
class SpriteView extends StatelessWidget {
  const SpriteView(this.skin, this.sprite, {super.key});

  final WszSkin skin;
  final Sprite sprite;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: sprite.size, painter: _SpritePainter(skin, sprite));
}

class _SpritePainter extends CustomPainter {
  _SpritePainter(this.skin, this.sprite);

  final WszSkin skin;
  final Sprite sprite;

  @override
  void paint(Canvas canvas, Size size) =>
      paintSprite(canvas, skin, sprite, Offset.zero);

  @override
  bool shouldRepaint(_SpritePainter old) =>
      old.skin != skin || old.sprite != sprite;
}

/// Lays out a skinned window at 1x and scales it to the real window, so all
/// positions and hit tests use the skin's own pixel coordinates.
class SkinCanvas extends StatelessWidget {
  const SkinCanvas({super.key, required this.size, required this.children});

  final Size size;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.fill,
    child: SizedBox.fromSize(
      size: size,
      child: Stack(clipBehavior: Clip.hardEdge, children: children),
    ),
  );
}

/// A sprite placed at [left], [top] in a [SkinCanvas].
Widget placed(double left, double top, Widget child) =>
    Positioned(left: left, top: top, child: child);

/// A push button drawn with [normal] and [pressed] sprites.
class SkinButton extends StatefulWidget {
  const SkinButton({
    super.key,
    required this.skin,
    required this.normal,
    required this.pressed,
    required this.onTap,
  });

  final WszSkin skin;
  final Sprite normal;
  final Sprite pressed;
  final VoidCallback onTap;

  @override
  State<SkinButton> createState() => _SkinButtonState();
}

class _SkinButtonState extends State<SkinButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (_) => setState(() => _down = true),
    onTapCancel: () => setState(() => _down = false),
    onTapUp: (_) => setState(() => _down = false),
    onTap: widget.onTap,
    child: SpriteView(widget.skin, _down ? widget.pressed : widget.normal),
  );
}

/// A horizontal slider whose thumb travels across [trackWidth]; [value] is
/// 0..1. The background is drawn by the caller.
class SkinHSlider extends StatelessWidget {
  const SkinHSlider({
    super.key,
    required this.skin,
    required this.trackWidth,
    required this.height,
    required this.thumb,
    required this.thumbPressed,
    required this.thumbTop,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.dragging = false,
  });

  final WszSkin skin;
  final double trackWidth;
  final double height;
  final Sprite thumb;
  final Sprite thumbPressed;
  final double thumbTop;
  final double value;
  final bool dragging;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  double _toValue(double dx) =>
      ((dx - thumb.width / 2) / (trackWidth - thumb.width)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onHorizontalDragDown: (d) => onChanged(_toValue(d.localPosition.dx)),
    onHorizontalDragUpdate: (d) => onChanged(_toValue(d.localPosition.dx)),
    onHorizontalDragEnd: (_) => onChangeEnd?.call(value),
    onTapUp: (d) => onChangeEnd?.call(_toValue(d.localPosition.dx)),
    child: SizedBox(
      width: trackWidth,
      height: height,
      child: Stack(
        children: [
          Positioned(
            left: value.clamp(0.0, 1.0) * (trackWidth - thumb.width),
            top: thumbTop,
            child: SpriteView(skin, dragging ? thumbPressed : thumb),
          ),
        ],
      ),
    ),
  );
}

/// The skin's 5x6 bitmap font (`text.bmp`).
abstract final class SkinFont {
  static const double charWidth = 5;
  static const double charHeight = 6;

  static const String _row0 = 'abcdefghijklmnopqrstuvwxyz"@';
  static const String _row1 = '0123456789….:()-\'!_+\\/[]^&%,=\$#';
  static const String _row2 = 'ÅÖÄ?*';

  /// Position of [char] in `text.bmp`, in characters. Unknown characters
  /// fall back to a space.
  static (int row, int column) cell(String char) {
    final lower = char.toLowerCase();
    var index = _row0.indexOf(lower);
    if (index >= 0) return (0, index);
    index = _row1.indexOf(lower);
    if (index >= 0) return (1, index);
    index = _row2.indexOf(char.toUpperCase());
    if (index >= 0) return (2, index);
    switch (char) {
      case '<' || '{':
        return (1, 22);
      case '>' || '}':
        return (1, 23);
    }
    return (0, 30);
  }

  /// Draws [text] starting at [at]; returns the width drawn.
  static double paint(Canvas canvas, WszSkin skin, String text, Offset at) {
    var x = at.dx;
    for (final rune in text.runes) {
      final (row, column) = cell(String.fromCharCode(rune));
      paintSprite(
        canvas,
        skin,
        Sprite(
          'text',
          column * charWidth,
          row * charHeight,
          charWidth,
          charHeight,
        ),
        Offset(x, at.dy),
      );
      x += charWidth;
    }
    return x - at.dx;
  }
}

/// A line of text in the skin font, clipped to [width].
class SkinText extends StatelessWidget {
  const SkinText(this.skin, this.text, {super.key, required this.width});

  final WszSkin skin;
  final String text;
  final double width;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(width, SkinFont.charHeight),
    painter: _TextPainter(skin, text, 0),
  );
}

/// The scrolling song title of the main window.
class SkinMarquee extends StatefulWidget {
  const SkinMarquee(this.skin, this.text, {super.key, required this.width});

  final WszSkin skin;
  final String text;
  final double width;

  @override
  State<SkinMarquee> createState() => _SkinMarqueeState();
}

class _SkinMarqueeState extends State<SkinMarquee>
    with SingleTickerProviderStateMixin {
  double _offset = 0;
  Duration _last = Duration.zero;
  late final Ticker _ticker = createTicker((elapsed) {
    // One skin pixel every 50 ms, like the classic marquee.
    if (elapsed - _last < const Duration(milliseconds: 50)) return;
    _last = elapsed;
    final full = _loopText.length * SkinFont.charWidth;
    if (_fits) return;
    setState(() => _offset = (_offset + 1) % full);
  });

  bool get _fits => widget.text.length * SkinFont.charWidth <= widget.width;
  String get _loopText => '${widget.text}  ***  ';

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void didUpdateWidget(SkinMarquee old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _offset = 0;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _fits ? widget.text : _loopText * 3;
    return ClipRect(
      child: CustomPaint(
        size: Size(widget.width, SkinFont.charHeight),
        painter: _TextPainter(widget.skin, text, _fits ? 0 : _offset),
      ),
    );
  }
}

class _TextPainter extends CustomPainter {
  _TextPainter(this.skin, this.text, this.offset);

  final WszSkin skin;
  final String text;
  final double offset;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    SkinFont.paint(canvas, skin, text, Offset(-offset, 0));
  }

  @override
  bool shouldRepaint(_TextPainter old) =>
      old.skin != skin || old.text != text || old.offset != offset;
}
