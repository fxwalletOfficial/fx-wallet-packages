import 'dart:typed_data';

import 'package:bs58check/bs58check.dart';
import 'package:collection/collection.dart' show ListEquality;
import 'package:crypto_wallet_util/config.dart' show chainConfigs;
import 'package:crypto_wallet_util/src/forked_lib/bitcoin_flutter/bitcoin_flutter.dart' as btc;
import 'package:crypto_wallet_util/src/forked_lib/bitcoin_flutter/src/utils/constants/op.dart';
import 'package:crypto_wallet_util/src/transaction/btc/sign_data.dart';
import 'package:crypto_wallet_util/src/type/type.dart';
import 'package:crypto_wallet_util/src/utils/bech32/segwit.dart';
import 'package:crypto_wallet_util/src/utils/bip32/bip32.dart' show NetworkType;
import 'package:crypto_wallet_util/src/utils/utils.dart';

class GsplTxData extends TxData {
  List<GsplItem> inputs;
  final GsplItem? change;
  String hex;
  final BtcSignDataType dataType;

  /// The wallet's actually-selected NetworkType (mainnet or testnet), set by
  /// [GsplTxSigner] from the network used for the wallet address. Mainnet and testnet
  /// share the same BIP44 coin-type segment for these chains, so it cannot
  /// be recovered from an input's `path` alone; when unset, [_networkType]
  /// falls back to a mainnet-only heuristic for backward compatibility.
  NetworkType? networkType;

  GsplTxData({required this.inputs, required this.hex, this.change, required this.dataType, this.networkType});

  NetworkType get _networkType {
    final explicit = networkType;
    if (explicit != null) return explicit;

    final path = inputs.map((input) => input.path).whereType<String>().firstWhere(
          (value) => value.isNotEmpty,
          orElse: () => change?.path ?? '',
        );
    if (path.isEmpty) {
      throw Exception('No path found');
    }

    final segments = path.split('/');
    if (segments.length < 3) {
      throw Exception('Invalid bip44 path: $path');
    }

    final coinType = segments[2].replaceAll("'", '');
    for (final chainConfig in chainConfigs) {
      final chainPath = chainConfig.mainnet.bip44Path;
      final chainSegments = chainPath.split('/');
      if (chainSegments.length < 3) {
        continue;
      }
      if (chainSegments[2].replaceAll("'", '') == coinType) {
        final networkType = chainConfig.mainnet.networkType;
        if (networkType != null) {
          return networkType;
        }
      }
    }

    throw Exception('Network type not found for path: $path');
  }

  String _generateAddress(Uint8List hash160, int versionByte) {

    // Concatenate version + pubkeyHash
    final Uint8List payload = Uint8List(hash160.length + 1);
    payload[0] = versionByte;
    payload.setRange(1, payload.length, hash160);

    // Double SHA256
    final sha256Hash = getSHA256Digest(getSHA256Digest(payload));

    // Take first 4 bytes as checksum
    Uint8List checksum = Uint8List.fromList(sha256Hash.sublist(0, 4));

    // Concatenate payload + checksum
    Uint8List fullData = Uint8List.fromList([...payload, ...checksum]);

    // Base58 encoding
    return base58.encode(fullData);
  }

  String? _extractAddress(Uint8List? script) {
    if (script == null) return null;
    final net = _networkType;

    if (script.length == 25 &&
        script[0] == OPS['OP_DUP'] &&
        script[1] == OPS['OP_HASH160'] &&
        script[2] == 0x14 &&
        script[23] == OPS['OP_EQUALVERIFY'] &&
        script[24] == OPS['OP_CHECKSIG']) {
      return _generateAddress(script.sublist(3, 23), net.pubKeyHash);
    }

    if (script.length == 23 &&
        script[0] == OPS['OP_HASH160'] &&
        script[1] == 0x14 &&
        script[22] == OPS['OP_EQUAL']) {
      return _generateAddress(script.sublist(2, 22), net.scriptHash);
    }

    final hrp = net.bech32;
    if (hrp != null) {
      if (script.length == 22 && script[0] == OPS['OP_0'] && script[1] == 0x14) {
        return segwit.encode(Segwit(hrp, 0, script.sublist(2, 22))).address;
      }

      if (script.length == 34 && script[0] == OPS['OP_0'] && script[1] == 0x20) {
        return segwit.encode(Segwit(hrp, 0, script.sublist(2, 34))).address;
      }
    }

    return null;
  }

