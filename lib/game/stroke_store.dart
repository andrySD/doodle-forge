import 'package:flutter/material.dart';

/// Immutable snapshot of completed strokes plus the in-progress stroke.
@immutable
class StrokeSnapshot {
  const StrokeSnapshot({
    this.strokes = const [],
    this.currentStroke = const [],
  });

  final List<List<Offset>> strokes; 
  final List<Offset> currentStroke;

  static bool _isDrawable(List<Offset> stroke) => stroke.length >= 2;

  bool get hasStrokes =>
      strokes.any(_isDrawable) || _isDrawable(currentStroke);

  /// Strokes ready for recognition (includes the live stroke if any).
  List<List<Offset>> get allStrokes => [
        ...strokes,
        if (currentStroke.isNotEmpty) currentStroke,
      ].where(_isDrawable).toList();

  StrokeSnapshot copyWith({
    List<List<Offset>>? strokes,
    List<Offset>? currentStroke,
  }) {
    return StrokeSnapshot(
      strokes: strokes ?? this.strokes,
      currentStroke: currentStroke ?? this.currentStroke,
    );
  }
}

/// High-frequency stroke owner. UI listens via [ValueListenableBuilder].
class StrokeStore extends ValueNotifier<StrokeSnapshot> {
  StrokeStore() : super(const StrokeSnapshot());

  bool get hasStrokes => value.hasStrokes;

  List<List<Offset>> get allStrokes => value.allStrokes;

  void startStroke(Offset position) {
    value = StrokeSnapshot(
      strokes: value.strokes,
      currentStroke: [position],
    );
  }

  void extendStroke(Offset position) {
    value = value.copyWith(
      currentStroke: [...value.currentStroke, position],
    );
  }

  void endStroke() {
    if (value.currentStroke.length < 2) {
      value = value.copyWith(currentStroke: []);
      return;
    }
    value = StrokeSnapshot(
      strokes: [...value.strokes, value.currentStroke],
    );
  }

  void clear() {
    value = const StrokeSnapshot();
  }
}
