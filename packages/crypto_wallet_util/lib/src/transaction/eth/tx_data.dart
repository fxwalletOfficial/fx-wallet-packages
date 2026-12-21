import 'dart:typed_data';

import 'package:crypto_wallet_util/src/type/type.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';
import 'lib/eth_lib.dart';
import 'lib/transaction_codec.dart';

enum EthTxType {
  legacy,
  eip1559,
  eip7702,
}

abstract class EthTxData extends TxData {
  final EthTxDataRaw data;
  final TxNetwork network;
  final EthTxType txType;

  EthTxData({required this.data, required this.network, required this.txType});

  Eip7702Authorization get authorization;

  List raw();

  /// Set [sig] to false for the outer transaction signing payload.
  Uint8List serialize({bool sig = true});

  Uint8List getMessageToSign() => getKeccakDigest(serialize(sig: false));

  /// Attach a hardware or local signature. Only Legacy stores a chain-bound v.
  Uint8List txsMsg(int v, BigInt r, BigInt s) {
    final legacy = txType == EthTxType.legacy;
    var parity = v;
    if (v == 27 || v == 28) {
      parity -= 27;
    } else if (legacy && v >= 35) {
      if ((v - 35) ~/ 2 != network.chainId) throw ArgumentError('Legacy signature chain ID mismatch');
      parity = (v - 35) % 2;
    }
    if (r.isNegative || s.isNegative || !EcdaSignature.isValidEthSignature(r, s, parity, vIsBareRecoveryId: true)) {
      throw ArgumentError('Invalid EVM signature');
    }
    if (txType == EthTxType.eip7702 && authorization.v == null) throw StateError('Missing EIP-7702 authorization signature');
    data.v = legacy ? legacySignatureV(network.chainId, parity) : parity;
    data.r = r;
    data.s = s;
    final bytes = serialize();
    signature = bytes.toStr();
    isSigned = true;
    return bytes;
  }
}
