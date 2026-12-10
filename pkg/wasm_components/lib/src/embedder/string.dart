// ignore: import_internal_library
import 'dart:_wasm';

import 'utils.dart';

/// The value carried across the standalone SDK's string imports.
sealed class EmbedderString {
  const EmbedderString();

  int get length;
  bool get _isLatin1;
  WasmStringImplementation get flat;

  static EmbedderString fromExtern(WasmExternRef? ref) =>
      ref!.internalize().toObject() as EmbedderString;

  EmbedderString join(EmbedderString other) {
    if (length == 0) return other;
    if (other.length == 0) return this;
    final size = length + other.length;
    // Short strings fit in one small array and need no tree nodes.
    if (size <= 64) return flat.concat(other.flat);
    // dart.stringLength carries the code-unit count as an unsigned i32.
    if (size > 0xffffffff) throw RangeError('String is too long');
    return _JoinedString(this, other, size);
  }
}

/// Concatenating the next UTF-8 decoder chunk only links the operands. The
/// first consumer that needs code units materializes the final string once.
final class _JoinedString extends EmbedderString {
  @override
  final int length;
  @override
  final bool _isLatin1;
  EmbedderString _left;
  EmbedderString? _right;

  _JoinedString(this._left, EmbedderString right, this.length)
    : _right = right,
      _isLatin1 = _left._isLatin1 && right._isLatin1;

  @override
  WasmStringImplementation get flat {
    if (_right == null) return _left as WasmStringImplementation;
    final bytes = _isLatin1 ? WasmArray<WasmI8>(length) : null;
    final units = bytes == null ? WasmArray<WasmI16>(length) : null;

    // Visit the right side first and fill backwards. A long left-associated
    // series of appends takes constant traversal stack space.
    final pending = <EmbedderString>[this];
    var offset = length;
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (node is _JoinedString) {
        pending.add(node._left);
        if (node._right case final right?) pending.add(right);
      } else {
        final leaf = node as WasmStringImplementation;
        offset -= leaf.length;
        if (bytes != null) {
          bytes.copyTyped(
            offset,
            (leaf as Latin1String).codeUnits,
            0,
            leaf.length,
          );
        } else {
          leaf.writeIntoCharArray(units!, offset, 0, leaf.length);
        }
      }
    }
    final result = bytes != null
        ? Latin1String.unsafeWrap(bytes)
        : Utf16String.unsafeWrap(units!);
    _left = result;
    _right = null;
    return result;
  }
}

/// A flat string for operations on the backing code units.
sealed class WasmStringImplementation extends EmbedderString {
  const WasmStringImplementation._();

  @override
  bool get _isLatin1 => this is Latin1String;
  @override
  WasmStringImplementation get flat => this;

  int codeUnitAtUnchecked(int offset);
  void writeIntoCharArray(
    WasmArray<WasmI16> target,
    int targetStart,
    int start,
    int end,
  );

  WasmStringImplementation substring(WasmI32 start, WasmI32 end);
  WasmStringImplementation concat(WasmStringImplementation other) {
    return WasmStringImplementation._concatUtf16(this, other);
  }

  WasmStringImplementation repeat(int amount);

  WasmStringImplementation toUpper() {
    return _transformCase(_CaseMapping(true));
  }

  WasmStringImplementation toLower() {
    return _transformCase(_CaseMapping(false));
  }

  WasmStringImplementation _transformCase(_CaseMapping mapping);

  bool stringEquals(WasmStringImplementation other) {
    if (identical(this, other)) return true;

    final thisLength = length;
    final otherLength = other.length;

    if (thisLength != otherLength) return false;
    return compareTo(other) == const WasmI32(0);
  }

