import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/transaction/sol/v2/crypto/nacl.dart' as nacl;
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

  Pubkey get _signerKey {
    final bytes = wallet.publicKey;
    if (bytes.length != nacl.pubkeyLength) throw const FormatException('Invalid Solana public key length');
    return Pubkey.fromUint8List(bytes);
  }

  @override
  void sign() {
    final tx = txData.solanaTransaction;
    final key = _signerKey;
    tx.signerIndex(key);
    final message = hex.encode(tx.checkedMessage());
    final signature = Uint8List.fromList(hexToBytes(wallet.sign(message)));
    tx.addSignature(key, signature);
    txData.message = message;
    txData.signature = hex.encode(signature);
    txData.isSigned = true;
  }

  @override
  bool verify() {
    if (!txData.isSigned) return false;
    try {
      final tx = txData.solanaTransaction;
      final index = tx.signerIndex(_signerKey);
      final bytes = tx.checkedMessage();
      final slot = tx.signatures[index];
      return slot.any((byte) => byte != 0) && hex.encode(slot) == txData.signature && hex.encode(bytes) == txData.message;
    } on Exception {
      return false;
    } on ArgumentError {
      return false;
    }
  }
}
