import 'dart:typed_data';

import '../../bitcoin_flutter/src/utils/push_data.dart' as push;
import '../utils/converter.dart';
import '../utils/varints.dart';

class BufferReader {
  final Uint8List buffer;
  int offset;

  BufferReader(this.buffer, [this.offset = 0]) {
    if (buffer.length < offset) {
      throw ArgumentError('Buffer length must be greater than offset');
    }
  }

  // 读取 8 位无符号整数
  int readUInt8() {
    int result = buffer[offset];
    offset += 1;
    return result;
  }

  // 读取 32 位有符号整数
  int readInt32() {
    int result = _readInt32LE(offset);
    offset += 4;
    return result;
  }

  // 读取 32 位无符号整数
  int readUInt32() {
    int result = _readUInt32LE(offset);
    offset += 4;
    return result;
  }

  // 读取 64 位无符号整数
  int readUInt64() {
    int result = _readUInt64LE(offset);
    offset += 8;
    return result;
  }

  // 读取变长整数
  int readVarInt() {
    int vi = Varints.read(buffer, offset);
    offset += Varints.decodedLength(buffer[offset]);
    return vi;
  }

  // 读取指定长度的切片
  Uint8List readSlice(int n) {
    if (buffer.length < offset + n) {
      throw Exception('Cannot read slice out of bounds');
    }
    Uint8List result = buffer.sublist(offset, offset + n);
    offset += n;
    return result;
  }

  // 读取变长切片
  Uint8List readVarSlice() {
    return readSlice(readVarInt());
  }

  // 读取向量
  List<Uint8List> readVector() {
    int count = readVarInt();
    List<Uint8List> vector = [];
    for (int i = 0; i < count; i++) {
      vector.add(readVarSlice());
    }
    return vector;
  }

  // 读取 32 位有符号整数（小端）
  int _readInt32LE(int offset) {
    if (offset + 4 > buffer.length) {
      throw Exception('Buffer overflow');
    }
    return (buffer[offset] |
            (buffer[offset + 1] << 8) |
            (buffer[offset + 2] << 16) |
            (buffer[offset + 3] << 24));
  }

  // 读取 32 位无符号整数（小端）
  int _readUInt32LE(int offset) {
    if (offset + 4 > buffer.length) {
      throw Exception('Buffer overflow');
    }
    return (buffer[offset] |
            (buffer[offset + 1] << 8) |
            (buffer[offset + 2] << 16) |
            (buffer[offset + 3] << 24)) & 0xFFFFFFFF;
  }

  // 读取 64 位无符号整数（小端）
  int _readUInt64LE(int offset) {
    if (offset + 8 > buffer.length) {
      throw Exception('Buffer overflow');
    }
    return (buffer[offset] |
            (buffer[offset + 1] << 8) |
            (buffer[offset + 2] << 16) |
            (buffer[offset + 3] << 24) |
            ((buffer[offset + 4] & 0xFFFFFFFF) << 32) |
            ((buffer[offset + 5] & 0xFFFFFFFF) << 40) |
            ((buffer[offset + 6] & 0xFFFFFFFF) << 48) |
            ((buffer[offset + 7] & 0xFFFFFFFF) << 56));
  }
}

/// Represents a script in a transaction.
class Script {
  final List<dynamic> _cmds;
  final bool _parsed;
  Map<Uint8List, Uint8List>? _pushPrefixes;

  /// Script commands.
  List<dynamic> get commands => _cmds;

  int get length {
    final size = _rawSerialize().length;
    return Varints.encodingLength(size) + size;
  }

  Script(this._cmds) : _parsed = false;

  Script.fromBytes(Uint8List bytes, {bool isSiblingOutput = false}) : _cmds = [], _parsed = true {
    final script = BufferReader(bytes).readVarSlice();
    final reader = BufferReader(script);
    while (reader.offset < script.length) {
      final start = reader.offset;
      final opcode = reader.readUInt8();
      if (opcode == 0 || opcode > 0x4e) {
        _cmds.add(opcode);
        continue;
      }

      final prefix = push.decode(script, start);
      // A sibling OP_RETURN only contributes bytes to the parent txid. Its outer length was checked above.
      if (isSiblingOutput && script.first == 0x6a && opcode == 0x4e &&
          (prefix == null || start + prefix.size! + prefix.number! > script.length)) {
        _cmds.addAll(script.skip(start));
        break;
      }
      if (prefix == null) throw const FormatException('Truncated script push');
      reader.offset = start + prefix.size!;
      final data = reader.readSlice(prefix.number!);
      // A shorter push of the same bytes would change the parent txid.
      if (prefix.size != push.encodingLength(data.length)) {
        (_pushPrefixes ??= {})[data] = script.sublist(start, start + prefix.size!);
      }
      _cmds.add(data);
    }
  }

  static List<dynamic> parse(Uint8List script) => Script.fromBytes(script).commands;

  Uint8List _rawSerialize() {
    // Only the existing in-memory empty scriptSig uses [0] as a placeholder. A parsed OP_0 is one byte.
    if (!_parsed && _cmds.length == 1 && _cmds.first == 0) return Uint8List(0);
    final serialized = BytesBuilder();
    for (final cmd in commands) {
      if (cmd is int) {
        serialized.addByte(cmd);
      } else {
        final data = cmd as List<int>;
        final prefix = _pushPrefixes?[data];
        serialized.add(prefix ?? push.encode(Uint8List(push.encodingLength(data.length)), data.length, 0).buffer!);
        serialized.add(data);
      }
    }
    return serialized.takeBytes();
  }

  /// Serialize the script with its CompactSize length.
  String serialize() {
    final raw = _rawSerialize();
    return Converter.bytesToHex(Varints.encode(raw.length)) + Converter.bytesToHex(raw);
  }
}
