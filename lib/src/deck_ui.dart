import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:icefelix_window_manager/icefelix_window_manager.dart';

/// Shared look of the three windows: a dark brushed-metal hi-fi unit with a
/// phosphor display. Everything is drawn in Flutter; there are no bitmaps.
abstract final class Deck {
  static const double width = 400;
  static const double titleBarHeight = 22;
  static const double playerHeight = 164;
  static const double equalizerHeight = 164;
  static const double playlistHeight = 260;
  static const double playlistMinHeight = 120;
  static const double playlistMaxHeight = 720;

  static const Color chassis = Color(0xFF2B2F36);
  static const Color chassisLight = Color(0xFF4A505B);
  static const Color chassisDark = Color(0xFF15171B);
  static const Color display = Color(0xFF07130F);
  static const Color phosphor = Color(0xFF45F0B0);
  static const Color phosphorDim = Color(0xFF14503C);
  static const Color accent = Color(0xFFFFB347);
  static const Color label = Color(0xFFB9C0CC);

  static const TextStyle labelStyle = TextStyle(
    color: label,
    fontSize: 9,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
  );

  static TextStyle lcd(double size, {Color color = phosphor}) => TextStyle(
    color: color,
    fontSize: size,
    fontFamily: 'Menlo',
    fontWeight: FontWeight.w600,
    height: 1,
    shadows: [Shadow(color: color.withValues(alpha: 0.6), blurRadius: 6)],
  );
}

/// Raised or sunken bevelled box.
class Bevel extends StatelessWidget {
  const Bevel({
    super.key,
    required this.child,
    this.sunken = false,
    this.color = Deck.chassis,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final bool sunken;
  final Color color;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final light = sunken ? Deck.chassisDark : Deck.chassisLight;
    final dark = sunken ? Deck.chassisLight : Deck.chassisDark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        border: Border(
          top: BorderSide(color: light),
          left: BorderSide(color: light),
          bottom: BorderSide(color: dark),
          right: BorderSide(color: dark),
        ),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Window frame: title bar that drags the window, plus the panel body.
class DeckWindow extends StatelessWidget {
  const DeckWindow({
    super.key,
    required this.title,
    required this.child,
    this.onClose,
    this.onShade,
    this.showBody = true,
  });

  final String title;
  final Widget child;
  final VoidCallback? onClose;
  final VoidCallback? onShade;
  final bool showBody;

  @override
  Widget build(BuildContext context) {
    return Bevel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: Deck.titleBarHeight - 2,
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) => WindowManager.instance.startDrag(),
                    onDoubleTap: onShade,
                    child: _TitleStrip(title: title),
                  ),
                ),
                if (onShade != null)
                  _TitleButton(icon: Icons.remove, onTap: onShade!),
                if (onClose != null)
                  _TitleButton(icon: Icons.close, onTap: onClose!),
                const SizedBox(width: 3),
              ],
            ),
          ),
          if (showBody) Expanded(child: child),
        ],
      ),
    );
  }
}

class _TitleStrip extends StatelessWidget {
  const _TitleStrip({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          const Expanded(child: _Grip()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(title, style: Deck.labelStyle),
          ),
          const Expanded(child: _Grip()),
        ],
      ),
    );
  }
}

/// The ridged strip on a title bar that signals "drag here".
class _Grip extends StatelessWidget {
  const _Grip();

  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: 8, child: CustomPaint(painter: _GripPainter()));
}

class _GripPainter extends CustomPainter {
  const _GripPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final light = Paint()..color = Deck.chassisLight;
    final dark = Paint()..color = Deck.chassisDark;
    for (var y = 0.0; y + 2 <= size.height; y += 3) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), light);
      canvas.drawRect(Rect.fromLTWH(0, y + 1, size.width, 1), dark);
    }
  }

  @override
  bool shouldRepaint(_GripPainter oldDelegate) => false;
}

class _TitleButton extends StatelessWidget {
  const _TitleButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2),
    child: DeckButton(
      width: 16,
      height: 14,
      onTap: onTap,
      child: Icon(icon, size: 10, color: Deck.label),
    ),
  );
}

/// Bevelled push button; [active] lights it like a latched hi-fi key.
class DeckButton extends StatefulWidget {
  const DeckButton({
    super.key,
    required this.child,
    required this.onTap,
    this.width = 34,
    this.height = 22,
    this.active = false,
    this.tooltip,
  });

  final Widget child;
  final VoidCallback onTap;
  final double width;
  final double height;
  final bool active;
  final String? tooltip;

  @override
  State<DeckButton> createState() => _DeckButtonState();
}

