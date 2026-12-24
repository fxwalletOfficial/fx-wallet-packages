import 'dart:typed_data';

import 'package:crypto_wallet_util/src/utils/utils.dart';

import 'rlp.dart' as rlp;
import 'txData.dart';

/// RLP byte strings (including integer zero) and RLP lists are distinct, even when empty.
List rlpList(dynamic value) {
  if (value is! List || value is Uint8List) throw const FormatException('Expected an RLP list');
  return value;
}

Uint8List rlpBytes(dynamic value) {
  if (value is! Uint8List) throw const FormatException('Expected an RLP byte string');
  return value;
}

BigInt rlpUint(dynamic value) {
  final bytes = rlpBytes(value);
  if (bytes.length > 32 || (bytes.isNotEmpty && bytes.first == 0)) {
    throw const FormatException('Invalid or non-minimal EVM integer');
  }
  return decodeBigInt(bytes, endian: Endian.big);
}

int rlpInt(dynamic value) {
  final number = rlpUint(value);
  if (!number.isValidInt) throw const FormatException('EVM integer exceeds the SDK int range');
  return number.toInt();
}

List transactionFields(String input, {int? type}) {
  final hex = strip0xHex(input);
  if (hex.isEmpty || hex.length.isOdd) throw const FormatException('Invalid transaction hex');
  final bytes = dynamicToUint8List(hex);
  if (type != null && bytes.first != type) throw const FormatException('Unexpected transaction type');
  try {
    return rlpList(rlp.decode(type == null ? bytes : bytes.sublist(1)));
  } on RangeError {
    throw const FormatException('Truncated transaction');
  }
}

/// Incomplete outer signatures must never become an unsigned request or an RLP list placeholder.
bool hasOuterSignature(EthTxDataRaw data, {int? legacyChainId}) {
  final v = data.v;
  final r = data.r;
  final s = data.s;
  if (v == null && r == null && s == null) return false;
  if (v == null || r == null || s == null) throw StateError('Incomplete transaction signature');
  if (r.isNegative || s.isNegative ||
      !EcdaSignature.isValidEthSignature(r, s, v, chainId: legacyChainId ?? -1, vIsBareRecoveryId: legacyChainId == null)) {
    throw const FormatException('Invalid transaction signature');
  }
  return true;
}

int legacySignatureV(int chainId, int parity) {
  if (chainId <= 0 || chainId > (0x7fffffffffffffff - 35 - parity) ~/ 2) {
    throw ArgumentError('Legacy chain ID cannot be encoded in v');
  }
  return chainId * 2 + 35 + parity;
}

/// Both supported typed envelopes have the same first nine fields.
EthTxDataRaw decodeTypedData(List fields, {required int unsignedLength}) {
  if (fields.length != unsignedLength && fields.length != unsignedLength + 3) {
    throw const FormatException('Invalid typed transaction field count');
  }
  if (rlpList(fields[8]).isNotEmpty) throw const FormatException('Non-empty access lists are not supported');
  final data = EthTxDataRaw(
    nonce: rlpInt(fields[1]),
    maxPriorityFeePerGas: rlpInt(fields[2]),
    maxFeePerGas: rlpInt(fields[3]),
    gasLimit: rlpInt(fields[4]),
    to: rlpBytes(fields[5]).toHex(),
    value: rlpUint(fields[6]),
    data: rlpBytes(fields[7]).toHex(),
  );
  if (fields.length > unsignedLength) {
    data.v = rlpInt(fields[unsignedLength]);
    data.r = rlpUint(fields[unsignedLength + 1]);
    data.s = rlpUint(fields[unsignedLength + 2]);
    hasOuterSignature(data);
  }
  return data;
}
