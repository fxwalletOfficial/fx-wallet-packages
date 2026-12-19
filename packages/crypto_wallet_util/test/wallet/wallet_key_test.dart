import 'dart:typed_data';

import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:crypto_wallet_util/utils.dart' show EcdaSignature;
import 'package:test/test.dart';

void main() {
  const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
  final key = Uint8List(32)..last = 1;
  const ethAddress = '0x7e5f4552091a69125d5dfcb7b8c2659029395bdf';

  test('XRP preserves leading zero bytes in a raw secp256k1 key', () {
    final raw = XrpCoin.fromPrivateKey(key);
    final prefixed = XrpCoin.fromPrivateKey(Uint8List.fromList([0, ...key]));
    expect(raw.publicKey, prefixed.publicKey);
    expect(raw.address, 'rBgGZ9tc4him9KBzD8fKFiQz3fSZpaSwMH');
    expect(raw.address, prefixed.address);
    expect(raw.privateKey, hasLength(32));
    expect(prefixed.privateKey, hasLength(33));
  });

  test('XRP derives the same account when the first private key byte is zero', () async {
    final wallet = await XrpCoin.fromMnemonic(mnemonic, WalletSetting(bip44Path: "m/44'/144'/414'/0/0"));
    expect(wallet.privateKey.first, 0);
    expect(wallet.address, XrpCoin.fromPrivateKey(Uint8List.fromList([0, ...wallet.privateKey])).address);
  });

  test('XRP rejects invalid lengths and unknown prefixes', () {
    for (final invalid in [key.sublist(1), Uint8List.fromList([1, ...key]), Uint8List(34)]) {
      expect(() => XrpCoin.fromPrivateKey(invalid).publicKey, throwsArgumentError);
    }
  });

  test('ETH derives the address from the supplied compressed or uncompressed public key', () {
    final other = EthCoin.fromPrivateKey(Uint8List(32)..last = 2);
    final uncompressed = EcdaSignature.getUnCompressedPublicKey(key);
    for (final publicKey in [EcdaSignature.privateKeyToPublicKey(key), uncompressed, uncompressed.sublist(1)]) {
      expect(other.publicKeyToAddress(publicKey), ethAddress);
      expect(EthCoin().publicKeyToAddress(publicKey), ethAddress);
    }
    expect(() => other.publicKeyToAddress(Uint8List(32)), throwsArgumentError);
    expect(() => other.publicKeyToAddress(Uint8List(64)), throwsArgumentError);
  });

  test('ETH mnemonicToAddress uses the requested mnemonic without replacing the current wallet', () async {
    final wallet = EthCoin.fromPrivateKey(key);
    expect(await wallet.mnemonicToAddress(mnemonic), '0x9858effd232b4033e47d90003d41ec34ecaeda94');
    expect(wallet.address, ethAddress);
    expect((await EthCoin.fromMnemonic(mnemonic)).mnemonic, mnemonic);
  });

  test('a private key import has no mnemonic and owns its key bytes', () {
    final input = Uint8List.fromList(key);
    final wallet = EthCoin.fromPrivateKey(input);
    expect(wallet.mnemonic, isNull);
    input.fillRange(0, input.length, 0);
    expect(wallet.address, ethAddress);
    final exported = wallet.privateKey;
    exported.last = 2;
    expect(wallet.address, ethAddress);
  });
}
