import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'skin_network.dart';

part 'tile_weights.g.dart';

/// Dominant connected skin region. Coordinates range from -1 to 1 in the
/// upright guide. This estimates skin extent, not the location of a lesion.
class SkinRegion {
  const SkinRegion(this.center, this.coverage, this.coreCoverage);

  final Offset center;
  final double coverage;
  final double coreCoverage;
}

/// Retains only the two chroma bytes per sample until luma is available.
/// Zero marks missing samples and the masked corners outside the guide.
class SkinTileGrid {
  static const size = 96;
  static const _side = 12;
  static const _tile = size ~/ _side;
  static const _length = _side * _side;
  final _uv = Uint16List(size * size);

  void add(int index, int cb, int cr) {
    _uv[index] = cb << 8 | cr;
  }

  /// Tile classes are computed independently, without a position prior.
  /// Require at least half a tile of valid pixels around the circular rim.
  SkinRegion? locate(Uint8List luma) {
    if (luma.length < size * size) return null;
    final mask = Uint8List(_length);
    var valid = 0;
    final input = Float64List(6);
    for (var cell = 0; cell < _length; cell++) {
      final start = (cell ~/ _side * size + cell % _side) * _tile;
      var n = 0, cb = 0, cr = 0, y = 0;
      var cb2 = 0, cr2 = 0, sum2 = 0, y2 = 0;
      for (var row = 0; row < _tile; row++) {
        final line = start + row * size;
        for (var i = line; i < line + _tile; i++) {
          final packed = _uv[i];
          if (packed == 0) continue;
          final u = (packed >> 8) - 128;
          final v = (packed & 255) - 128;
          final brightness = luma[i];
          n++;
          cb += u;
          cr += v;
          y += brightness;
          cb2 += u * u;
          cr2 += v * v;
          sum2 += (u + v) * (u + v);
          y2 += brightness * brightness;
        }
      }
      if (n < _tile * _tile ~/ 2) continue;
      valid++;
      double std(int sum, int squares) =>
          math.sqrt(n * squares - sum * sum) / n;
      input[0] = cb / n;
      input[1] = cr / n;
      input[2] = std(cb, cb2);
      input[3] = std(cr, cr2);
      input[4] = std(cb + cr, sum2);
      input[5] = std(y, y2);
      if (_network.score(input) >= _threshold) mask[cell] = 1;
    }
    return _dominant(mask, valid);
  }

  static const _network = SkinNetwork(
    _mean,
    _scale,
    _hidden,
    _bias,
    _output,
    _intercept,
  );

  static SkinRegion? _dominant(Uint8List mask, int valid) {
    final queue = Uint8List(_length);
    var largest = 0, second = 0;
    SkinRegion? result;
    for (var start = 0; start < _length; start++) {
      if (mask[start] == 0) continue;
      var tail = 0, sx = 0, sy = 0, core = 0;
      void enqueue(int i) {
        if (mask[i] == 0) return;
        mask[i] = 0;
        queue[tail++] = i;
      }

      enqueue(start);
      for (var head = 0; head < tail; head++) {
        final i = queue[head];
        final x = i % _side, y = i ~/ _side;
        sx += x;
        sy += y;
        if (x >= 4 && x < 8 && y >= 4 && y < 8) core++;
        if (x > 0) enqueue(i - 1);
        if (x + 1 < _side) enqueue(i + 1);
        if (y > 0) enqueue(i - _side);
        if (y + 1 < _side) enqueue(i + _side);
      }
      if (tail > largest) {
        second = largest;
        largest = tail;
        double normalized(int sum) => 2 * (sum / tail + .5) / _side - 1;
        result = SkinRegion(
          Offset(normalized(sx), normalized(sy)),
          tail / valid,
          core / 16,
        );
      } else {
        second = math.max(second, tail);
      }
    }
    // Isolated texture and competing subjects give unreliable directions.
    return largest >= 6 && largest >= 2 * second ? result : null;
  }
}
