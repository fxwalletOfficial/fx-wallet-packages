import 'dart:typed_data';

import '../utils/constants/op.dart';

class DecodedPushData {
  int? opcode;
  int? number;
  int? size;
  DecodedPushData({this.opcode, this.number, this.size});
}

class EncodedPushData {
  int? size;
  Uint8List? buffer;

  EncodedPushData({this.size, this.buffer});
}

EncodedPushData encode(Uint8List? buffer, number, offset) {
  final size = encodingLength(number);
  final bytes = ByteData.sublistView(buffer!, offset, offset + size as int);
  // ~6 bit
  if (size == 1) {
    bytes.setUint8(0, number);

    // 8 bit
  } else if (size == 2) {
    bytes.setUint8(0, OPS['OP_PUSHDATA1']!);
    bytes.setUint8(1, number);

    // 16 bit
  } else if (size == 3) {
    bytes.setUint8(0, OPS['OP_PUSHDATA2']!);
    bytes.setUint16(1, number, Endian.little);

    // 32 bit
  } else {
    bytes.setUint8(0, OPS['OP_PUSHDATA4']!);
    bytes.setUint32(1, number, Endian.little);
  }

  return EncodedPushData(size: size, buffer: buffer);
}

DecodedPushData? decode(Uint8List bf, int offset) {
  final buffer = ByteData.sublistView(bf);
  var opcode = buffer.getUint8(offset);
  int number, size;

  // ~6 bit
  if (opcode < OPS['OP_PUSHDATA1']!) {
    number = opcode;
    size = 1;

    // 8 bit
  } else if (opcode == OPS['OP_PUSHDATA1']) {
    if (offset + 2 > buffer.lengthInBytes) return null;
    number = buffer.getUint8(offset + 1);
    size = 2;

    // 16 bit
  } else if (opcode == OPS['OP_PUSHDATA2']) {
    if (offset + 3 > buffer.lengthInBytes) return null;
    number = buffer.getUint16(offset + 1, Endian.little);
    size = 3;

    // 32 bit
  } else {
    if (offset + 5 > buffer.lengthInBytes) return null;
    if (opcode != OPS['OP_PUSHDATA4']) throw ArgumentError('Unexpected opcode');

    number = buffer.getUint32(offset + 1, Endian.little);
    size = 5;
  }

  return DecodedPushData(opcode: opcode, number: number, size: size);
}

int encodingLength(i) {
  return i < OPS['OP_PUSHDATA1'] ? 1 : i <= 0xff ? 2 : i <= 0xffff ? 3 : 5;
}
