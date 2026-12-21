import 'dart:convert';
import 'dart:typed_data';

import 'package:buffer/buffer.dart';
import 'package:convert/convert.dart' show hex;

import 'package:crypto_wallet_util/src/utils/utils.dart';

/// A caller can stop signing and ask the originating app to supply a complete array.
class AbiArrayLengthError extends ArgumentError {
  final int expected;
  final int actual;

  AbiArrayLengthError(String type, this.expected, this.actual)
      : super('Expected $expected items for $type, received $actual. Return to the original app to correct the request.');
}

/// Function for encode eth function, support [rawEncode], [encodeSingle].
class AbiUtil {
  static Uint8List rawEncode(List<String> types, values) {
    if (types.length != values.length) {
      throw ArgumentError('Number of types does not match the number of values');
    }
    var output = BytesBuffer();
    var data = BytesBuffer();

    var headLength = 0;

    for (var type in types) {
      if (isArray(type)) {
        var size = parseTypeArray(type);

        if (size != null && size is int) {
          headLength += 32 * size;
        } else {
          headLength += 32;
        }
      } else {
        headLength += 32;
      }
    }

    for (var i = 0; i < types.length; i++) {
      var type = elementaryName(types[i]);
      var value = values[i];
      var cur = encodeSingle(type, value);

      // Use the head/tail method for storing dynamic data
      if (isDynamic(type)) {
        output.add(encodeSingle('uint256', headLength));
        data.add(cur);
        headLength += cur.length;
      } else {
        output.add(cur);
      }
    }

    output.add(data.toBytes());
    return output.toBytes();
  }

  static void validateArray(String type, dynamic value) {
    if (value is! List) throw ArgumentError('Expected an array for $type');
    final size = parseTypeArray(type);
    if (size is int && value.length != size) {
      throw AbiArrayLengthError(type, size, value.length);
    }
  }

  static Uint8List encodeSingle(String type, dynamic arg) {
    var size;

    if (type == 'address') return encodeSingle('uint160', parseNumber(arg));
    if (type == 'string') return encodeSingle('bytes', utf8.encode(arg));

    if (type == 'bool') {
      int? val;
      if (arg is int) {
        val = arg == 0 ? 0 : 1;
      } else if (arg is bool) {
        val = arg ? 1 : 0;
      } else if (arg is String) {
        val = arg.isEmpty ? 0 : 1;
      }
      return encodeSingle('uint8', val);
    }

    if (isArray(type)) {
      validateArray(type, arg);
      size = parseTypeArray(type);

      final ret = BytesBuffer();
      type = type.substring(0, type.lastIndexOf('['));

      if (size == 'dynamic') {
        var length = encodeSingle('uint256', arg.length);
        ret.add(length);
      }
      for (final v in arg as List) {
        ret.add(encodeSingle(type, v));
      }
      return ret.toBytes();
    } else if (type == 'bytes') {
      arg = dynamicToUint8List(arg);

      var ret = BytesBuffer();
      ret.add(encodeSingle('uint256', arg.length));
      ret.add(arg);

      final remainArgLength = (arg as Uint8List).length % 32;
      if (remainArgLength != 0) {
        ret.add(zeros(32 - remainArgLength));
      }

      return ret.toBytes();
    } else if (type.startsWith('bytes')) {
      size = parseTypeN(type);
      if (size < 1 || size > 32)
        throw ArgumentError('Invalid bytes<N> width: $size');

      return setLengthRight(dynamicToUint8List(arg), 32);
    } else if (type.startsWith('uint')) {
      size = parseTypeN(type);
      if ((size % 8 > 0) || (size < 8) || (size > 256))
        throw ArgumentError('Invalid uint<N> width: $size');

      var num = parseNumber(arg);

      if (num.bitLength > size)
        throw ArgumentError(
            'Supplied uint exceeds width: $size vs ${num.bitLength}');
      if (num < BigInt.zero) throw ArgumentError('Supplied uint is negative');

      return encodeBigIntBe(num, length: 32);
    } else if (type.startsWith('int')) {
      size = parseTypeN(type);
      if ((size % 8 != 0) || (size < 8) || (size > 256)) {
        throw ArgumentError('Invalid int<N> width: $size');
      }

      var num = parseNumber(arg);
      if (num.bitLength > size)
        throw ArgumentError(
            'Supplied int exceeds width: $size vs ${num.bitLength}');

      return encodeBigIntBe(num.toUnsigned(256), length: 32);
    } else if (type.startsWith('ufixed')) {
      size = parseTypeNxM(type);

      var num = parseNumber(arg);
      if (num < BigInt.zero) throw ArgumentError('Supplied ufixed is negative');

      return encodeSingle('uint256', num * BigInt.two.pow(size[1]));
    } else if (type.startsWith('fixed')) {
      size = parseTypeNxM(type);

      return encodeSingle('int256', parseNumber(arg) * BigInt.two.pow(size[1]));
    }

    throw ArgumentError('Unsupported or invalid type: $type');
  }

  static Uint8List soliditySHA3(List<String> types, values) {
    return getKeccakDigest(solidityPack(types, values));
  }

  static Uint8List solidityPack(List<String> types, values) {
    if (types.length != values.length) {
      throw ArgumentError('Number of types are not matching the values');
    }
    var ret = BytesBuffer();
    for (var i = 0; i < types.length; i++) {
      var type = elementaryName(types[i]);
      var value = values[i];
      ret.add(solidityHexValue(type, value, null));
    }
    return ret.toBytes();
  }

