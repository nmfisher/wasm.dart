// Exercise String.operator + directly, including right-associated joins.
// ignore_for_file: prefer_interpolation_to_compose_strings

import 'dart:convert';
import 'dart:typed_data';

import 'package:test_runner/test_runner.dart';

void main() {
  defineTests(const [_decodeCatalogSizedInput, _sharedStrings, _deepChains]);
}

void _decodeCatalogSizedInput(BaseResultCollector collector) {
  const size = 5_214_802;
  final bytes = Uint8List(size)..fillRange(0, size, 0x61);
  final decoded = utf8.decode(bytes);
  collector
    ..recordInt(e: decoded.length)
    ..recordBool(e: decoded == 'a' * size);

  // A four-byte character straddles the SDK decoder's 1 KiB boundary.
  final mixed = 'a' * 1023 + '😀' + 'é' * 4096;
  collector.recordBool(e: utf8.decode(utf8.encode(mixed)) == mixed);
}

void _sharedStrings(BaseResultCollector collector) {
  final prefix = ('é' * 100) + ('b' * 100);
  final left = prefix + '😀';
  final right = prefix + '界';
  final both = left + right;
  final buffer = StringBuffer()..write(both);
  collector
    ..recordString(e: both.substring(left.length - 3, left.length + 2))
    ..recordBool(e: left == prefix + '😀')
    ..recordBool(e: buffer.toString() == both)
    ..recordInt(e: right.codeUnitAt(right.length - 1))
    ..recordBool(e: (prefix + '') == ('' + prefix));
}

void _deepChains(BaseResultCollector collector) {
  var left = '';
  var right = '';
  for (var i = 0; i < 20000; i++) {
    left += 'x';
    right = 'y' + right;
  }
  collector
    ..recordBool(e: left == 'x' * 20000)
    ..recordBool(e: right == 'y' * 20000);
}
