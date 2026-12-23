import 'dart:typed_data';

import 'package:crypto_wallet_util/src/wallets/sui.dart';

import '../ed25519_transfer.dart';
import 'transfer.dart';

/// [SuiTxData] requires [messageToSign], [fee], [feeRefund]
/// [messageToSign] is the parameter to be signed.
class SuiTxData extends Ed25519TransferData {
  MessageToSign messageToSign;
  String fee;
  String feeRefund;
  String get publickey => signingPublicKey ?? '';
  set publickey(String value) => signingPublicKey = value;

  SuiTxData(this.messageToSign, this.fee, this.feeRefund, {super.network});

  SuiTxData.fromMessage(Map<String, dynamic> json, {AccountTransferNetwork network = AccountTransferNetwork.mainnet})
      : this(MessageToSign.fromJson(json), '', '', network: network);

  factory SuiTxData.fromJson(Map<String, dynamic> json, {AccountTransferNetwork network = AccountTransferNetwork.mainnet}) {
    return SuiTxData(
      MessageToSign.fromJson(json['messageToSign']),
      json['fee'].toString(),
      json['fee_refund'].toString(),
      network: network,
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'messageToSign': messageToSign.toJson(),
      'fee': fee,
      'fee_refund': feeRefund,
    };
  }

  @override
  String get rawTransaction => messageToSign.txByte;

  @override
  String get signingMessage => messageToSign.transaction;

  @override
  AccountTransfer get transfer => decodeSuiTransfer(rawTransaction, signingMessage, network);

  @override
  String addressOf(Uint8List key) => SuiCoin().publicKeyToAddress(key);

  @override
  Map<String, dynamic> toBroadcast() {
    if (!hasValidSignature) throw StateError('Invalid or unsigned Sui transaction');
    return {
      'tx': {
        'tx_bytes': messageToSign.txByte,
        'publicKey': publickey,
        'signature': signature
      }
    };
  }
}

class MessageToSign {
  String transaction;
  String txByte;

  MessageToSign({required this.transaction, required this.txByte});

  factory MessageToSign.fromJson(Map<String, dynamic> json) {
    return MessageToSign(
      transaction: json['transaction'],
      txByte: json['tx_byte'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'transaction': transaction,
      'tx_byte': txByte,
    };
  }
}
