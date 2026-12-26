import 'dart:convert';

import 'package:crypto_wallet_util/src/transaction/sc/signing.dart';
import 'package:crypto_wallet_util/src/transaction/sc/tx_data.dart';
import 'package:crypto_wallet_util/src/type/tx_signer_type.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/hex.dart';
import 'package:crypto_wallet_util/src/wallets/sc.dart';

class ScTxSigner extends TxSigner {
  @override
  final ScTxData txData;

  ScTxSigner(WalletType wallet, this.txData) : super(wallet: wallet);

  @override
  ScTxData sign() => signScTransaction(wallet, txData, 'SC');

  @override
  bool verify() {
    if (wallet is! SiaCoin || !txData.matchesSignedTransaction) return false;
    final inputs = txData.transaction['siacoinInputs'] as List;
    for (var i = 0; i < inputs.length; i++) {
      final signature = inputs[i]['satisfiedPolicy']['signatures'][0] as String;
      if (!wallet.verify(base64.encode(hexToBytes(signature)), txData.toSign[i])) return false;
    }
    return true;
  }
}
