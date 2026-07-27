import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

/// One ranked class from [QuickDrawClassifier.predict].
class Prediction {
  const Prediction({required this.label, required this.confidence});

  final String label;

  /// Softmax probability in `[0, 1]`.
  final double confidence;
}

/// Runs the Quick Draw TFLite model: 64×64 grayscale → class probabilities.
///
/// Input float layout: white=`0.0`, black=`1.0` (same as Quick Draw `.npy`).
class QuickDrawClassifier {
  Interpreter? _interpreter;
  List<String> _labels = [];

  bool get isLoaded => _interpreter != null;

  int get _numClasses => _labels.length;

  /// Loads `labels.txt` + `quickdraw_model.tflite` and checks class count match.
  Future<void> load() async {
    dispose();

    final labelsData = await rootBundle.loadString(
      'assets/recognition_model/labels.txt',
    );
    final labels = labelsData.trim().split('\n');
    if (labels.isEmpty) {
      throw StateError('labels.txt is empty');
    }

    final interpreter = await Interpreter.fromAsset(
      'assets/recognition_model/quickdraw_model.tflite',
    );

    final inputShape = interpreter.getInputTensor(0).shape;
    if (!listEquals(inputShape, [1, 64, 64, 1])) {
      interpreter.close();
      throw StateError('Unexpected input shape: $inputShape');
    }

    final outputShape = interpreter.getOutputTensor(0).shape;
    final modelClasses = outputShape.last;
    if (modelClasses != labels.length) {
      interpreter.close();
      throw StateError(
        'Model outputs $modelClasses classes but labels.txt has ${labels.length} entries',
      );
    }

    _labels = labels;
    _interpreter = interpreter;
  }

  /// Infers on a flat `64*64` float buffer; returns the top-[topK] labels.
  List<Prediction> predict(Float32List pixels, {int topK = 3}) {
    final interpreter = _interpreter;
    if (interpreter == null) {
      throw StateError('Classifier not loaded');
    }

    // NHWC batch: [1, 64, 64, 1]
    final input = pixels.reshape([1, 64, 64, 1]);
    final output = List.filled(_numClasses, 0.0).reshape([1, _numClasses]);

    interpreter.run(input, output);

    final probs = List<double>.from(output[0] as List);
    final indexed = probs.asMap().entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return indexed
        .take(topK)
        .map(
          (entry) => Prediction(
            label: _labels[entry.key],
            confidence: entry.value,
          ),
        )
        .toList();
  }

  /// Releases the native interpreter. Safe to call more than once.
  void dispose() {
    _interpreter?.close();
    _interpreter = null;
    _labels = [];
  }
}
