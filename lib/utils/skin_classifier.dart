import 'dart:math' as math;

part 'skin_weights.g.dart';

/// Small offline MLP trained on skin close-ups and everyday objects.
/// Used only for capture guidance. The score is not a clinical probability.
abstract final class SkinClassifier {
  static bool accepts({
    required double coverage,
    required double centralCoverage,
    required double frameContrast,
    required double cbStd,
    required double crStd,
    required double sumStd,
    required double lumaStd,
    required double innerEdge,
    required double outerEdge,
  }) {
    // A close-up may include clothing or hair near the rim. When the center
    // has consistent coverage, limit how much those edges sway the network.
    final centerWeight = ((centralCoverage - .8) / .2).clamp(0.0, 1.0);
    final excess = math.max(0.0, outerEdge - math.max(20.0, innerEdge));
    final input = [
      cbStd,
      crStd,
      sumStd,
      lumaStd,
      innerEdge,
      outerEdge - centerWeight * excess,
    ];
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
    // Leave ambiguous coverage neutral. Discount sparse patches and give
    // coherent close-ups a bounded bonus, fading with color and contrast.
    final support = (coverage + 2 * centralCoverage) / 3;
    final sparsePenalty = math.max(0.0, .7 - support) * 10;
    final colorConsistency = ((10 - math.max(cbStd, crStd)) / 2).clamp(
      0.0,
      1.0,
    );
    final contrastWeight = ((50 - frameContrast) / 15).clamp(0.0, 1.0);
    final bonus =
        math.max(0.0, support - .8) * 12 * colorConsistency * contrastWeight;
    return score + bonus - sparsePenalty >= _threshold;
  }
}
