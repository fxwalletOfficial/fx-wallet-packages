import 'dart:typed_data';

import '../../bitcoin_flutter/src/utils/varuint.dart' as compact_size;

class Varints {
  static int read(Uint8List s, int offset) => compact_size.decode(s, offset);

  static int decodedLength(int prefix) => compact_size.decodedLength(prefix);

  static int encodingLength(int value) => compact_size.encodingLength(value);

  static Uint8List encode(int i) => compact_size.encode(i);
}