class _DeckButtonState extends State<DeckButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final button = GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: Bevel(
          sunken: _pressed || widget.active,
          color: widget.active ? Deck.chassisDark : Deck.chassis,
          child: Center(child: widget.child),
        ),
      ),
    );
    final tooltip = widget.tooltip;
    if (tooltip == null) return button;
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: button,
    );
  }
}

/// Text key such as EQ / PL; lit while [active].
class DeckToggle extends StatelessWidget {
  const DeckToggle({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.tooltip,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) => DeckButton(
    width: 30,
    height: 16,
    active: active,
    onTap: onTap,
    tooltip: tooltip,
    child: Text(
      label,
      style: Deck.labelStyle.copyWith(
        color: active ? Deck.phosphor : Deck.label,
        letterSpacing: 0.5,
      ),
    ),
  );
}

/// Slim slider with a bevelled thumb, horizontal or vertical. [value] is 0..1.
class DeckSlider extends StatelessWidget {
  const DeckSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.vertical = false,
    this.fillColor = Deck.phosphor,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final bool vertical;
  final Color fillColor;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final length = vertical ? constraints.maxHeight : constraints.maxWidth;
        double toValue(Offset local) {
          final raw = vertical ? 1 - local.dy / length : local.dx / length;
          return raw.clamp(0.0, 1.0);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanDown: (d) => onChanged(toValue(d.localPosition)),
          onPanUpdate: (d) => onChanged(toValue(d.localPosition)),
          onPanEnd: (_) => onChangeEnd?.call(value),
          onTapUp: (d) => onChangeEnd?.call(toValue(d.localPosition)),
          child: CustomPaint(
            size: Size.infinite,
            painter: _SliderPainter(
              value: value.clamp(0.0, 1.0),
              vertical: vertical,
              fillColor: fillColor,
            ),
          ),
        );
      },
    );
  }
}

class _SliderPainter extends CustomPainter {
  const _SliderPainter({
    required this.value,
    required this.vertical,
    required this.fillColor,
  });

  final double value;
  final bool vertical;
  final Color fillColor;

  @override
  void paint(Canvas canvas, Size size) {
    const track = 4.0;
    const thumb = Size(10, 14);
    final Rect groove;
    final Rect fill;
    final Rect thumbRect;
    if (vertical) {
      final x = (size.width - track) / 2;
      final travel = size.height - thumb.width;
      final y = (1 - value) * travel;
      groove = Rect.fromLTWH(x, 0, track, size.height);
      fill = Rect.fromLTRB(x, y + thumb.width / 2, x + track, size.height);
      thumbRect = Rect.fromLTWH(
        (size.width - thumb.height) / 2,
        y,
        thumb.height,
        thumb.width,
      );
    } else {
      final y = (size.height - track) / 2;
      final travel = size.width - thumb.width;
      final x = value * travel;
      groove = Rect.fromLTWH(0, y, size.width, track);
      fill = Rect.fromLTRB(0, y, x + thumb.width / 2, y + track);
      thumbRect = Rect.fromLTWH(
        x,
        (size.height - thumb.height) / 2,
        thumb.width,
        thumb.height,
      );
    }
    canvas.drawRect(groove, Paint()..color = Deck.chassisDark);
    canvas.drawRect(fill, Paint()..color = fillColor.withValues(alpha: 0.75));
    canvas.drawRect(thumbRect, Paint()..color = Deck.chassisLight);
    canvas.drawRect(
      thumbRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Deck.chassisDark,
    );
    final centre = thumbRect.center;
    final notch = Paint()
      ..color = Deck.chassisDark
      ..strokeWidth = 1;
    if (vertical) {
      canvas.drawLine(
        Offset(thumbRect.left + 3, centre.dy),
        Offset(thumbRect.right - 3, centre.dy),
        notch,
      );
    } else {
      canvas.drawLine(
        Offset(centre.dx, thumbRect.top + 3),
        Offset(centre.dx, thumbRect.bottom - 3),
        notch,
      );
    }
  }

  @override
  bool shouldRepaint(_SliderPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.vertical != vertical ||
      oldDelegate.fillColor != fillColor;
}

/// Spectrum analyser bars with falling peak markers.
class SpectrumBars extends StatefulWidget {
  const SpectrumBars({super.key, required this.spectrum, this.bars = 18});

  final ValueNotifier<Float32List> spectrum;
  final int bars;

