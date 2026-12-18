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

  test('network settings looked up with mixed-case FIL retain their network without mutation', () {
    for (final name in ['FIL', 'Fil', 'fIL']) {
      final config = getChainConfig(name);
      final mainnet = getPrivateKeyWallet(name, key, walletSetting: config.mainnet) as FileCoin;
      final testnet = getPrivateKeyWallet(name, key, walletSetting: config.testnet) as FileCoin;
      expect(mainnet.address, mainnetAddress);
      expect(testnet.address, testnetAddress);
      expect(AddressUtils.checkAddressValid(mainnet.address, config.mainnet), isTrue);
      expect(AddressUtils.checkAddressValid(testnet.address, config.testnet), isTrue);
      expect(AddressUtils.checkAddressValid(mainnet.address, config.testnet), isFalse);
      expect(AddressUtils.checkAddressValid(testnet.address, config.mainnet), isFalse);
      expect(mainnet.setting, same(config.mainnet));
      expect(testnet.setting, same(config.testnet));
      expect(config.mainnet.prefix, isEmpty);
      expect(config.testnet.prefix, isEmpty);
    }
  });

  test('an explicit prefix wins over the network of the fallback configuration', () {
    final setting = getChainConfig('FIL').mainnet..prefix = FILECOIN_PREFIX_TESTNET;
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
    expect((await getMnemonicWallet('FIL', mnemonic)).address, 'fq5uckhvekgw2zedr76sckv2mpcer4c5he7bboa');
  });
}
