import 'dart:convert';
import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:crypto_wallet_util/src/utils/utils.dart';

/// ABI decoder for Ethereum smart contract function calls.
class AbiDecoder {
  final Map<String, String> _functions = {};
  final Map<String, String> _signatures = {};
  final Map<String, List<dynamic>> _functionInputs = {};
  final bool _forDisplay;

  /// Use [forDisplay] to preserve unknown calls instead of returning null on a selector miss.
  AbiDecoder.fromABI(List<dynamic> abiJson, {bool forDisplay = false}) : _forDisplay = forDisplay {
    for (final func in abiJson.where((e) => e['type'] == 'function')) {
      final signature = '${func['name']}(${_buildFunctionSignature(func['inputs'] as List)})';
      final selector = compute4BytesSignature(signature);
      _functions[selector] = func['name'] as String;
      _signatures[selector] = signature;
      _functionInputs[selector] = func['inputs'] as List<dynamic>;
    }
  }

  String _buildFunctionSignature(List<dynamic> inputs) {
    return inputs.map((input) {
      final type = input['type'] as String;
      if (type != 'tuple' && !type.startsWith('tuple[')) return type;
      final components = _buildFunctionSignature(input['components'] as List);
      return '($components)${type.substring('tuple'.length)}';
    }).join(',');
  }

  /// Compute 4-byte function selector from signature.
  static String compute4BytesSignature(String functionSignature) {
    final hash = getKeccakDigest(Uint8List.fromList(functionSignature.codeUnits));
    return '0x${hash.toStr().substring(0, 8)}';
  }

  String? _selector(String data) => data.length < 10 ? null : data.substring(0, 10).toLowerCase();

  String? getFunctionName(String hexData) => _functions[_selector(hexData)];

  String? getFunctionSignature(String hexData) => _signatures[_selector(hexData)];

  /// On failure the complete original calldata is returned without partial values or a stack trace.
  Map<String, dynamic>? decodeParameters(String hexData) {
    final selector = _selector(hexData);
    final inputs = _functionInputs[selector];
    if (inputs == null && selector != null && !_forDisplay) return null;

    final result = <String, dynamic>{
      if (inputs != null) 'function': _functions[selector],
      if (inputs != null) 'signature': _signatures[selector],
    };
    if (inputs == null) {
      result['error'] = selector == null ? 'Incomplete function selector.' : 'Unknown function selector.';
    } else {
      try {
        result['parameters'] = _AbiReader(hexData.substring(10)).decode(inputs);
        return result;
      } on UnsupportedError {
        result['error'] = 'Unsupported ABI type.';
      } on FormatException {
        result['error'] = 'Invalid or incomplete call data. Return to the original app to check the request.';
      }
    }
    result['rawData'] = hexData;
    return result;
  }

  bool hasFunction(String selector) => _functions.containsKey(selector.toLowerCase());

  Map<String, String> get functions => Map.unmodifiable(_functions);

  Map<String, String> get signatures => Map.unmodifiable(_signatures);
}

/// Reads canonical ABI encoding once, in byte order. Offsets are relative to the
/// enclosing tuple or the first array element, never the entire transaction.
class _AbiReader {
  static final _integer = RegExp(r'^(u?int)([0-9]*)$');
  static final _fixedBytes = RegExp(r'^bytes([0-9]+)$');
  static final _hex = RegExp(r'^[0-9a-fA-F]*$');

  final String data;
  int _position = 0;

  _AbiReader(this.data);

  int get _remaining => data.length ~/ 2 - _position;

  List<dynamic> decode(List<dynamic> inputs) {
    if (data.length % 64 != 0 || !_hex.hasMatch(data)) throw const FormatException();
    final parameters = _sequence(inputs, namePrefix: 'param');
    if (_remaining != 0) throw const FormatException();
    return parameters;
  }

  String _word() {
    if (_remaining < 32) throw const FormatException();
    final start = _position * 2;
    _position += 32;
    return data.substring(start, start + 64);
  }