  int _getFee(int? amount) {
    if (amount == null) {
      throw Exception('Payment amount is null');
    }
    try {
      final inputAmount = inputs.map((input) => input.amount).whereType<int>().reduce((a, b) => a + b);
      return inputAmount - amount;
    } catch (e) {
      throw Exception('Failed to get fee: $e');
    }
  }

  int _changeIndex(List<btc.OutputBase> outputs) {
    final changeAmount = change?.amount;
    if (changeAmount == null || outputs.isEmpty) return -1;

    final address = change?.address;
    if (address == null || address.isEmpty) {
      // Older requests only identify trailing change by its amount.
      return outputs.last.value == changeAmount ? outputs.length - 1 : -1;
    }

    // Match the script, not an address string (e.g. CashAddr vs legacy BCH).
    final Uint8List? script;
    try {
      script = btc.Address.addressToOutputScript(address, _networkType);
    } on ArgumentError {
      return -1;
    }
    if (script == null) return -1;
    return outputs.lastIndexWhere((output) => output.value == changeAmount && const ListEquality<int>().equals(output.script, script));
  }

  @override
  Map<String, dynamic> toJson() {
    final outputs = btc.Transaction.fromHex(hex).outs;
    final changeIndex = _changeIndex(outputs);
    final payments = [
      for (var i = 0; i < outputs.length; i++)
        if (i != changeIndex) {'address': _extractAddress(outputs[i].script), 'amount': outputs[i].value},
    ];
    final payAmount = payments.map((payment) => payment['amount']).toList().whereType<int>().fold<int>(0, (sum, amount) => sum + amount);
    final amount = outputs.map((output) => output.value).toList().whereType<int>().fold<int>(0, (sum, amount) => sum + amount);
    final fee = _getFee(amount);

    return {
      'inputs': inputs,
      'change': change,
      'amount': amount,
      'payAmount': payAmount,
      'payments': payments,
      'dataType': dataType.name,
      'fee': fee,
    };
  }

  @override
  Map<String, dynamic> toBroadcast() {
    return {};
  }
}

class GsplItem {
  final String? path;
  final String? address;

  /// Exact amount in the chain's smallest unit. Use this for chains whose
  /// amounts can exceed int64 (e.g. ALPH in attoALPH).
  final BigInt? amountBigInt;
  final int? signHashType;
  final Uint8List? signature;

  /// Pass either [amount] (int) or [amountBigInt], not both.
  GsplItem({this.path, int? amount, BigInt? amountBigInt, this.signature, this.address, this.signHashType})
      : amountBigInt = amountBigInt ?? (amount == null ? null : BigInt.from(amount)) {
    if (amount != null && amountBigInt != null) {
      throw ArgumentError('Pass either amount or amountBigInt, not both');
    }
  }

  /// Amount as int. Throws [StateError] when the amount does not fit in an
  /// int rather than silently truncating it; use [amountBigInt] instead.
  int? get amount {
    final value = amountBigInt;
    if (value == null) return null;
    if (!value.isValidInt) {
      throw StateError('Amount $value does not fit in int; use amountBigInt');
    }
    return value.toInt();
  }

  Map<String, dynamic> toJson() => {
    'amount': amountBigInt?.toString(),
    'path': path,
    'address': address,
    'signHashType': signHashType,
    'signature': signature,
  };
}
