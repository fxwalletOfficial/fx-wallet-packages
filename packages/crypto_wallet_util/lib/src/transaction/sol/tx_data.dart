import 'dart:typed_data';

import 'package:crypto_wallet_util/src/transaction/sol/signer_key.dart';
import 'package:crypto_wallet_util/src/transaction/sol/v2/crypto/nacl.dart' as nacl;
import 'package:crypto_wallet_util/src/transaction/sol/v2/crypto/pubkey.dart';
import 'package:crypto_wallet_util/src/transaction/sol/v2/messages/message.dart';
import 'package:crypto_wallet_util/src/transaction/sol/v2/transactions/transaction.dart';
import 'package:crypto_wallet_util/src/type/tx_data_type.dart';
import 'package:crypto_wallet_util/src/type/tx_signer_type.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';

part 'tx_signer.dart';

typedef _SolSigningRequest = ({
  String transaction,
  String? initTokenAddress,
  String blockhash,
  String lastValidBlockHeight,
  double fee,
});

/// [SolTxData] requires [initTokenAddress], [transaction], [blockhash], [lastValidBlockHeight], [fee]
/// [transaction] is the parameter to be signed.
class SolTxData extends TxData {
  String? initTokenAddress;
  String? initTokenAddressSignature;
  String transaction;
  String blockhash;
  String lastValidBlockHeight;
  double fee;

  (_SolSigningRequest, String, String?)? _signed;

  // Only the blockhash is in the messages. Keep the quoted height and fee unchanged through export.
  _SolSigningRequest get _signingRequest => (
    transaction: transaction,
    initTokenAddress: initTokenAddress,
    blockhash: blockhash,
    lastValidBlockHeight: lastValidBlockHeight,
    fee: fee,
  );

  bool get _matchesSignedTransaction => isSigned && _signed == (_signingRequest, signature, initTokenAddressSignature);

  SolTxData({
    required this.initTokenAddress,
    required this.transaction,
    required this.blockhash,
    required this.lastValidBlockHeight,
    required this.fee,
  });

  factory SolTxData.fromJson(Map<String, dynamic> json) {
    return SolTxData(
      initTokenAddress: json['messageToSign']['initTokenAddress'],
      transaction: json['messageToSign']['transaction'],
      blockhash: json['messageToSign']['blockhash'],
      lastValidBlockHeight: json['messageToSign']['lastValidBlockHeight'],
      fee: json['fee'].toDouble(),
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'messageToSign': {
        'initTokenAddress': initTokenAddress,
        'transaction': transaction,
        'blockhash': blockhash,
        'lastValidBlockHeight': lastValidBlockHeight,
      },
      'fee': fee,
    };
  }

  @override
  Map<String, dynamic> toBroadcast() {
    if (!_matchesSignedTransaction) return {};
    return {
      'messageToSign': {
        'initTokenAddress': initTokenAddressSignature,
        'transaction': signature,
        'blockhash': blockhash,
        'lastValidBlockHeight': lastValidBlockHeight,
      },
      'fee': fee,
    };
  }
}
