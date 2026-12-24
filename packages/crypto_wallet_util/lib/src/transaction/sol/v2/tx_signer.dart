import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/transaction/sol/signer_key.dart';
import 'package:crypto_wallet_util/src/transaction/sol/v2/crypto/pubkey.dart';
import 'package:crypto_wallet_util/src/transaction/sol/v2/tx_data.dart';
import 'package:crypto_wallet_util/src/type/tx_signer_type.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart' show hexToBytes;

/// Provide another way to sign sol message.
class SolTxSignerV2 extends TxSigner {
  @override
  final SolTxDataV2 txData;
  SolTxSignerV2(WalletType wallet, this.txData) : super(wallet: wallet);

  ({Pubkey key, int index, Uint8List bytes}) _checkedMessage() {
    final tx = txData.solanaTransaction;
    final key = solSignerKey(wallet);
    final index = tx.signerIndex(key);
    return (key: key, index: index, bytes: tx.checkedMessage());
  }

  @override
  bool checkTxData() {
    try {
      _checkedMessage();
      return true;
    } on Exception {
      return false;
    } on ArgumentError {
      return false;
    }
  }

  @override
  void sign() {
    final checked = _checkedMessage();
    final message = hex.encode(checked.bytes);
    final signature = Uint8List.fromList(hexToBytes(wallet.sign(message)));
    txData.solanaTransaction.addSignature(checked.key, signature);
    txData.message = message;
    txData.signature = hex.encode(signature);
    txData.isSigned = true;
  }

  @override
  bool verify() {
    if (!txData.isSigned) return false;
    try {
      final checked = _checkedMessage();
      final slot = txData.solanaTransaction.signatures[checked.index];
      return slot.any((byte) => byte != 0) && hex.encode(slot) == txData.signature && hex.encode(checked.bytes) == txData.message;
    } on Exception {
      return false;
    } on ArgumentError {
      return false;
    }
  }
}