  WasmI32 compareTo(WasmStringImplementation other) {
    var aLength = length;
    var bLength = other.length;
    for (var i = 0; i < aLength && i < bLength; i++) {
      var charA = codeUnitAtUnchecked(i);
      var charB = other.codeUnitAtUnchecked(i);

      if (charA != charB) return WasmI32.fromInt(charA - charB);
    }

    // If one string is a prefix of the other, then the shorter string is
    // ordered before the longer string.
    return WasmI32.fromInt(aLength - bLength);
  }

  int indexOfString(WasmStringImplementation substring, int start) {
    // TODO: Explore more efficient string matching algorithms.
    final substringLength = substring.length;
    final limit = length - substringLength;

    for (var i = start; i <= limit; i++) {
      var match = true;
      for (var j = 0; j < substringLength; j++) {
        if (codeUnitAtUnchecked(i + j) != substring.codeUnitAtUnchecked(j)) {
          match = false;
          break;
        }
      }
      if (match) return i;
    }

    return -1;
  }

  int lastIndexOfString(WasmStringImplementation substring, int start) {
    final substringLength = substring.length;
    final limit = length - substringLength;
    if (limit < 0) return -1;
    if (start > limit) start = limit;

    for (var i = start; i >= 0; i--) {
      var match = true;
      for (var j = 0; j < substringLength; j++) {
        if (codeUnitAtUnchecked(i + j) != substring.codeUnitAtUnchecked(j)) {
          match = false;
          break;
        }
      }
      if (match) return i;
    }

    return -1;
  }

  /// Code units of this string written into [outArray] starting at
  /// [startIndex] (the `dart.stringToCodeUnits` import contract).
  void writeToCodeUnits(WasmArray<WasmI16> outArray, int startIndex) {
    for (var i = 0; i < length; i++) {
      outArray.write(startIndex + i, codeUnitAtUnchecked(i));
    }
  }

  /// Replaces every occurrence of [needle] with [replacement]
  /// (`dart.stringReplaceAllString`). The SDK only calls this with a
  /// non-empty [needle]; the empty-needle case is handled on its side.
  WasmStringImplementation replaceAllString(
    WasmStringImplementation needle,
    WasmStringImplementation replacement,
  ) {
    final needleLength = needle.length;
    assert(needleLength > 0);
    final replacementLength = replacement.length;
    final thisLength = length;

    // Count matches to size the result precisely.
    var matches = 0;
    for (var i = 0; i + needleLength <= thisLength;) {
      var match = true;
      for (var j = 0; j < needleLength; j++) {
        if (codeUnitAtUnchecked(i + j) != needle.codeUnitAtUnchecked(j)) {
          match = false;
          break;
        }
      }
      if (match) {
        matches++;
        i += needleLength;
      } else {
        i++;
      }
    }
    if (matches == 0) return this;

    final resultLength =
        thisLength - matches * (needleLength - replacementLength);
    if (this is Latin1String &&
        needle is Latin1String &&
        replacement is Latin1String) {
      final thisLatin = this as Latin1String;
      return Latin1String.unsafeWrap(
        _replaceAllInPlace(
          thisLatin.codeUnits,
          needle.codeUnits,
          replacement.codeUnits,
          matches,
          resultLength,
        ),
      );
    }
    final result = WasmArray<WasmI16>(resultLength);
    var offset = 0;
    for (var i = 0; i < thisLength;) {
      var match = i + needleLength <= thisLength;
      for (var j = 0; match && j < needleLength; j++) {
        if (codeUnitAtUnchecked(i + j) != needle.codeUnitAtUnchecked(j)) {
          match = false;
        }
      }
      if (match) {
        for (var j = 0; j < replacementLength; j++) {
          result.write(offset + j, replacement.codeUnitAtUnchecked(j));
        }
        offset += replacementLength;
        i += needleLength;
      } else {
        result.write(offset++, codeUnitAtUnchecked(i++));
      }
    }
    return Utf16String.unsafeWrap(result);
  }

