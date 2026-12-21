import 'dart:typed_data';

import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

void main() {
  // Synthetic scalar 1. The two addresses were computed independently in Node.js.
  final key = '1'.padLeft(64, '0');
  const mainnetAddress = 'f1wcuzrs736zqzbbjjdgl2wvyyufuk4pefbymzf2i';
  const testnetAddress = 't1wcuzrs736zqzbbjjdgl2wvyyufuk4pefbymzf2i';
  const names = ['fil', 'FIL', 'Fil', 'fIL'];
  final fil = getChainConfig('fil');

  for (final name in names) {
    test('$name private key import defaults to a valid Filecoin mainnet address', () {
      final wallet = getPrivateKeyWallet(name, key);
      expect(wallet.address, mainnetAddress);
      expect(AddressUtils.checkAddressValid(wallet.address, getChainConfig(name).mainnet), isTrue);
      expect(AddressUtils.checkAddressValid(wallet.address, fil.testnet), isFalse);
    });
  }

  test('explicit Filecoin network settings take precedence for every spelling', () {
    for (final name in names) {
      final mainnet = getPrivateKeyWallet(name, key, walletSetting: fil.mainnet) as FileCoin;
      final testnet = getPrivateKeyWallet(name, key, walletSetting: fil.testnet) as FileCoin;
      expect(mainnet.setting, same(fil.mainnet));
      expect(testnet.setting, same(fil.testnet));
      expect(mainnet.address, mainnetAddress);
      expect(testnet.address, testnetAddress);
      expect(testnet.publicKey, mainnet.publicKey);
      expect(AddressUtils.checkAddressValid(testnet.address, fil.testnet), isTrue);
      expect(AddressUtils.checkAddressValid(testnet.address, fil.mainnet), isFalse);
    }
  });

  test('direct Filecoin initialization defaults to mainnet and copies the private key', () {
    final bytes = Uint8List(32)..last = 1;
    final wallet = FileCoin()..initFromPrivateKey(bytes);
    bytes.last = 2;
    expect(wallet.address, mainnetAddress);
    expect(wallet.mnemonic, isNull);
  });

  for (final name in ['fil', 'fiL', 'fIl', 'fIL', 'Fil', 'FiL', 'FIl', 'FIL']) {
    for (final testnet in [false, true]) {
      test('$name ${testnet ? 'testnet' : 'mainnet'} private key import agrees across all three entry points', () {
        final config = getChainConfig(name);
        final setting = testnet ? config.testnet : config.mainnet;
        final otherNetwork = testnet ? config.mainnet : config.testnet;
        final originalPrefix = setting.prefix;
        final direct = FileCoin(setting: setting)..initFromPrivateKey(Uint8List(32)..last = 1);
        final factory = FileCoin.fromPrivateKey(key, setting);
        final wallet = getPrivateKeyWallet(name, key, walletSetting: setting) as FileCoin;

        for (final imported in [direct, factory, wallet]) {
          expect(imported.setting, same(setting));
          expect(imported.publicKey, direct.publicKey);
          final address = imported.address;
          expect(address, testnet ? testnetAddress : mainnetAddress);
          expect(AddressUtils.checkAddressValid(address, setting), isTrue);
          expect(AddressUtils.checkAddressValid(address, otherNetwork), isFalse);
        }
        expect(setting.prefix, originalPrefix);
      });
    }
  }

  for (final name in ['fil', 'FIL', 'FiL']) {
    for (final testnet in [false, true]) {
      test('$name ${testnet ? 'testnet' : 'mainnet'} restores its network after clearing a prefix override', () {
        final config = name == 'fil' ? FILChain() : getChainConfig(name);
        final setting = testnet ? config.testnet : config.mainnet;
        final expected = testnet ? testnetAddress : mainnetAddress;
        final other = testnet ? mainnetAddress : testnetAddress;
        final wallet = getPrivateKeyWallet(name, key, walletSetting: setting);
        expect(wallet.address, expected);
        setting.prefix = testnet ? FILECOIN_PREFIX_MAINNET : FILECOIN_PREFIX_TESTNET;
        expect(wallet.address, other);
        setting.prefix = '';
        expect(wallet.address, expected);
        expect(FileCoin.fromPrivateKey(key, setting).address, expected);
        expect((FileCoin(setting: setting)..initFromPrivateKey(Uint8List(32)..last = 1)).address, expected);
        for (final check in [AddressUtils.checkAddressValid, AddressUtils.checkFilecoinAddress]) {
          expect(check(expected, setting), isTrue);
          expect(check(other, setting), isFalse);
          const delegated = '410fnoxwr77ghbwugw5g2jjstezrezhbi62cdqsv4ua';
          expect(check('f$delegated', setting), !testnet);
          expect(check('t$delegated', setting), testnet);
        }
        expect(setting.prefix, isEmpty);
      });
    }
  }

  test('an explicit prefix wins over the network of the fallback configuration', () {
    final setting = getChainConfig('FIL').mainnet..prefix = FILECOIN_PREFIX_TESTNET;
    final direct = FileCoin(setting: setting)..initFromPrivateKey(Uint8List(32)..last = 1);
    expect(direct.address, testnetAddress);
    final wallet = getPrivateKeyWallet('FIL', key, walletSetting: setting) as FileCoin;
    expect(wallet.setting, same(setting));
    expect(wallet.address, testnetAddress);
  });

  test('FIL private key import preserves a custom path and testnet prefix', () {
    final setting = WalletSetting(bip44Path: "m/44'/461'/0'/0/7", prefix: FILECOIN_PREFIX_TESTNET);
    final wallet = getPrivateKeyWallet('FIL', key, walletSetting: setting) as FileCoin;
    expect(wallet.setting, same(setting));
    expect(setting.bip44Path, "m/44'/461'/0'/0/7");
    expect(wallet.address, testnetAddress);
  });

  test('private key import leaves the existing FIL mnemonic derivation unchanged', () async {
    const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
    expect((await getMnemonicWallet('fil', mnemonic)).address, 'f1qode47ievxlxzk6z2viuovedabmn3tq6t57uqhq');
    const originalAddress = 'fq5uckhvekgw2zedr76sckv2mpcer4c5he7bboa';
    final wallet = await restoreLegacyMnemonicWallet('FIL', mnemonic, expectedAddress: originalAddress);
    expect(wallet.address, originalAddress);
    expect(() => wallet.initFromPrivateKey(Uint8List(32)..last = 1), throwsA(isA<Error>()));
    expect(wallet.address, originalAddress);
    expect(wallet.mnemonic, mnemonic);
  });
}
