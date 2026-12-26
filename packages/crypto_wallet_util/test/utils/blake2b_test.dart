import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:crypto_wallet_util/crypto_utils.dart' show HNSChain, HnsCoin;
import 'package:crypto_wallet_util/src/forked_lib/bitcoin_flutter/bitcoin_flutter.dart' as btc;
import 'package:crypto_wallet_util/src/forked_lib/bitcoin_flutter/src/utils/blake2b.dart' as legacy;
import 'package:crypto_wallet_util/utils.dart' show Blake2b;
import 'package:test/test.dart';

void main() {
  // Python hashlib.blake2b(bytes(i % 256 for i in range(length)), digest_size=size, person=person.encode()).
  const vectors = [
    (0, 32, '', '0e5751c026e543b2e8ab2eb06099daa1d1e5df47778f7787faab45cdf12fe3a8'),
    (1, 1, '', 'a1'),
    (127, 4, '', 'fb77425d'),
    (128, 20, '', 'e6992372ab022447b34f6d6032fbab707a11adef'),
    (129, 32, '', 'f7f3c46ba2564ff4c4c162da1f5b605f9f1c4aa6a20652a9f9a337c1a2f5b9c9'),
    (256, 32, 'ckb-default-hash', '0f9a83f5f3dfe46d5948ffe0cf03f4da98763042d87913da182e78f64eef31dc'),
    (257, 64, '', 'd8bfe068de0b4f9fa876a3f8024eb9f7b0029fd5dcf251199e065cee89e1a282'
        'c8dbf0442f2ade7294ac1c6be19b388dc990c34d8cb79f5f10c54fa813834fda'),
  ];
  for (final (length, size, person, expected) in vectors) {
    final frame = Uint8List.fromList([0xaa, for (var i = 0; i < length; i++) i & 255, 0xbb]);
    final input = Uint8List.sublistView(frame, 1, length + 1);
    test('BLAKE2b $length bytes to $size bytes in one call', () {
      expect(hex.encode(Blake2b.getBlake2bHash(input, size: size, personalization: person)), expected);
    });
    test('BLAKE2b $length bytes to $size bytes with offsets and reset', () {
      final digest = Blake2b(digestSize: size, personalization: person);
      final split = length ~/ 2;
      digest.update(frame, 1, split);
      digest.update(frame, 1 + split, length - split);
      expect(hex.encode(digest.doFinal()), expected);
      digest.defaultUpdate(input);
      expect(hex.encode(digest.doFinal()), expected);
    });
  }

  test('BLAKE2b checks the UTF-8 byte length of the personalization', () {
    expect(() => Blake2b(personalization: '€' * 16), throwsException);
    expect(() => Blake2b.getBlake2bHash(Uint8List(0), personalization: 'short'), throwsException);
  });

  test('the Bitcoin fork retains keyed hashing and treats an empty key as unkeyed', () {
    final input = Uint8List.fromList(List.generate(128, (index) => index));
    final key = Uint8List.sublistView(input, 0, 32);
    expect(hex.encode(legacy.Blake2b.digest(input, 20, key: key)), 'c18a7f04599d0686a1e1b3fadc3c7f9adf907031');
    expect(hex.encode(legacy.Blake2b.digest(input, 20, key: Uint8List(0))), 'e6992372ab022447b34f6d6032fbab707a11adef');
  });

  test('HNS wallet and HD payment addresses match BLAKE2b-160 and Bech32 on both networks', () {
    final key = Uint8List.fromList(hex.decode('03a437e8f5e82fbbbfc1c3c6eb7d34c4af6d2cf945e0ccef3fa910c00f20431df7'));
    expect(hex.encode(Blake2b.getBlake2bHash(key, size: 20)), '28cfb56116cac7406a0f45def25b785a28862719');
    for (final (setting, address) in [
      (HNSChain().mainnet, 'hs1q9r8m2cgketr5q6s0gh00ykmctg5gvfce4yqdyf'),
      (HNSChain().testnet, 'rs1q9r8m2cgketr5q6s0gh00ykmctg5gvfcek77wym'),
    ]) {
      expect(HnsCoin(setting: setting).publicKeyToAddress(key), address);
      expect(btc.P2PKH(data: btc.PaymentData(pubkey: key), network: setting.networkType).addressInBlake2b, address);
    }
  });
}
