import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:crypto_wallet_util/src/config/chain/chain_configs.dart' show createWalletConfig;
import 'package:test/test.dart';

void main() {
  final bytes = Uint8List(32)..last = 1;
  final key = hex.encode(bytes);
  final samples = jsonDecode(File('test/address/data/address.json').readAsStringSync())['example'] as List;
  final bitcoin = samples.singleWhere((row) => row['name'] == 'btc')['address'] as List;
  final cashAddr = samples.singleWhere((row) => row['name'] == 'bch')['address'].first as String;

  for (final name in ['btc', 'taproot']) {
    test('default $name wallets accept Bitcoin samples and reject BCH CashAddr', () {
      final taproot = name == 'taproot';
      final direct = BtcCoin(isTaproot: taproot)..initFromPrivateKey(bytes);
      final factory = BtcCoin.fromPrivateKey(key, null, taproot);
      final named = getPrivateKeyWallet(name, key) as BtcCoin;
      expect(AddressUtils.checkAddressValid(cashAddr, BCHChain().mainnet), isTrue);
      for (final wallet in [direct, factory, named]) {
        final setting = wallet.setting!;
        expect(wallet.address, named.address);
        expect(AddressUtils.checkAddressValid(wallet.address, setting), isTrue);
        for (final address in bitcoin) {
          expect(AddressUtils.checkAddressValid(address, setting), isTrue, reason: address);
        }
        expect(AddressUtils.checkAddressValid(cashAddr, setting), isFalse);
      }
    });
  }

  test('BTC network changes do not redirect a restored, existing or future mnemonic account', () async {
    final words = BIP39.entropyToMnemonic('00' * 16);
    const address = '1LqBGSKuX5yYUonjxT5qGfpUsXKYYWeabA';
    final first = await getMnemonicWallet('btc', words) as BtcCoin;
    final peer = await getMnemonicWallet('BTC', words) as BtcCoin;
    final restored = await restoreLegacyMnemonicWallet('btc', words, expectedAddress: address) as BtcCoin;
    final mainnet = getChainConfig('btc').mainnet;
    final original = mainnet.networkType!;
    final version = original.bip32.public;
    addTearDown(() {
      mainnet.networkType = original;
      original.bip32.public = version;
    });

    final testnet = BTCChain().testnet.networkType!;
    first.setting!.networkType!.bip32.public = testnet.bip32.public;
    first.setting!.networkType = testnet;
    expect(first.address, isNot(address));
    expect(peer.address, address);
    expect(restored.address, address);
    expect((await getMnemonicWallet('btc', words)).address, address);
    expect(AddressUtils.checkAddressValid(address, mainnet), isTrue);
    for (final setting in [mainnet, peer.setting!, restored.setting!]) {
      expect(setting.networkType!.bip32.public, version);
    }
  });

  test('Cosmos private key defaults are local and explicit settings stay live', () {
    final first = getPrivateKeyWallet('atom', key) as Cosmos;
    final peer = getPrivateKeyWallet('atom', key) as Cosmos;
    final explicit = getPrivateKeyWallet('atom', key, walletSetting: first.setting) as Cosmos;
    final original = first.address;
    final registry = getChainConfig('atom').mainnet;
    final prefix = registry.prefix;
    addTearDown(() => registry.prefix = prefix);
    first.setting!.prefix = SEI_PREFIX;
    expect(first.address, startsWith('sei1'));
    expect(explicit.setting, same(first.setting));
    expect(explicit.address, first.address);
    expect(peer.address, original);
    expect(registry.prefix, ATOM_PREFIX);
  });

  // Public zero-entropy BIP39 and scalar-1 fixtures checked against 2.2.0.
  test('BTC imports snapshot the configured network and nested BIP32 versions', () async {
    final words = BIP39.entropyToMnemonic('00' * 16);
    const expected = 'n1M8ZVQtL7QoFvGMg24D6b2ojWvFXCGpoS';
    final registered = getChainConfig('btc').mainnet;
    final original = registered.networkType;
    addTearDown(() => registered.networkType = original);
    final network = BTCChain().testnet.networkType!;
    registered.networkType = network;

    final wallet = await getMnemonicWallet('btc', words) as BtcCoin;
    expect(wallet.address, expected);
    final restored = await restoreLegacyMnemonicWallet('btc', words, expectedAddress: expected) as BtcCoin;
    expect(restored.publicKey, wallet.publicKey);
    expect(wallet.setting!.networkType!.bip32.public, 70617039);
    wallet.setting!.networkType!.bip32.public = 1;
    expect(network.bip32.public, 70617039);
    expect(restored.setting!.networkType!.bip32.public, 70617039);

    network.pubKeyHash = 0;
    expect(wallet.address, expected);
    expect(restored.address, expected);
    expect((await getMnemonicWallet('btc', words)).address, '1LqBGSKuX5yYUonjxT5qGfpUsXKYYWeabA');
  });

  test('Cosmos imports snapshot a path-based prefix without sharing later edits', () async {
    final words = BIP39.entropyToMnemonic('00' * 16);
    const expected = 'osmo19rl4cm2hmr8afy4kldpxz3fka4jguq0a5m7df8';
    final registered = getChainConfigByBip44Path(ATOM_PATH).mainnet;
    final original = registered.prefix;
    addTearDown(() => registered.prefix = original);
    registered.prefix = 'osmo';

    final wallet = await getMnemonicWallet('atom', words) as Cosmos;
    expect(wallet.address, expected);
    final restored = await restoreLegacyMnemonicWallet('atom', words, expectedAddress: expected);
    final imported = getPrivateKeyWallet('atom', key);
    expect(imported.address, 'osmo1w508d6qejxtdg4y5r3zarvary0c5xw7kjxy2e2');
    wallet.setting!.prefix = SEI_PREFIX;
    expect(registered.prefix, 'osmo');
    registered.prefix = original;
    expect(restored.address, expected);
    expect(imported.address, startsWith('osmo1'));
    expect(getPrivateKeyWallet('atom', key).address, startsWith('cosmos1'));
  });

  test('each built-in import creates independent settings and nested network parameters', () {
    for (final registered in chainConfigs) {
      final first = createWalletConfig(registered.name);
      final second = createWalletConfig(registered.name);
      for (final (original, a, b) in [
        (registered.mainnet, first.mainnet, second.mainnet),
        (registered.testnet, first.testnet, second.testnet),
      ]) {
        expect(a, isNot(same(original)), reason: registered.name);
        expect(a, isNot(same(b)), reason: registered.name);
        expect(
          (a.bip44Path, a.prefix, a.addressType),
          (original.bip44Path, original.prefix, original.addressType),
          reason: registered.name,
        );
        if (original.networkType != null) {
          expect(a.networkType!, isNot(same(b.networkType!)), reason: registered.name);
          expect(a.networkType!.bip32, isNot(same(b.networkType!.bip32)), reason: registered.name);
        }
      }
    }
  });

  test('a custom registry entry keeps its original priority for each import method', () async {
    final network = BTCChain();
    final custom = ConfChain(name: 'btc', mainnet: network.testnet, testnet: network.mainnet);
    chainConfigs.insert(0, custom);
    addTearDown(() => chainConfigs.remove(custom));

    final words = BIP39.entropyToMnemonic('00' * 16);
    final mnemonic = await getMnemonicWallet('btc', words) as BtcCoin;
    expect(mnemonic.setting, same(custom.mainnet));
    expect(getPrivateKeyWallet('btc', key).address, '1BgGZ9tcN4rm9KBzDn7KprQz87SZ26SAMH');
    expect(getPrivateKeyWallet('btc', key, walletSetting: custom.mainnet).address, 'mrCDrCybB6J1vRfbwM5hemdJz73FwDBC8r');
  });

  test('shared paths keep the original first match', () {
    expect(getChainConfigByBip44Path(BTC_PATH).name, 'btc');
    expect(getChainConfigByBip44Path(ATOM_PATH).name, 'atom');
    expect(getChainConfigByBip44Path(SOL_PATH).name, 'sol');
  });

  // The independent scalar-1 vectors recorded in the #107 acceptance notes.
  const x = '79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798';
  const addresses = {
    KAS_PREFIX: 'kaspa:qpumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqtes4ypce9sf',
    KLS_PREFIX: 'karlsen:qpumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqteslng0hgsz',
  };

  for (final (original, selected, alias) in [(KAS_PREFIX, KLS_PREFIX, 'KAS'), (KLS_PREFIX, KAS_PREFIX, 'KLS')]) {
    test('$original honors wallet.prefix set to $selected before private key initialization', () {
      for (final wallet in [
        if (original == KAS_PREFIX) KasCoin(),
        KasCoin(setting: getChainConfig(original).mainnet),
        KasCoin(setting: getChainConfig(alias).testnet),
      ]) {
        final setting = wallet.setting!;
        final previous = setting.prefix;
        wallet.prefix = selected;
        expect(setting.prefix, previous);
        wallet.initFromPrivateKey(bytes);
        expect(wallet.prefix, selected);
        expect(wallet.address, addresses[selected]);
        expect(hex.encode(wallet.publicKey), selected == KAS_PREFIX ? '02$x' : x);
        expect(wallet.setting, same(setting));
        expect(AddressUtils.checkAddressValid(wallet.address, setting), isTrue);
        expect(AddressUtils.checkAddressValid(addresses[original]!, setting), isFalse);
        final message = '00' * 32;
        expect(wallet.verify(wallet.sign(message), message), isTrue);

        setting.prefix = previous;
        expect(wallet.address, addresses[original]);
      }
    });
  }

  group('global KAS/KLS settings', () {
    for (final (original, selected, path) in [(KAS_PREFIX, KLS_PREFIX, KAS_PATH), (KLS_PREFIX, KAS_PREFIX, KLS_PATH)]) {
      for (final beforeImport in [true, false]) {
        test('$original to $selected ${beforeImport ? 'before' : 'after'} import keeps the registry unchanged', () {
          final chain = getChainConfigByBip44Path(path);
          for (final shared in [chain.mainnet, chain.testnet]) {
            final previous = shared.prefix;
            addTearDown(() => shared.prefix = previous);
            final other = KasCoin.fromPrivateKey(key, shared);
            final wallet = KasCoin(setting: shared);
            if (beforeImport) wallet.prefix = selected;
            wallet.initFromPrivateKey(bytes);
            if (!beforeImport) wallet.prefix = selected;

            expect(wallet.address, addresses[selected]);
            expect(AddressUtils.checkAddressValid(wallet.address, wallet.setting!), isTrue);

            // I15 uses the registry, so check both original samples after the override.
            for (final name in [original, selected]) {
              final row = samples.singleWhere((row) => row['name'] == name);
              for (final address in row['address']) {
                final matches = [
                  for (final config in chainConfigs)
                    if (config.name != 'default' && AddressUtils.checkAddressValid(address, config.mainnet)) config.name,
                ];
                expect(matches, [name]);
              }
            }
            expect(shared.prefix, original);
            expect(other.address, addresses[original]);
            expect(wallet.setting!.bip44Path, path);
            wallet.prefix = '';
            expect(wallet.address, addresses[original]);
          }
        });
      }
    }
  });
}
