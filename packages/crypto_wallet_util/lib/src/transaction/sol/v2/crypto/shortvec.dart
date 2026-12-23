import 'buffer.dart';

/// Returns the short-vec encoded length.
int decodeLength(final BufferReader reader) {
  // Solana compact-u16 allows at most three bytes and no redundant zero groups.
  int length = 0;
  for (var shift = 0; shift <= 14; shift += 7) {
    if (reader.isEmpty) throw const FormatException('Truncated Solana shortvec');
    final byte = reader.getUint8();
    if (shift != 0 && byte == 0) throw const FormatException('Non-canonical Solana shortvec');
    length |= (byte & 0x7f) << shift;
    if (byte < 0x80 && length <= 0xffff) return length;
  }
  throw const FormatException('Solana shortvec exceeds u16');
}

/// Encodes [length] into a byte array.
List<int> encodeLength(final int length) {
  RangeError.checkValueInInterval(length, 0, 0xffff, 'length');
  final List<int> bytes = [];
  int remainingLength = length;
  for (;;) {
    int elem = remainingLength & 0x7f;
    remainingLength >>= 7;
    if (remainingLength == 0) {
      bytes.add(elem);
      break;
    } else {
      elem |= 0x80;
      bytes.add(elem);
    }
  }
  return bytes;
}
