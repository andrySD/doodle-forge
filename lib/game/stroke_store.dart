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

  bool get hasStrokes => strokes.isNotEmpty || currentStroke.isNotEmpty;

  /// Strokes ready for recognition (includes the live stroke if any).
  List<List<Offset>> get allStrokes => [
        ...strokes,
        if (currentStroke.isNotEmpty) currentStroke,
      ];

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
    if (value.currentStroke.isEmpty) return;
    value = StrokeSnapshot(
      strokes: [...value.strokes, value.currentStroke],
    );
  }

  void clear() {
    value = const StrokeSnapshot();
  }
}
