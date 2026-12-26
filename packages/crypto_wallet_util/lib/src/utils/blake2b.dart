import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/digests/blake2b.dart';

/// BLAKE2b with the digest size specified in bytes.
class Blake2b {
  static Uint8List getBlake2bHash(Uint8List input, {int size = 32, String personalization = ''}) {
    final digest = Blake2b(digestSize: size, personalization: personalization);
    digest.defaultUpdate(input);
    return digest.doFinal();
  }

  late Blake2bDigest blake2bDigest;
  Blake2b({int digestSize = 32, String personalization = ''}) {
    final bytes = personalization.isEmpty ? null : utf8.encode(personalization);
    if (bytes != null && bytes.length != 16) throw Exception('personalization length must be exactly 16 bytes');
    blake2bDigest = Blake2bDigest(digestSize: digestSize, personalization: bytes);
  }

  defaultUpdate(Uint8List hash) {
    blake2bDigest.update(hash, 0, hash.length);
  }

  update(Uint8List hash, int offset, int length) {
    blake2bDigest.update(hash, offset, length);
  }

  Uint8List doFinal() {
    final array = Uint8List(blake2bDigest.digestSize);
    blake2bDigest.doFinal(array, 0);
    return array;
  }
}
