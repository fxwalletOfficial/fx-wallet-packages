import 'package:test/test.dart';

import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';

/// Vectors computed independently with Python `bip_utils` (Bip44Coins.NANO)
/// for keys and addresses, and the `ed25519-blake2b` package for the signature.
void main() {
  const mnemonic =
      'edge defense waste choose enrich upon flee junk siren film clown finish luggage leader kid quick brick print evidence swap drill paddle truly occur';
  const privateKey =
      '13b4f22a0473da0e02da362856df37075c4d54ab2fa53aad7794ea3194702f0d';
  const address =
      'nano_3yyipbgtnd7183k61nkh5mxnt9wpsfhto95mksdqj6s7p45mwj9osai7asad';
  // The genesis open block hash, signed as a 32-byte message.
  const blockHash =
      '991cf190094c00f0b68e2e5f75f6bee95a2e0bd93ceaa4a6734db9f19b728948';
  const signature =
      '7009f7da4a7fb5d95d2b4bb11084c45bbfbb2ee136b7e0f021e9d71a1ce5b9dd00aea17d7be577eb1f52953decd60939086352486ac032b2407a2a514baa2c0c';

  group('nano', () {
    test('name resolves to the Nano wallet', () {
      expect(getWallet('nano'), Wallet.NANO);
      expect(supportCrypto(), contains('NANO'));
    });

    test('signature matches the reference Ed25519-Blake2b signer', () {
      final wallet = getPrivateKeyWallet('nano', privateKey);
      expect(wallet.sign(blockHash), signature);
      expect(wallet.verify(signature, blockHash), isTrue);
    });

    test('a signature over another hash, or from another key, is refused', () {
      final wallet = getPrivateKeyWallet('nano', privateKey);
      final other = '00${blockHash.substring(2)}';
      expect(wallet.verify(signature, other), isFalse);
      final flipped = '${signature.substring(0, 126)}0d';
      expect(wallet.verify(flipped, blockHash), isFalse);
      expect(wallet.verify('zz', blockHash), isFalse);
    });

    test('second account uses the next hardened index', () async {
      final wallet = await getMnemonicWallet(
        'nano',
        mnemonic,
        walletSetting: WalletSetting(bip44Path: "m/44'/165'/1'"),
      );
      expect(
        wallet.address,
        'nano_3zni7o8m4dq1aphffnaq5pwseh7rrzhkrz5mpr8bcm68n6u775pbk7csedam',
      );
    });

    test('address passes the Nano chain validator', () async {
      final wallet = await getMnemonicWallet('nano', mnemonic);
      expect(wallet.address, address);
      expect(dynamicToString(wallet.privateKey), privateKey);
      expect(AddressUtils.checkNanoAddress(wallet.address), isTrue);
    });

    test('a private key that is not 32 bytes is refused', () {
      expect(() => getPrivateKeyWallet('nano', '13b4f2'), throwsException);
    });
  });
}
