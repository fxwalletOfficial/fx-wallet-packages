import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

void main() {
  // Public secp256k1 generator for the synthetic private scalar 1.
  const generator = '0279be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798';
  final digest = Uint8List(32)..last = 42;

  test('ECPair keeps the signing key paired with its cached public key', () {
    final input = Uint8List(32)..last = 1;
    final pair = ECPair.fromPrivateKey(input);
    expect(hex.encode(pair.publicKey!), generator);
    input.last = 2;
    expect(pair.privateKey!.last, 1);
    pair.privateKey!.fillRange(0, 32, 0);
    pair.publicKey!.fillRange(0, 33, 0);
    expect(hex.encode(pair.publicKey!), generator);
    expect(pair.verify(digest, pair.sign(digest)), isTrue);
  });

  test('ECPair owns the bytes returned by a custom random source', () {
    final buffer = Uint8List(32)..last = 1;
    final pair = ECPair.makeRandom(rng: (int _) => buffer);
    buffer.fillRange(0, buffer.length, 0);
    expect(hex.encode(pair.publicKey!), generator);
  });

  test('BIP32 keeps the signing key paired with its cached public key', () {
    final input = Uint8List(32)..last = 1;
    final node = BIP32.fromPrivateKey(input, Uint8List(32));
    expect(hex.encode(node.publicKey), generator);
    input.last = 2;
    expect(node.privateKey!.last, 1);
    node.privateKey!.fillRange(0, 32, 0);
    node.publicKey.fillRange(0, 33, 0);
    expect(hex.encode(node.publicKey), generator);
    expect(node.verify(digest, node.sign(digest)), isTrue);
  });

  test('public-only keys own their inputs and exports without creating a private key', () {
    final input = Uint8List.fromList(hex.decode(generator));
    final pair = ECPair.fromPublicKey(input);
    final node = BIP32.fromPublicKey(input, Uint8List(32));
    input.fillRange(0, input.length, 0);
    pair.publicKey!.last = 0;
    node.publicKey.last = 0;
    expect(hex.encode(pair.publicKey!), generator);
    expect(hex.encode(node.publicKey), generator);
    expect(pair.privateKey, isNull);
    expect(node.privateKey, isNull);
    expect(node.isNeutered(), isTrue);
  });

  test('BIP32 returns a copy of the decompressed public key', () {
    final node = BIP32.fromPrivateKey(Uint8List(32)..last = 1, Uint8List(32));
    final exported = node.decompressedPublicKey;
    expect(exported, hasLength(65));
    exported.first = 0;
    expect(node.decompressedPublicKey.first, 4);
  });

  test('BIP32 chain code buffers cannot change normal or hardened derivation', () {
    final input = Uint8List(32);
    final node = BIP32.fromPrivateKey(Uint8List(32)..last = 1, input);
    final watch = node.neutered();
    input.first = 1;
    node.chainCode.last = 2;
    watch.chainCode.first = 3;
    const child = 'xpub68kRiWLb7eDnNC9LExGYSNSnUSwVcAJPtGwrjxXUNjmDy4nnueimdooG5buT9i5Sqm3Lm4TM95vGDz2Dk8giAer6SRUjrYMRBEaWt5dBkgm';
    const hardened = 'xpub68kRiWLjTJkkaFEsAACzdHqA1AxzUjPSgPHmxBgcGicbLciYRLQua32pfR2zYG6kc3WzfrYfvvf1GUugQjUo93kCQ9CXnKRw1hRxgazpi7E';
    expect(node.derive(7).neutered().toBase58(), child);
    expect(watch.derive(7).toBase58(), child);
    expect(node.deriveHardened(7).neutered().toBase58(), hardened);
  });

  test('explicit chain code replacement copies the supplied buffer', () {
    final node = BIP32.fromPrivateKey(Uint8List(32)..last = 1, Uint8List(32));
    final replacement = Uint8List(32)..last = 7;
    node.chainCode = replacement;
    replacement.last = 0;
    expect(node.chainCode.last, 7);
  });
}
