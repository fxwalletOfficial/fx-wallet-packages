import 'dart:convert';
import 'dart:typed_data';

import 'package:convert/convert.dart';

/// Bounded reads for the Move transfer formats supported by this wallet.
class MoveReader {
  final Uint8List data;
  int _offset = 0;
  MoveReader(this.data);

  void require(bool valid) {
    if (!valid) throw const FormatException('Invalid Move transfer');
  }

  Uint8List take(int length) {
    require(length >= 0 && length <= data.length - _offset);
    _offset += length;
    return Uint8List.sublistView(data, _offset - length, _offset);
  }

  void finish() => require(_offset == data.length);
  int byte() => take(1).first;
  int u16() => ByteData.sublistView(take(2)).getUint16(0, Endian.little);
  BigInt u64() => BigInt.parse(hex.encode(take(8).reversed.toList()), radix: 16);
  String address() => '0x${hex.encode(take(32))}';

  int length() {
    var result = 0;
    for (var shift = 0; shift <= 28; shift += 7) {
      final b = byte();
      result |= (b & 127) << shift;
      if (b < 128) {
        require((shift == 0 || b != 0) && result <= data.length);
        return result;
      }
    }
    throw const FormatException('Invalid BCS length');
  }

  Uint8List bytes() => take(length());
  String text() => utf8.decode(bytes());

  String typeTag([int depth = 0]) {
    require(depth <= 16);
    final kind = byte();
    if (kind == 6) return 'vector<${typeTag(depth + 1)}>';
    if (kind != 7) {
      const types = ['bool', 'u8', 'u64', 'u128', 'address', 'signer', '', '', 'u16', 'u32', 'u256'];
      require(kind < types.length);
      return types[kind];
    }
    final name = '${address()}::${text()}::${text()}';
    final count = length();
    if (count == 0) return name;
    final args = List.generate(count, (_) => typeTag(depth + 1));
    return '$name<${args.join(',')}>';
  }
}