  /// Latin-1 fast path for [replaceAllString]: single-byte copies.
  static WasmArray<WasmI8> _replaceAllInPlace(
    WasmArray<WasmI8> source,
    WasmArray<WasmI8> needle,
    WasmArray<WasmI8> replacement,
    int matches,
    int resultLength,
  ) {
    final needleLength = needle.length;
    final replacementLength = replacement.length;
    final thisLength = source.length;
    final result = WasmArray<WasmI8>(resultLength);
    var offset = 0;
    for (var i = 0; i < thisLength;) {
      var match = i + needleLength <= thisLength;
      for (var j = 0; match && j < needleLength; j++) {
        if (source.readUnsigned(i + j) != needle.readUnsigned(j)) {
          match = false;
        }
      }
      if (match) {
        for (var j = 0; j < replacementLength; j++) {
          result.write(offset + j, replacement.readUnsigned(j));
        }
        offset += replacementLength;
        i += needleLength;
      } else {
        result.write(offset++, source.readUnsigned(i++));
      }
    }
    return result;
  }

  static WasmStringImplementation fromExtern(WasmExternRef? ref) {
    return EmbedderString.fromExtern(ref).flat;
  }

  /// Copies the code units into a plain Dart string (used at API boundaries,
  /// e.g. regexp patterns handed to the parser).
  String toDartString() {
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      buffer.writeCharCode(codeUnitAtUnchecked(i));
    }
    return buffer.toString();
  }

  /// Wraps a plain Dart string as a UTF-16 string (the inverse of
  /// [toDartString]; used for values that cross the wasm boundary, e.g.
  /// regexp compile-error messages).
  static WasmStringImplementation fromDartString(String source) {
    final units = WasmArray<WasmI16>(source.length);
    for (var i = 0; i < source.length; i++) {
      units.write(i, source.codeUnitAt(i));
    }
    return Utf16String.unsafeWrap(units);
  }

  static WasmStringImplementation _concatUtf16(
    WasmStringImplementation a,
    WasmStringImplementation b,
  ) {
    final aLength = a.length;
    final bLength = b.length;
    final array = WasmArray<WasmI16>(aLength + bLength);

    a.writeIntoCharArray(array, 0, 0, aLength);
    b.writeIntoCharArray(array, aLength, 0, bLength);
    return Utf16String.unsafeWrap(array);
  }
}

final class Latin1String extends WasmStringImplementation {
  final WasmArray<WasmI8> codeUnits;

  @pragma('wasm:entry-point')
  const Latin1String.unsafeWrap(this.codeUnits) : super._();

  static const empty = Latin1String.unsafeWrap(WasmArray.literal([]));

  factory Latin1String.fromAsciiBytes(
    WasmArray<WasmI8> charCodes,
    WasmI32 start,
    WasmI32 length,
  ) {
    final dartStart = start.toIntUnsigned();
    final dartLength = length.toIntUnsigned();

    if (dartStart == 0 && dartLength == charCodes.length) {
      return Latin1String.unsafeWrap(charCodes.cloneTyped());
    }

    final copy = WasmArray<WasmI8>(dartLength);
    copy.copyTyped(0, charCodes, dartStart, dartLength);
    return Latin1String.unsafeWrap(copy);
  }

  @override
  int get length => codeUnits.length;

  @override
  void writeIntoCharArray(
    WasmArray<WasmI16> target,
    int targetStart,
    int start,
    int end,
  ) {
    for (var i = start; i < end; i++) {
      target.write(targetStart + i - start, codeUnitAtUnchecked(i));
    }
  }

  @override
  int codeUnitAtUnchecked(int offset) {
    return codeUnits.readUnsigned(offset);
  }

  @override
  WasmStringImplementation substring(WasmI32 start, WasmI32 end) {
    return Latin1String.fromAsciiBytes(codeUnits, start, end - start);
  }

