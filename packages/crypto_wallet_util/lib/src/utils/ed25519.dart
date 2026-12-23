import 'package:blockchain_utils/blockchain_utils.dart' show Ed25519Utils;
import 'package:pinenacl/ed25519.dart';

import 'package:crypto_wallet_util/src/utils/utils.dart';

/// Provide ED25519 [sign] and [verify].
class ED25519 {
  static Uint8List privateKeyToPublicKey(Uint8List privateKey) {
    SigningKey keyPair = SigningKey.fromSeed(privateKey);
    return Uint8List.fromList(keyPair.publicKey);
  }

  static Uint8List sign(Uint8List privateKey, dynamic message) {
    SigningKey keyPair = SigningKey.fromSeed(privateKey);
    SignedMessage signedMessage = keyPair.sign(dynamicToUint8List(message));
    return Uint8List.fromList(signedMessage.signature);
  }

  static bool verify(Uint8List publicKey, dynamic signature, dynamic message) {
    if (publicKey.length != VerifyKey.keyLength) return false;
    try {
      // Accept a detached signature only. SignedMessage also accepts a trailing message.
      final Uint8List bytes;
      if (signature is String) {
        if (strip0xHex(signature).length != Signature.signatureLength * 2) return false;
        bytes = Uint8List.fromList(hexToBytes(signature));
      } else if (signature is List<int>) {
        if (signature.length != Signature.signatureLength || signature.any((byte) => byte < 0 || byte > 255)) return false;
        bytes = Uint8List.fromList(signature);
      } else {
        return false;
      }
      if (!Ed25519Utils.scCheck(bytes.sublist(32))) return false;
      return VerifyKey(publicKey).verify(signature: Signature(bytes), message: dynamicToUint8List(message));
    } on Exception {
      return false;
    } on ArgumentError {
      return false;
    }
  }
}
