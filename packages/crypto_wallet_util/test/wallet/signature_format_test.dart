import 'dart:typed_data';

import 'package:crypto_wallet_util/utils.dart';
import 'package:crypto_wallet_util/wallets.dart';
import 'package:test/test.dart';

void main() {
  final seed = Uint8List.fromList(List.filled(32, 7));
  final digest = '42' * 32;

  test('Ed25519 accepts detached signatures only, with no truncation or padding', () {
    final key = ED25519.privateKeyToPublicKey(seed);
    final bytes = ED25519.sign(seed, digest);
    final hex = dynamicToString(bytes);
    expect(ED25519.verify(key, bytes, digest), isTrue);
    expect(ED25519.verify(key, '0x$hex', digest), isTrue);
    expect(ED25519.verify(key, [...bytes, 0], digest), isFalse);
    expect(ED25519.verify(key, '${hex}00', digest), isFalse);
    expect(ED25519.verify(key, bytes.sublist(1), digest), isFalse);
    expect(ED25519.verify(key, hex.substring(1), digest), isFalse);
    expect(ED25519.verify(key, [bytes.first + 256, ...bytes.skip(1)], digest), isFalse);
    expect(ED25519.verify(key.sublist(1), bytes, digest), isFalse);
    expect(ED25519.verify(key, 'zz' * 64, digest), isFalse);
    expect(ED25519.verify(key, hex, '43' * 32), isFalse);
    expect(ED25519.verify(key, [...bytes.take(32), ...List.filled(32, 255)], digest), isFalse);
  });

  test('FIL checks the recovery byte against the signing account', () {
    final wallet = FileCoin.fromPrivateKey(seed);
    final signature = wallet.sign(digest);
    final compact = signature.substring(0, 128);
    final recovery = signature.substring(128);
    expect(wallet.verify(signature, digest), isTrue);
    expect(wallet.verify('0x$signature', digest), isTrue);
    expect(wallet.verify(compact, digest), isFalse);
    expect(wallet.verify(signature.substring(1), digest), isFalse);
    expect(wallet.verify('$compact${recovery == '00' ? '01' : '00'}', digest), isFalse);
    expect(wallet.verify('${compact}02', digest), isFalse);
    expect(wallet.verify('${compact}ff', digest), isFalse);
    expect(wallet.verify('${signature}00', digest), isFalse);
    expect(wallet.verify('00' * 65, digest), isFalse);
    expect(wallet.verify('ff' * 65, digest), isFalse);
    expect(wallet.verify('zz' * 65, digest), isFalse);
    expect(wallet.verify(signature, '43' * 32), isFalse);
  });

  for (final type in IcpWalletType.values) {
    test('ICP ${type.name} requires exactly 64 signature bytes', () {
      final wallet = IcpCoin.fromPrivateKey(seed, null, type);
      final signature = wallet.sign(digest);
      expect(wallet.verify(signature, digest), isTrue);
      expect(wallet.verify('0x$signature', digest), isTrue);
      expect(wallet.verify('${signature}00', digest), isFalse);
      expect(wallet.verify(signature.substring(1), digest), isFalse);
      expect(wallet.verify(signature.substring(2), digest), isFalse);
      expect(wallet.verify('00' * 64, digest), isFalse);
      expect(wallet.verify('ff' * 64, digest), isFalse);
      expect(wallet.verify('zz' * 64, digest), isFalse);
      expect(wallet.verify(signature, '43' * 32), isFalse);
    });
  }
}
