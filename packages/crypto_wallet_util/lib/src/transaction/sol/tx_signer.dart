import 'dart:typed_data';

import 'package:crypto_wallet_util/src/transaction/sol/tx_data.dart';
import 'package:crypto_wallet_util/src/transaction/sol/v2/crypto/nacl.dart' as nacl;
import 'package:crypto_wallet_util/src/transaction/sol/v2/crypto/pubkey.dart';
import 'package:crypto_wallet_util/src/transaction/sol/v2/messages/message.dart';
import 'package:crypto_wallet_util/src/transaction/sol/v2/transactions/transaction.dart';
import 'package:crypto_wallet_util/src/type/tx_signer_type.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';

/// Require [SolTxData] and wallet. 
class SolTxSigner extends TxSigner {
  @override
  final SolTxData txData;
  SolTxSigner(WalletType wallet, this.txData) : super(wallet: wallet);

  Pubkey get _signerKey {
    final bytes = wallet.publicKey;
    if (bytes.length != nacl.pubkeyLength) throw const FormatException('Invalid Solana public key length');
    return Pubkey.fromUint8List(bytes);
  }

  // Use temporary V2 transactions to validate signatures without changing the legacy payload.
  SolanaTransaction _parse(String message) => SolanaTransaction(message: Message.fromList(message.toUint8List()));

  Uint8List _signatureBytes(String? signature) {
    if (signature == null || strip0xHex(signature).length != nacl.signatureLength * 2) {
      throw const FormatException('Invalid Solana signature length');
    }
    return signature.toUint8List();
  }

  @override
  SolTxData sign() {
    final key = _signerKey;
    final transaction = txData.transaction;
    final init = txData.initTokenAddress;
    final tx = _parse(transaction);
    final initTx = init == null ? null : _parse(init);
    tx.signerIndex(key);
    initTx?.signerIndex(key);

    final signature = wallet.sign(transaction);
    tx.addSignature(key, _signatureBytes(signature));
    final initSignature = init == null ? null : wallet.sign(init);
    initTx?.addSignature(key, _signatureBytes(initSignature));

    txData.signature = signature;
    txData.initTokenAddressSignature = initSignature;
    txData.isSigned = true;
    return txData;
  }

  @override
  bool verify() {
    if (!txData.isSigned) return false;
    try {
      final key = _signerKey;
      _parse(txData.transaction).addSignature(key, _signatureBytes(txData.signature));
      final init = txData.initTokenAddress;
      if (init == null) return txData.initTokenAddressSignature == null;
      _parse(init).addSignature(key, _signatureBytes(txData.initTokenAddressSignature));
      return true;
    } on Exception {
      return false;
    } on ArgumentError {
      return false;
    }
  }
}