  // Check attacker-controlled lengths and offsets before converting to a native int.
  int _size() {
    final number = BigInt.parse(_word(), radix: 16);
    if (number > BigInt.from(data.length ~/ 2)) throw const FormatException();
    return number.toInt();
  }

  bool _isDynamic(dynamic input) {
    final type = input['type'] as String;
    if (type.endsWith('[]')) return true;
    if (type.endsWith(']')) return _isDynamic(_element(input));
    if (type == 'tuple') return (input['components'] as List).any(_isDynamic);
    return type == 'bytes' || type == 'string';
  }

  Map<String, dynamic> _element(dynamic input) {
    final type = input['type'] as String;
    return {'type': type.substring(0, type.lastIndexOf('[')), 'components': input['components']};
  }

  List<dynamic> _sequence(List<dynamic> inputs, {String? namePrefix}) {
    final base = _position;
    final values = List<dynamic>.filled(inputs.length, null);
    final tails = <({int index, int offset})>[];
    for (var i = 0; i < inputs.length; i++) {
      if (_isDynamic(inputs[i])) {
        tails.add((index: i, offset: _size()));
      } else {
        values[i] = _value(inputs[i]);
      }
    }

    // Each tail must immediately follow the preceding value. Pointers into the
    // head, overlapping tails and gaps would hide or misrepresent calldata.
    for (final tail in tails) {
      if (base + tail.offset != _position) throw const FormatException();
      values[tail.index] = _value(inputs[tail.index]);
    }

    if (namePrefix == null) return values;
    return [
      for (var i = 0; i < inputs.length; i++)
        {'name': inputs[i]['name'] ?? '$namePrefix$i', 'type': inputs[i]['type'], 'value': values[i]},
    ];
  }

  dynamic _value(dynamic input) {
    final type = input['type'] as String;
    if (type.endsWith(']')) {
      final length = type.substring(type.lastIndexOf('[') + 1, type.length - 1);
      final count = length.isEmpty ? _size() : int.parse(length);
      if (count < 0 || count > _remaining ~/ 32) throw const FormatException();
      return _sequence(List.filled(count, _element(input)));
    }
    if (type == 'tuple') return _sequence(input['components'] as List, namePrefix: 'field');
    if (type == 'string' || type == 'bytes') {
      final length = _size();
      final padded = (length + 31) ~/ 32 * 32;
      if (padded > _remaining) throw const FormatException();
      final start = _position * 2;
      _position += padded;
      final bytes = _unpad(data.substring(start, _position * 2), length);
      return type == 'string' ? utf8.decode(hex.decode(bytes)) : '0x$bytes';
    }

    final word = _word();
    if (type == 'address') {
      if (!word.startsWith('0' * 24)) throw const FormatException();
      return '0x${word.substring(24)}';
    }
    if (type == 'bool') {
      if (word == '0' * 64) return false;
      if (word == '${'0' * 63}1') return true;
      throw const FormatException();
    }
    final fixedBytes = _fixedBytes.firstMatch(type);
    if (fixedBytes != null) {
      final width = int.parse(fixedBytes[1]!);
      if (width < 1 || width > 32) throw UnsupportedError(type);
      return '0x${_unpad(word, width)}';
    }
    final integer = _integer.firstMatch(type);
    if (integer != null) {
      final width = integer[2]!.isEmpty ? 256 : int.parse(integer[2]!);
      if (width < 8 || width > 256 || width % 8 != 0) throw UnsupportedError(type);
      final value = BigInt.parse(word, radix: 16);
      final signed = integer[1] == 'int';
      final number = signed ? value.toSigned(width) : value.toUnsigned(width);
      if (number.toUnsigned(256) != value) throw const FormatException();
      return number;
    }
    throw UnsupportedError(type);
  }

  String _unpad(String padded, int length) {
    final end = length * 2;
    if (padded.substring(end) != '0' * (padded.length - end)) throw const FormatException();
    return padded.substring(0, end);
  }
}
