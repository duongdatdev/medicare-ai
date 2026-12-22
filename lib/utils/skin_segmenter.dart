import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_litert/flutter_litert.dart';

/// One interpreter per worker. Only model bytes cross isolate boundaries.
class SkinSegmenter {
  static const asset = 'assets/models/skin_int8.tflite';
  static Uint8List? _bytes;

  static Future<Uint8List?> load() async {
    if (kIsWeb) return null;
    try {
      return _bytes ??= Uint8List.sublistView(await rootBundle.load(asset));
    } catch (error) {
      debugPrint('Skin model unavailable: ${error.runtimeType}');
      return null;
    }
  }

  static SkinSegmenter? open(Uint8List? bytes) {
    if (bytes == null) return null;
    try {
      return SkinSegmenter(bytes);
    } catch (error) {
      debugPrint('LiteRT unavailable: ${error.runtimeType}');
      return null;
    }
  }

  static T scoped<T>(Uint8List? bytes, T Function(SkinSegmenter?) run) {
    final model = open(bytes);
    try {
      return run(model);
    } finally {
      model?.close();
    }
  }

  final Interpreter _interpreter;
  final _pixels = Uint8List(96 * 96 * 3);
  late final Tensor _input, _output;
  late final int _zero;
  bool _closed = false;

  SkinSegmenter(Uint8List bytes)
    : _interpreter = Interpreter.fromBuffer(bytes) {
    try {
      _input = _interpreter.getInputTensor(0);
      _output = _interpreter.getOutputTensor(0);
      _zero = _input.params.zeroPoint;
      if (!listEquals(_input.shape, [1, 96, 96, 3]) ||
          !listEquals(_output.shape, [1, 24, 24, 1]) ||
          _input.type != TensorType.int8 ||
          _output.type != TensorType.int8 ||
          (_input.params.scale - 2 / 255).abs() > 1e-6 ||
          _output.params.zeroPoint != -128 ||
          _output.params.scale != 1 / 256) {
        throw StateError('Unexpected skin model tensors');
      }
    } catch (_) {
      _interpreter.close();
      rethrow;
    }
  }

  /// Full-range luma and video-range BT.601 chroma, in upright guide order.
  /// Returns a 24×24 probability map in units of 1/256.
  Uint8List? predict(Uint8List luma, Uint16List uv) {
    if (_closed || uv.length != 96 * 96 || luma.length < uv.length) return null;
    int quantize(double channel) =>
        (channel - 127.5 + _zero).round().clamp(-128, 127) & 255;
    for (var i = 0; i < uv.length; i++) {
      final packed = uv[i];
      final j = i * 3;
      if (packed == 0) {
        _pixels[j] = _pixels[j + 1] = _pixels[j + 2] = _zero & 255;
        continue;
      }
      final y = luma[i];
      final u = (packed >> 8) - 128, v = (packed & 255) - 128;
      _pixels[j] = quantize(y + 1.596 * v);
      _pixels[j + 1] = quantize(y - .392 * u - .813 * v);
      _pixels[j + 2] = quantize(y + 2.017 * u);
    }
    try {
      _input.data = _pixels;
      _interpreter.invoke();
      final bytes = _output.data;
      final result = Uint8List(bytes.length);
      for (var i = 0; i < bytes.length; i++) {
        result[i] = bytes[i] ^ 128;
      }
      return result;
    } catch (error) {
      debugPrint('Skin inference unavailable: ${error.runtimeType}');
      close();
      return null;
    }
  }

  void close() {
    if (!_closed) _interpreter.close();
    _closed = true;
  }
}
