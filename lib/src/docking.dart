import 'dart:ui';

/// Result of trying to snap a moved window against the windows it can dock to.
class SnapResult {
  const SnapResult({required this.position, required this.anchor});

  /// Where the moved window should be placed (top-left, global coordinates).
  final Offset position;

  /// Index of the anchor rectangle it snapped to.
  final int anchor;
}

/// Magnetic docking, in the style of classic multi-window media players.
///
/// [moved] snaps to an anchor when one of its edges comes within [threshold]
/// logical pixels of the anchor's matching edge and the two overlap (or
/// nearly overlap) on the other axis. It can dock under, above, left or right
/// of an anchor. While docked along one axis, the other axis also aligns to
/// the anchor's edges when they are within [threshold].
///
/// Returns null when [moved] is not close enough to any anchor.
SnapResult? snapToAnchors(
  Rect moved,
  List<Rect> anchors, {
  double threshold = 12,
}) {
  SnapResult? best;
  var bestDistance = double.infinity;

  for (var i = 0; i < anchors.length; i++) {
    final anchor = anchors[i];
    final overlapsHorizontally =
        moved.right > anchor.left - threshold &&
        moved.left < anchor.right + threshold;
    final overlapsVertically =
        moved.bottom > anchor.top - threshold &&
        moved.top < anchor.bottom + threshold;

    void consider(double distance, Offset position) {
      if (distance <= threshold && distance < bestDistance) {
        bestDistance = distance;
        best = SnapResult(position: position, anchor: i);
      }
    }

    if (overlapsHorizontally) {
      final x = _alignAxis(
        moved.left,
        moved.width,
        anchor.left,
        anchor.right,
        threshold,
      );
      // Dock under the anchor, then above it.
      consider((moved.top - anchor.bottom).abs(), Offset(x, anchor.bottom));
      consider(
        (moved.bottom - anchor.top).abs(),
        Offset(x, anchor.top - moved.height),
      );
    }
    if (overlapsVertically) {
      final y = _alignAxis(
        moved.top,
        moved.height,
        anchor.top,
        anchor.bottom,
        threshold,
      );
      // Dock to the right of the anchor, then to the left.
      consider((moved.left - anchor.right).abs(), Offset(anchor.right, y));
      consider(
        (moved.right - anchor.left).abs(),
        Offset(anchor.left - moved.width, y),
      );
    }
  }
  return best;
}

/// Aligns the start or end of a span to the anchor's start or end when close.
double _alignAxis(
  double start,
  double length,
  double anchorStart,
  double anchorEnd,
  double threshold,
) {
  if ((start - anchorStart).abs() <= threshold) return anchorStart;
  if ((start + length - anchorEnd).abs() <= threshold) {
    return anchorEnd - length;
  }
  return start;
}
