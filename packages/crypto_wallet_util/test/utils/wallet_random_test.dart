import 'dart:math';
import 'dart:typed_data';

import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:crypto_wallet_util/src/forked_lib/tweetnacl-dart/src/tweetnacl_base.dart' show TweetNaclFast;
import 'package:crypto_wallet_util/src/utils/random_bytes.dart';
import 'package:test/test.dart';

class _MaxRandom implements Random {
  @override
  int nextInt(int max) => max - 1;

  @override
  bool nextBool() => throw UnsupportedError('Unexpected nextBool');

  @override
  double nextDouble() => throw UnsupportedError('Unexpected nextDouble');
}

void main() {
  test('wallet entropy includes the full byte range', () {
    expect(randomBytes(32, _MaxRandom()), List.filled(32, 255));
  });

  test('BIP39 rejects invalid strengths before allocating entropy, even without assertions', () {
    for (final strength in [-32, 0, 96, 127, 129, 135, 257, 288]) {
      expect(() => BIP39.generateMnemonic(strength: strength), throwsArgumentError, reason: 'strength=$strength');
    }
  });

  test('BIP39 preserves all supported entropy sizes', () {
    for (final strength in [128, 160, 192, 224, 256]) {
      final words = BIP39.generateMnemonic(strength: strength);
      expect(BIP39.mnemonicToEntropy(words), hasLength(strength ~/ 4));
    }
  });

  test('ECPair requests a 32-byte scalar and rejects a wrong-sized buffer', () {
    final pair = ECPair.makeRandom(rng: (int size) {
      expect(size, 32);
      return Uint8List(size)..last = 255;
    });
    expect(pair.privateKey!.last, 255);
    expect(() => ECPair.makeRandom(rng: (int size) => Uint8List(size - 1)), throwsArgumentError);
  });

  test('TweetNaCl fills the tail of partial words and respects the requested length', () {
    final original = TweetNaclFast.jrandom;
    addTearDown(() => TweetNaclFast.jrandom = original);
    TweetNaclFast.jrandom = _MaxRandom();
    expect(() => TweetNaclFast.randombytes_array_len(Uint8List(4), -1), throwsRangeError);
    expect(() => TweetNaclFast.randombytes_array_len(Uint8List(4), 5), throwsRangeError);
    for (final length in [0, 1, 2, 3, 4, 5, 6, 7, 9, 13, 24, 32]) {
      final output = Uint8List(length + 1);
      TweetNaclFast.randombytes_array_len(output, length);
      expect(output, [...List.filled(length, 255), 0], reason: 'length=$length');
    }
  });
}
