import 'dart:convert';
import 'dart:typed_data';

class BloomFilter {
  BloomFilter({
    int expectedItems = 50000,
    double falsePositiveRate = 0.01,
  }) : assert(expectedItems > 0),
       assert(falsePositiveRate > 0 && falsePositiveRate < 1),
       _bitCount = _calculateBitCount(expectedItems, falsePositiveRate),
       _hashCount = _calculateHashCount(expectedItems, falsePositiveRate),
       _bits = Uint8List((_calculateBitCount(expectedItems, falsePositiveRate) + 7) ~/ 8);

  final int _bitCount;
  final int _hashCount;
  final Uint8List _bits;

  void add(String value) {
    final (first, second) = _hashes(value);
    for (var index = 0; index < _hashCount; index++) {
      _setBit((first + index * second) % _bitCount);
    }
  }

  bool mightContain(String value) {
    final (first, second) = _hashes(value);
    for (var index = 0; index < _hashCount; index++) {
      if (!_hasBit((first + index * second) % _bitCount)) {
        return false;
      }
    }
    return true;
  }

  void _setBit(int index) {
    _bits[index >> 3] |= 1 << (index & 7);
  }

  bool _hasBit(int index) => (_bits[index >> 3] & (1 << (index & 7))) != 0;

  (int, int) _hashes(String value) {
    var first = 0x811c9dc5;
    var second = 0x9e3779b9;
    for (final byte in utf8.encode(value)) {
      first = ((first ^ byte) * 0x01000193) & 0xffffffff;
      second = ((second ^ byte) * 0x85ebca6b) & 0xffffffff;
    }
    second |= 1;
    return (first, second);
  }

  static int _calculateBitCount(int count, double rate) =>
      ((-count * _log(rate)) / (_log(2) * _log(2))).ceil();

  static int _calculateHashCount(int count, double rate) =>
      ((_calculateBitCount(count, rate) / count) * _log(2))
          .round()
          .clamp(1, 16)
          .toInt();

  static double _log(double value) {
    if (value == 1) return 0;
    var estimate = 0.0;
    var term = (value - 1) / (value + 1);
    final squared = term * term;
    for (var divisor = 1; divisor <= 39; divisor += 2) {
      estimate += term / divisor;
      term *= squared;
    }
    return estimate * 2;
  }
}