  // V1 packed arrays use a full word per static element. Validate the declared
  // type before encodeSingle can coerce the value or pad it to 32 bytes.
  static Uint8List _encodePackedArrayElement(String type, dynamic value) {
    if (isArray(type) || type == 'bytes' || type == 'string') {
      return solidityHexValue(type, value, 256);
    }
    if (type == 'bool' && value is! bool) {
      throw ArgumentError('Expected a boolean array element');
    }
    if (type.startsWith('bytes')) {
      final width = parseTypeN(type);
      final valid = value is String
          ? isHexString(complete0xHex(value), length: width)
          : value is List<int> && value.length == width && value.every((byte) => byte >= 0 && byte <= 255);
      if (type != 'bytes$width' || !valid) {
        throw ArgumentError('Expected exactly $width bytes for $type array element');
      }
    }
    if (type.startsWith('int')) {
      final number = parseNumber(value);
      if (number.bitLength >= parseTypeN(type)) {
        throw ArgumentError('Signed array element exceeds $type range');
      }
      return encodeSingle(type, number);
    }
    return encodeSingle(type, value);
  }

  static Uint8List solidityHexValue(String type, value, bitsize) {
    // pass in bitsize = null if use default bitsize
    var size, num;
    if (isArray(type)) {
      validateArray(type, value);
      final subType = type.substring(0, type.lastIndexOf('['));
      final ret = BytesBuffer();
      for (final v in value as List) {
        ret.add(_encodePackedArrayElement(subType, v));
      }
      return ret.toBytes();
    } else if (type == 'bytes') {
      return value;
    } else if (type == 'string') {
      return Uint8List.fromList(utf8.encode(value));
    } else if (type == 'bool') {
      bitsize = bitsize != null ? 256 : 8;
      var padding = List.generate((bitsize) / 4, (index) => '').join('0');
      return Uint8List.fromList(
          hex.decode(value ? '${padding}1' : '${padding}0'));
    } else if (type == 'address') {
      var bytesize = 20;
      if (bitsize != null) bytesize = bitsize ~/ 8;

      return setLengthLeft(value, bytesize);
    } else if (type.startsWith('bytes')) {
      size = parseTypeN(type);
      if (size < 1 || size > 32)
        throw ArgumentError('Invalid bytes<N> width: $size');

      return setLengthRight(value, size);
    } else if (type.startsWith('uint')) {
      size = parseTypeN(type);
      if ((size % 8 != 0) || (size < 8) || (size > 256)) {
        throw ArgumentError('Invalid uint<N> width: $size');
      }

      num = parseNumber(value);
      if (num.bitLength > size)
        throw ArgumentError(
            'Supplied uint exceeds width: $size vs + $num.bitLength');

      bitsize = bitsize != null ? 256 : size;
      return encodeBigIntBe(num, length: bitsize ~/ 8);
    } else if (type.startsWith('int')) {
      size = parseTypeN(type);
      if ((size % 8 != 0) || (size < 8) || (size > 256)) {
        throw ArgumentError('Invalid int<N> width: $size');
      }

      num = parseNumber(value);
      if (num.bitLength > size)
        throw ArgumentError(
            'Supplied int exceeds width: $size vs + $num.bitLength');

      bitsize = bitsize != null ? 256 : size;
      return encodeBigIntBe(num.toUnsigned(size), length: bitsize ~/ 8);
    } else {
      throw ArgumentError('Unsupported or invalid type: $type');
    }
  }

  static String elementaryName(String name) {
    if (name.startsWith('int[')) return 'int256${name.substring(3)}';
    if (name == 'int') return 'int256';
    if (name.startsWith('uint[')) return 'uint256${name.substring(4)}';
    if (name == 'uint') return 'uint256';
    if (name.startsWith('fixed[')) return 'fixed128x128${name.substring(5)}';
    if (name == 'fixed') return 'fixed128x128';
    if (name.startsWith('ufixed[')) return 'ufixed128x128${name.substring(6)}';
    if (name == 'ufixed') return 'ufixed128x128';

    return name;
  }

  /// Parse N from type<N>
  static int parseTypeN(String type) {
    return int.parse(RegExp(r'^\D+(\d+)$').firstMatch(type)?.group(1) ?? '1',
        radix: 10);
  }

  /// Parse N,M from type<N>x<M>
  static List<int> parseTypeNxM(String type) {
    var tmp = RegExp(r'^\D+(\d+)x(\d+)$').firstMatch(type);
    return [
      int.parse(tmp?.group(1) ?? '1', radix: 10),
      int.parse(tmp?.group(2) ?? '1', radix: 10)
    ];
  }

  /// Parse N in type <N> where "type" can itself be an array type.
  static dynamic parseTypeArray(String type) {
    var tmp = RegExp(r'(.*)\[(.*?)\]$').firstMatch(type);
    if (tmp != null)
      return tmp.group(2) == ''
          ? 'dynamic'
          : int.parse(tmp.group(2)!, radix: 10);

    return null;
  }

  static BigInt parseNumber(dynamic arg) {
    if (arg is String) {
      if (isHexPrefixed(arg)) {
        return hexToBigInt(dynamicToHex(arg));
      } else {
        return BigInt.parse(arg, radix: 10);
      }
    } else if (arg is int) {
      return BigInt.from(arg);
    } else if (arg is BigInt) {
      return arg;
    } else {
      throw ArgumentError('Argument is not a number');
    }
  }

  static bool isArray(String type) {
    return type.lastIndexOf(']') == type.length - 1;
  }

  /// Is a type dynamic?
  static bool isDynamic(String type) {
    return (type == 'string') ||
        (type == 'bytes') ||
        (parseTypeArray(type) == 'dynamic');
  }
}
