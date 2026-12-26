import 'dart:typed_data';

import 'package:crypto_wallet_util/crypto_utils.dart' show DotCoin;
import 'package:ss58/ss58.dart' show Address;
import 'package:test/test.dart';

void main() {
  // Generated independently with SS58PRE, BLAKE2b and Base58 over synthetic bytes.
  final publicKey = Uint8List.fromList(List.generate(32, (i) => 128 + i));
  const polkadot = '13uVbu6q2a3Qw3iXjEHrZZU4kcRACV6jHDGdq8W9N3dbdp2y';
  const substrate = '5EyCTZqmAnmwVWi1mbErRQdutzRWWBYbCiY9fqWnoxc5TCog';

  test('DOT and Asset Hub Polkadot use the same default SS58 prefix', () {
    expect(DotCoin().publicKeyToAddress(publicKey), polkadot);
    final decoded = Address.decode(polkadot);
    expect(decoded.prefix, 0);
    expect(decoded.pubkey, publicKey);
  });

  test('an explicit Substrate prefix survives encoding and decoding', () {
    expect(DotCoin().publicKeyToAddress(publicKey, prefix: 42), substrate);
    final decoded = Address.decode(substrate);
    expect(decoded.prefix, 42);
    expect(decoded.pubkey, publicKey);
  });

  test('decoding preserves leading zero bytes', () {
    final bytes = Uint8List.fromList(List.generate(32, (i) => i));
    const address = '11JNArUumxYJcSQpbuxuroRZtcSMVLcy5WbYGt14SRkztH';
    expect(DotCoin().publicKeyToAddress(bytes), address);
    expect(Address.decode(address).pubkey, bytes);
  });

  test('decoding rejects a changed checksum', () {
    expect(() => Address.decode('${polkadot.substring(0, polkadot.length - 1)}z'), throwsA(isA<Exception>()));
  });
}
