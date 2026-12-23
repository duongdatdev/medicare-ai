import 'dart:math' as math;

/// Shared inference for the frame and tile networks exported by train.py.
class SkinNetwork {
  const SkinNetwork(
    this._mean,
    this._scale,
    this._hidden,
    this._bias,
    this._output,
    this._intercept,
  );
  final List<double> _mean, _scale, _bias, _output;
  final List<List<double>> _hidden;
  final double _intercept;

  /// Normalizes the caller's scratch buffer in place before inference.
  double score(List<double> input) {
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
    return score;
  }
}