  @override
  State<SpectrumBars> createState() => _SpectrumBarsState();
}

class _SpectrumBarsState extends State<SpectrumBars> {
  late List<double> _levels = List<double>.filled(widget.bars, 0);
  late List<double> _peaks = List<double>.filled(widget.bars, 0);

  @override
  void initState() {
    super.initState();
    widget.spectrum.addListener(_onSpectrum);
  }

  @override
  void didUpdateWidget(SpectrumBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spectrum != widget.spectrum) {
      oldWidget.spectrum.removeListener(_onSpectrum);
      widget.spectrum.addListener(_onSpectrum);
    }
    if (oldWidget.bars != widget.bars) {
      _levels = List<double>.filled(widget.bars, 0);
      _peaks = List<double>.filled(widget.bars, 0);
    }
  }

  @override
  void dispose() {
    widget.spectrum.removeListener(_onSpectrum);
    super.dispose();
  }

  void _onSpectrum() {
    final fft = widget.spectrum.value;
    final next = barLevels(fft, widget.bars);
    setState(() {
      for (var i = 0; i < widget.bars; i++) {
        // Fast attack, slow release, so the bars read as a meter.
        _levels[i] = math.max(next[i], _levels[i] * 0.82);
        _peaks[i] = math.max(_levels[i], _peaks[i] - 0.015);
      }
    });
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _SpectrumPainter(
      levels: List<double>.of(_levels),
      peaks: List<double>.of(_peaks),
    ),
  );
}

/// Magnitude shown as an empty bar; see [barLevels].
const double _spectrumFloor = 0.5;

/// Groups FFT bins into [bars] levels (0..1) on a roughly logarithmic
/// frequency scale, so bass does not crowd into the first bar.
List<double> barLevels(Float32List fft, int bars) {
  final levels = List<double>.filled(bars, 0);
  if (fft.isEmpty) return levels;
  // Only the lower three quarters carry musical content at 44.1 kHz.
  final usable = math.max(bars, (fft.length * 0.75).floor());
  var previousEnd = 0;
  for (var i = 0; i < bars; i++) {
    // Each bar starts where the previous one ended: at the low end the
    // logarithmic scale is narrower than one bin, and without this several
    // bars would read the same bin.
    final start = math.min(
      math.max((math.pow(usable, i / bars) - 1).floor(), previousEnd),
      fft.length - 1,
    );
    final end = math.min(
      math.max((math.pow(usable, (i + 1) / bars) - 1).ceil(), start + 1),
      fft.length,
    );
    previousEnd = end;
    var peak = 0.0;
    for (var bin = start; bin < end; bin++) {
      peak = math.max(peak, fft[bin]);
    }
    // The magnitudes are logarithmic: 1.0 is full scale and 12 dB is about
    // 0.16, so the bottom half of the range is 36 dB down and below. Showing
    // only the top half keeps ordinary music in the middle of the bars
    // instead of pinned near the top.
    levels[i] = ((peak - _spectrumFloor) / (1 - _spectrumFloor)).clamp(
      0.0,
      1.0,
    );
  }
  return levels;
}

class _SpectrumPainter extends CustomPainter {
  const _SpectrumPainter({required this.levels, required this.peaks});

  final List<double> levels;
  final List<double> peaks;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 1.0;
    const segment = 3.0;
    final barWidth = (size.width - gap * (levels.length - 1)) / levels.length;
    final lit = Paint()..color = Deck.phosphor;
    final hot = Paint()..color = Deck.accent;
    final dim = Paint()..color = Deck.phosphorDim.withValues(alpha: 0.45);
    final segments = (size.height / segment).floor();

    for (var i = 0; i < levels.length; i++) {
      final x = i * (barWidth + gap);
      final litSegments = (levels[i] * segments).round();
      for (var s = 0; s < segments; s++) {
        final y = size.height - (s + 1) * segment;
        final paint = s >= litSegments
            ? dim
            : (s >= segments * 0.8 ? hot : lit);
        canvas.drawRect(Rect.fromLTWH(x, y, barWidth, segment - 1), paint);
      }
      final peakSegment = (peaks[i] * segments).round().clamp(0, segments - 1);
      if (peaks[i] > 0.02) {
        final y = size.height - (peakSegment + 1) * segment;
        canvas.drawRect(Rect.fromLTWH(x, y, barWidth, 1), hot);
      }
    }
  }

  @override
  bool shouldRepaint(_SpectrumPainter oldDelegate) => true;
}

/// Formats a duration as m:ss (or h:mm:ss past an hour).
String formatClock(Duration value) {
  final total = value.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) return '$hours:${minutes.toString().padLeft(2, '0')}:$ss';
  return '$minutes:$ss';
}
