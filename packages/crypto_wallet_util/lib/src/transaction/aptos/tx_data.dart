import 'dart:typed_data';

import 'package:crypto_wallet_util/src/wallets/aptos.dart';

import '../ed25519_transfer.dart';
import 'transfer.dart';

/// [AptosTxData] requires [to_sign_message], [transaction],
/// [to_sign_message] is the parameter to be signed.
class AptosTxData extends Ed25519TransferData {
  final String to_sign_message;
  final String transaction;
  String? get rawPublicKey => signingPublicKey;
  set rawPublicKey(String? value) => signingPublicKey = value;

  AptosTxData({
    required this.to_sign_message,
    required this.transaction,
    super.network,
  });

  factory AptosTxData.fromJson(Map<String, dynamic> json, {AccountTransferNetwork network = AccountTransferNetwork.mainnet}) {
    return AptosTxData(
      to_sign_message: json['to_sign_message'],
      transaction: json['transaction'],
      network: network,
    );
  }

  @override
  String get rawTransaction => transaction;

  @override
  String get signingMessage => to_sign_message;

  @override
  AccountTransfer get transfer => decodeAptosTransfer(rawTransaction, signingMessage, network);

  @override
  String addressOf(Uint8List key) => AptosCoin().publicKeyToAddress(key);

  @override
  Map<String, dynamic> toBroadcast() {
    if (!hasValidSignature) throw StateError('Invalid or unsigned Aptos transaction');
    return {
      'rawPublicKey': rawPublicKey,
      'signature': signature,
      'transaction': transaction
    };
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'to_sign_message': to_sign_message,
      'rawPublicKey': rawPublicKey,
      'transaction': transaction
    };
  }
}
