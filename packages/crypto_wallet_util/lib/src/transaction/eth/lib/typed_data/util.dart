import 'dart:convert';
import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:buffer/buffer.dart';

import 'package:crypto_wallet_util/src/utils/utils.dart';

import './abi.dart';
import './constants.dart';
import './models.dart';

/// Utils for typed data.
class TypedDataUtil {
  static Uint8List hashMessage(
      {required String jsonData,
      required TypedDataVersion version,
      int? chainId}) {
    late final rawTypedData;
    try {
      rawTypedData = jsonDecode(jsonData);
    } catch (_) {
      throw ArgumentError('jsonData format must be correct');
    }

    if (version == TypedDataVersion.V1) {
      late final List<EIP712TypedData> typedData;
      try {
        if (rawTypedData is List) {
          typedData =
              rawTypedData.map((e) => EIP712TypedData.fromJson(e)).toList();
        } else {
          typedData = [EIP712TypedData.fromJson(rawTypedData)];
        }
      } catch (_) {
        throw ArgumentError(
            'jsonData format is not corresponding to EIP712TypedData');
      }
      return TypedDataUtil.hashTypedDataV1(typedData);
    }

    late final typedData;
    try {
      typedData = TypedMessage.fromJson(rawTypedData);
    } catch (_) {
      throw ArgumentError(
          'jsonData format is not corresponding to TypedMessage');
    }

    return version == TypedDataVersion.V4
        ? TypedDataUtil.hashTypedDataV4(typedData)
        : TypedDataUtil.hashTypedDataV3(typedData);
  }

  static Uint8List hashTypedDataV1(List<EIP712TypedData> typedData) {
    return typedSignatureHash(typedData);
  }

  static Uint8List hashTypedDataV3(TypedMessage typedData) {
    return hashTypedData(typedData, 'V3');
  }

  static Uint8List hashTypedDataV4(TypedMessage typedData) {
    return hashTypedData(typedData, 'V4');
  }

  static Uint8List hashTypedData(TypedMessage typedData, String version) {
    var parts = BytesBuffer();
    parts.add(hex.decode('1901'));
    parts.add(
        hashStruct('EIP712Domain', typedData.domain, typedData.types, version));

    if (typedData.primaryType != 'EIP712Domain') {
      parts.add(hashStruct(
          typedData.primaryType, typedData.message, typedData.types, version));
    }
    return getKeccakDigest(parts.toBytes());
  }

  static Uint8List hashStruct(String primaryType, dynamic data,
      Map<String, List<TypedDataField>> types, String version) {
    return getKeccakDigest(encodeData(primaryType, data, types, version));
  }

  /// Hashes the type of an object
  static Uint8List hashType(String primaryType, dynamic types) {
    return getKeccakDigest(
        Uint8List.fromList(utf8.encode(encodeType(primaryType, types))));
  }

  static String encodeType(
      String primaryType, Map<String, List<TypedDataField>> types) {
    var result = '';
    final unsortedDeps = findTypeDependencies(primaryType, types)
      ..removeWhere((type) => type == primaryType);
    var deps = [primaryType, ...List.of(unsortedDeps)..sort()];
    for (var type in deps) {
      if (!types.containsKey(type)) {
        throw ArgumentError('No type definition specified: $type');
      }
      result +=
          "$type(${types[type]!.map((field) => '${field.type} ${field.name}').join(',')})";
    }
    return result;
  }

  /// Finds all types within a type definition object
  ///
  /// @param {string} primaryType - Root type
  /// @param {Object} types - Type definitions
  /// @param {Array} results - current set of accumulated types
  /// @returns {Array} - Set of all types found in the type definition
  static Set<String> findTypeDependencies(
      String primaryType, Map<String, List<TypedDataField>> types,
      {Set<String>? results}) {
    primaryType = _typeRegex.stringMatch(primaryType) ?? "";
    // ignore: prefer_collection_literals
    results ??= Set();
    if (results.contains(primaryType) || !types.containsKey(primaryType)) {
      return results;
    }
    results.add(primaryType);
    types[primaryType]?.forEach((TypedDataField field) {
      findTypeDependencies(field.type, types, results: results).forEach((dep) {
        if (!results!.contains(dep)) {
          results.add(dep);
        }
      });
    });
    return results;
  }

  static final RegExp _typeRegex = RegExp(r"^\w*", unicode: true);