  @override
  WasmStringImplementation concat(WasmStringImplementation other) {
    if (other is Latin1String) {
      final thisLength = length;
      final otherLength = other.length;
      final array = WasmArray<WasmI8>(thisLength + otherLength);

      array.copyTyped(0, codeUnits, 0, thisLength);
      array.copyTyped(thisLength, other.codeUnits, 0, otherLength);

      return Latin1String.unsafeWrap(array);
    } else {
      return WasmStringImplementation._concatUtf16(this, other);
    }
  }

  @override
  WasmStringImplementation repeat(int amount) {
    final sourceLength = codeUnits.length;
    final array = WasmArray<WasmI8>(sourceLength * amount);
    var offset = 0;
    for (var copy = 0; copy < amount; copy++) {
      array.copyTyped(offset, codeUnits, 0, sourceLength);
      offset += sourceLength;
    }

    return Latin1String.unsafeWrap(array);
  }

  @override
  WasmStringImplementation _transformCase(_CaseMapping mapping) {
    final length = this.length;
    final copy = WasmArray<WasmI8>(length);
    for (var i = 0; i < length; i++) {
      copy.write(i, mapping.processCharCode(codeUnitAtUnchecked(i)));
    }

    if (!mapping.hadChanges) return this;
    return Latin1String.unsafeWrap(copy);
  }
}

final class Utf16String extends WasmStringImplementation {
  final WasmArray<WasmI16> codeUnits;

  @pragma('wasm:entry-point')
  const Utf16String.unsafeWrap(this.codeUnits) : super._();

  factory Utf16String.fromCharCodes(
    WasmArray<WasmI16> charCodes,
    WasmI32 start,
    WasmI32 length,
  ) {
    final dartStart = start.toIntUnsigned();
    final dartLength = length.toIntUnsigned();

    if (dartStart == 0 && dartLength == charCodes.length) {
      return Utf16String.unsafeWrap(charCodes.cloneTyped());
    }

    final copy = WasmArray<WasmI16>(dartLength);
    copy.copyTyped(0, charCodes, dartStart, dartLength);
    return Utf16String.unsafeWrap(copy);
  }

  @override
  int get length => codeUnits.length;

  @override
  int codeUnitAtUnchecked(int offset) {
    return codeUnits.readUnsigned(offset);
  }

  @override
  void writeIntoCharArray(
    WasmArray<WasmI16> target,
    int targetStart,
    int start,
    int end,
  ) {
    target.copyTyped(targetStart, codeUnits, start, end - start);
  }

  @override
  WasmStringImplementation substring(WasmI32 start, WasmI32 end) {
    return Utf16String.fromCharCodes(codeUnits, start, end - start);
  }

  @override
  WasmStringImplementation repeat(int amount) {
    final sourceLength = codeUnits.length;
    final array = WasmArray<WasmI16>(sourceLength * amount);
    var offset = 0;
    for (var copy = 0; copy < amount; copy++) {
      writeIntoCharArray(array, offset, 0, sourceLength);
      offset += sourceLength;
    }

    return Utf16String.unsafeWrap(array);
  }

  @override
  WasmStringImplementation _transformCase(_CaseMapping mapping) {
    final length = this.length;
    final copy = WasmArray<WasmI16>(length);
    for (var i = 0; i < length; i++) {
      copy.write(i, mapping.processCharCode(codeUnitAtUnchecked(i)));
    }

    if (!mapping.hadChanges) return this;
    return Utf16String.unsafeWrap(copy);
  }
}

final class _CaseMapping {
  var hadChanges = false;
  final bool toUpper;

  new(this.toUpper);

  int processCharCode(int original) {
    if (toUpper) {
      if (original >= _a && original <= _z) {
        hadChanges = true;
        return original - 32;
      }
    } else {
      if (original >= _A && original <= _Z) {
        hadChanges = true;
        return original + 32;
      }
    }

    return original;
  }

  // ignore: constant_identifier_names
  static const _A = 0x41;
  // ignore: constant_identifier_names
  static const _Z = 0x5a;
  static const _a = 0x61;
  static const _z = 0x7a;
}
