import 'dart:math' as math;

part 'skin_weights.g.dart';

/// Small offline MLP trained on skin close-ups and everyday objects.
/// Used only for capture guidance. The score is not a clinical probability.
abstract final class SkinClassifier {
  static bool accepts({
    required double cbStd,
    required double crStd,
    required double sumStd,
    required double lumaStd,
    required double innerEdge,
    required double outerEdge,
  }) {
    final input = [cbStd, crStd, sumStd, lumaStd, innerEdge, outerEdge];
    for (var i = 0; i < input.length; i++) {
      input[i] = ((input[i] - _mean[i]) / _scale[i]).clamp(-3.0, 3.0);
    }
    var score = _intercept;
    for (var j = 0; j < _hidden.length; j++) {
      var value = _bias[j];
      for (var i = 0; i < input.length; i++) {
        value += input[i] * _hidden[j][i];
      }
      // tanh, matching the training activation.
      score += _output[j] * (2 / (1 + math.exp(-2 * value)) - 1);
    }
    return score >= _threshold;
  }
}