  static Uint8List encodeData(String primaryType, dynamic data,
      Map<String, List<TypedDataField>> types, String version) {
    if (data is! Map<String, dynamic> && data is! EIP712Domain)
      throw ArgumentError("Unsupported data type");

    final encodedTypes = <String>['bytes32'];
    List<dynamic> encodedValues = [];
    encodedValues.add(hashType(primaryType, types));

    if (version == 'V4') {
      List<dynamic> encodeField(String name, String type, dynamic value, {bool isArrayElement = false}) {
        if (types[type] != null) {
          return [
            'bytes32',
            value == null // eslint-disable-line no-eq-null
                ? '0x0000000000000000000000000000000000000000000000000000000000000000'
                : getKeccakDigest((encodeData(type, value, types, version)))
          ];
        }

        if (value == null)
          throw ArgumentError('missing value for field $name of type $type');

        if (type == 'bytes') {
          if (value is String) {
            if (isHexString(value)) {
              value = getKeccakDigest(dynamicToUint8List(value));
            } else {
              value = getKeccakDigest(Uint8List.fromList(utf8.encode(value)));
            }
          } else if (value is List) {
            value = getKeccakDigest(Uint8List.fromList(List<int>.from(value)));
          } else {
            throw ArgumentError('Not supported type for bytes');
          }
          return ['bytes32', value];
        }

        if (type == 'string') {
          // convert string to buffer - prevents ethUtil from interpreting strings like '0xabcd' as hex
          if (value is String) value = Uint8List.fromList(utf8.encode(value));

          return ['bytes32', getKeccakDigest(value)];
        }

        if (AbiUtil.isArray(type)) {
          AbiUtil.validateArray(type, value);
          final parsedType = type.substring(0, type.lastIndexOf('['));
          final typeValuePairs = value.map((item) => encodeField(name, parsedType, item, isArrayElement: true)).toList();

          final List<String> tList =
              (typeValuePairs as List).map((l) => l[0].toString()).toList();
          final List<dynamic> vList = typeValuePairs.map((l) => l[1]).toList();
          return [
            'bytes32',
            getKeccakDigest(
              AbiUtil.rawEncode(
                tList,
                vList,
              ),
            ),
          ];
        }

        // Validate V4 array elements before ABI encoding coerces booleans or pads fixed bytes to 32 bytes.
        if (isArrayElement && type == 'bool' && value is! bool) {
          throw ArgumentError('Expected a boolean array element for $name');
        }
        if (isArrayElement && type.startsWith('bytes')) {
          final bytes = dynamicToUint8List(value);
          if (bytes.length > AbiUtil.parseTypeN(type)) {
            throw ArgumentError('Array element for $name exceeds $type width');
          }
          return [type, bytes];
        }
        return [type, value];
      }

      final fields = types[primaryType];
      fields?.forEach((field) {
        final List<dynamic> result = encodeField(
          field.name,
          field.type,
          data[field.name],
        );
        encodedTypes.add(result[0]);
        encodedValues.add(result[1]);
      });
    } else {
      types[primaryType]?.forEach((TypedDataField field) {
        var value = data[field.name];
        if (value != null) {
          if (field.type == 'bytes') {
            encodedTypes.add('bytes32');
            if (value is String) {
              if (isHexString(value)) {
                value = getKeccakDigest(dynamicToUint8List(value));
              } else {
                value = getKeccakDigest(Uint8List.fromList(utf8.encode(value)));
              }
            }
            encodedValues.add(value);
          } else if (field.type == 'string') {
            encodedTypes.add('bytes32');
            // convert string to buffer - prevents ethUtil from interpreting strings like '0xabcd' as hex
            if (value is String) {
              value = Uint8List.fromList(utf8.encode(value));
            }
            value = getKeccakDigest(value);
            encodedValues.add(value);
          } else if (types[field.type] != null) {
            encodedTypes.add('bytes32');
            value =
                getKeccakDigest(encodeData(field.type, value, types, version));
            encodedValues.add(value);
          } else if (field.type.lastIndexOf(']') == field.type.length - 1) {
            throw ArgumentError(
                'Arrays are unimplemented in encodeData; use V4 extension');
          } else {
            encodedTypes.add(field.type);
            encodedValues.add(value);
          }
        }
      });
    }

    return AbiUtil.rawEncode(encodedTypes, encodedValues);
  }

  static Uint8List typedSignatureHash(List<EIP712TypedData> typedData) {
    final data = typedData.map((e) {
      if (e.type == 'bytes') {
        if (isHexString(e.value)) {
          return hexToBytes(e.value);
        } else {
          return Uint8List.fromList(utf8.encode(e.value));
        }
      }
      return e.value;
    }).toList();
    final types = typedData.map((e) {
      return e.type;
    }).toList();
    final schema = typedData.map((e) {
      return '${e.type} ${e.name}';
    }).toList();

    return AbiUtil.soliditySHA3(
      ['bytes32', 'bytes32'],
      [
        AbiUtil.soliditySHA3(
            List.generate(typedData.length, (index) => 'string'), schema),
        AbiUtil.soliditySHA3(types, data),
      ],
    );
  }
}
