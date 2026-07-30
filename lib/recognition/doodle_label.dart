/// Labels from [assets/recognition_model/labels.txt], in file order.
enum DoodleLabel {
  circle,
  square,
  triangle,
  star,
  lightning,
  fence,
  castle,
  bridge,
  stopSign,
  snowflake,
  sword,
  cannon,
  boomerang,
  anvil,
  campfire,
  dog,
  bee,
  spider,
  dragon,
  helicopter,
  bandage,
  diamond,
  tornado,
  line,
  zigzag;

  /// Exact string written in `labels.txt` / returned by the classifier.
  String get id => switch (this) {
    DoodleLabel.stopSign => 'stop sign',
    _ => name,
  };

  static DoodleLabel? tryParse(String raw) {
    for (final label in values) {
      if (label.id == raw) return label;
    }
    return null;
  }
}
