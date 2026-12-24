import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/utils/ed25519.dart';

import 'account_transfer.dart';

export 'account_transfer.dart';

abstract class Ed25519TransferData extends AccountTransferData {
  Ed25519TransferData({super.network});

  // ALGO and NEAR include the signing public key in the transaction.
  @override
  bool verifySignature(String value, {String? publicKey}) {
    try {
      final facts = transfer;
      final key = publicKey ?? facts.senderPublicKey;
      if (key == null || key.length != 64 || value.length != 128) return false;
      final bytes = Uint8List.fromList(hex.decode(key));
      // ED25519.verify owns detached signature length and canonical scalar checks.
      return addressOf(bytes) == facts.sender && ED25519.verify(bytes, value, Uint8List.fromList(hex.decode(signingMessage)));
    } catch (_) {
      return false;
    }
  }
}

abstract class Ed25519TransferSigner<T extends Ed25519TransferData> extends AccountTransferSigner<T> {
  Ed25519TransferSigner(super.wallet, super.txData);
}
