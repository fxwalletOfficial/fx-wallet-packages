import 'dart:typed_data';

import 'package:secp256k1_ecdsa/secp256k1.dart';

import 'package:crypto_wallet_util/src/utils/hex.dart';

/// FIL appends a recovery byte to r || s. ICP Plug uses only r || s.
bool verifyCompactSignature(Uint8List publicKey, String signature, String message, {required bool withRecovery}) {
  if (strip0xHex(signature).length != (withRecovery ? 130 : 128)) return false;
  try {
    final bytes = Uint8List.fromList(hexToBytes(signature));
    if (withRecovery && bytes.last > 1) return false;
    final parsed = Signature.fromCompactBytes(bytes);
    final key = PublicKey(publicKey);
    final digest = dynamicToUint8List(message);
    if (!key.verify(parsed, digest)) return false;
    // Compact verification checks r and s only.
    return !withRecovery || parsed.recoverPublicKey(digest).toHex() == key.toHex();
  } on Exception {
    return false;
  } on ArgumentError {
    return false;
  }
}
