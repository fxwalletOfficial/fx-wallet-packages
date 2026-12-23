import 'dart:typed_data';

import 'package:crypto_wallet_util/src/wallets/algo.dart';

import '../ed25519_transfer.dart';
import 'transfer.dart';

/// [AlgoTxData] requires [transaction], [to_sign],
/// [to_sign] is the parameter to be signed.
class AlgoTxData extends Ed25519TransferData {
  String transaction;
  String to_sign;

  AlgoTxData({required this.transaction, required this.to_sign, super.network});

  factory AlgoTxData.fromJson(Map<String, dynamic> json, {AccountTransferNetwork network = AccountTransferNetwork.mainnet}) {
    return AlgoTxData(
      transaction: json['transaction'],
      network: network,
      to_sign: json['to_sign'],
    );
  }

  @override
  String get rawTransaction => transaction;

  @override
  String get signingMessage => to_sign;

  @override
  AccountTransfer get transfer => decodeAlgoTransfer(rawTransaction, signingMessage, network);

  @override
  String addressOf(Uint8List key) => AlgoCoin().publicKeyToAddress(key);

  @override
  Map<String, dynamic> toBroadcast() {
    if (!hasValidSignature) throw StateError('Invalid or unsigned Algo transaction');
    return {
      'signature': signature,
      'transaction': transaction,
    };
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'signature': signature,
      'transaction': transaction,
      'to_sign': to_sign
    };
  }
}
