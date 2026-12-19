import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

WalletSetting _setting(WalletType wallet) => switch (wallet) {
  SolCoin coin => coin.setting!,
  TrxCoin coin => coin.setting!,
  XrpCoin coin => coin.setting!,
  FileCoin coin => coin.setting!,
  BtcCoin coin => coin.setting!,
  BchCoin coin => coin.setting,
  DogeCoin coin => coin.setting,
  _ => throw UnsupportedError(wallet.runtimeType.toString()),
};

void _replaceSetting(WalletType wallet, WalletSetting setting) {
  switch (wallet) {
    case BtcCoin coin:
      coin.setting = setting;
    case BchCoin coin:
      coin.setting = setting;
    case DogeCoin coin:
      coin.setting = setting;
    case FileCoin coin:
      coin.setting = setting;
    default:
      throw UnsupportedError(wallet.runtimeType.toString());
  }
}

void main() {
  final samples = jsonDecode(File('test/address/data/address.json').readAsStringSync())['example'] as List;

  void checkSamples(String name, WalletSetting setting) {
    final row = samples.singleWhere((row) => row['name'] == name);
    for (final address in row['address']) {
      expect(AddressUtils.checkAddressValid(address, setting), isTrue, reason: '$name $address');
    }
    for (final address in row['error']) {
      expect(AddressUtils.checkAddressValid(address, setting), isFalse, reason: '$name $address');
    }
  }

  for (final name in ['sol', 'trx', 'xrp', 'fil', 'btc']) {
    test('$name default wallet settings validate like the chain configuration', () {
      final key = Uint8List(32)..first = 1;
      final (direct, factory) = switch (name) {
        'sol' => (SolCoin(), SolCoin.fromPrivateKey(key)),
        'trx' => (TrxCoin(), TrxCoin.fromPrivateKey(key)),
        'xrp' => (XrpCoin(), XrpCoin.fromPrivateKey(key)),
        'fil' => (FileCoin(), FileCoin.fromPrivateKey(key)),
        _ => (BtcCoin(), BtcCoin.fromPrivateKey(key)),
      };
      direct.initFromPrivateKey(key);
      final viaName = getPrivateKeyWallet(name, '01'.padRight(64, '0'));
      expect(_setting(direct), isNot(same(_setting(factory))));
      expect(_setting(direct), isNot(same(getChainConfig(name).mainnet)));
      for (final wallet in [direct, factory, viaName]) {
        final setting = _setting(wallet);
        expect(setting.bip44Path, getChainConfig(name).mainnet.bip44Path);
        expect(wallet.address, viaName.address);
        expect(AddressUtils.checkAddressValid(wallet.address, setting), isTrue);
        checkSamples(name, setting);
        if (name == 'fil') {
          expect(AddressUtils.checkAddressValid('t${wallet.address.substring(1)}', setting), isFalse);
          expect(AddressUtils.checkAddressValid('t410fnoxwr77ghbwugw5g2jjstezrezhbi62cdqsv4ua', setting), isFalse);
        }
      }
    });
  }

  // Independent address vectors for synthetic scalar 1. Both DOGE settings use version 0x1e.
  final key = '1'.padLeft(64, '0');
  const vectors = {
    'btc': ('1BgGZ9tcN4rm9KBzDn7KprQz87SZ26SAMH', 'mrCDrCybB6J1vRfbwM5hemdJz73FwDBC8r'),
    'bch': ('bitcoincash:qp63uahgrxged4z5jswyt5dn5v3lzsem6cy4spdc2h', 'bchtest:qp63uahgrxged4z5jswyt5dn5v3lzsem6cq85x00dt'),
    'doge': ('DFpN6QqFfUm3gKNaxN6tNcab1FArL9cZLE', 'DFpN6QqFfUm3gKNaxN6tNcab1FArL9cZLE'),
    'fil': ('f1wcuzrs736zqzbbjjdgl2wvyyufuk4pefbymzf2i', 't1wcuzrs736zqzbbjjdgl2wvyyufuk4pefbymzf2i'),
    'taproot': (
      'bc1pmfr3p9j00pfxjh0zmgp99y8zftmd3s5pmedqhyptwy6lm87hf5sspknck9',
      'tb1pmfr3p9j00pfxjh0zmgp99y8zftmd3s5pmedqhyptwy6lm87hf5ssk79hv2',
    ),
  };

  group('private key wallet settings are local to each import', () {
    for (final name in ['sol', 'trx', 'xrp']) {
      test('$name default imports do not share mutable validation settings', () {
        final first = _setting(getPrivateKeyWallet(name, key));
        final second = _setting(getPrivateKeyWallet(name, key));
        expect(first, isNot(same(second)));
        expect(first, isNot(same(getChainConfig(name).mainnet)));
        first.regExp = r'^invalid$';
        checkSamples(name, second);
        checkSamples(name, getChainConfig(name).mainnet);
      });
    }

    for (final name in ['btc', 'BTC', 'bch', 'Bch', 'fil', 'FIL', 'doge', 'DoGe']) {
      test('$name network changes do not affect other imports or the mainnet validator', () {
        final chain = name.toLowerCase();
        final (mainnet, testnet) = vectors[chain]!;
        final config = getChainConfig(chain);
        final first = getPrivateKeyWallet(name, key);
        final secondKey = '2'.padLeft(64, '0');
        final second = getPrivateKeyWallet(chain, secondKey);
        final before = second.address;
        final local = _setting(first);
        expect(local, isNot(same(_setting(second))));
        expect(local, isNot(same(config.mainnet)));
        if (chain == 'fil') {
          local.prefix = FILECOIN_PREFIX_TESTNET;
        } else {
          expect(local.networkType, isNot(same(config.mainnet.networkType)));
          local.networkType = config.testnet.networkType;
        }
        expect(first.address, testnet);
        expect(AddressUtils.checkAddressValid(testnet, local), isTrue);
        expect(second.address, before);
        expect(getPrivateKeyWallet(name, key).address, mainnet);
        expect(AddressUtils.checkAddressValid(mainnet, config.mainnet), isTrue);
        expect(AddressUtils.checkAddressValid(testnet, config.mainnet), mainnet == testnet);
      });
    }
  });

  group('Kaspa and Karlsen private key aliases', () {
    // Scalar 1, x-only public key and independent checksums for the two prefixes.
    const kas = 'kaspa:qpumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqtes4ypce9sf';
    const kls = 'karlsen:qpumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqteslng0hgsz';
    for (final name in ['kas', 'KAS', 'KaS', 'kls', 'KLS', 'KlS']) {
      final isKas = name.toLowerCase() == 'kas';
      final expected = isKas ? kas : kls;
      final other = isKas ? kls : kas;
      final canonical = getPrivateKeyWallet(isKas ? 'kaspa' : 'karlsen', key);
      final config = getChainConfig(name);

      test('$name validates only the intended chain without changing the legacy lookup', () {
        expect(config.name, 'default');
        for (final setting in [config.mainnet, config.testnet]) {
          expect(setting.bip44Path, BTC_PATH);
          expect(setting.prefix, isEmpty);
          expect(setting.addressType, AddressType.NONE);
          expect(AddressUtils.checkAddressValid(expected, setting), isTrue);
          expect(AddressUtils.checkAddressValid(other, setting), isFalse);
          expect(AddressUtils.checkAddressValid('abc', setting), isFalse);
          expect(AddressUtils.checkAddressValid('${expected.substring(0, expected.length - 1)}q', setting), isFalse);
        }
      });

      test('$name matches the full name for default and explicit private key imports', () {
        expect(canonical.address, expected);
        final wallet = getPrivateKeyWallet(name, key) as KasCoin;
        expect(wallet.address, expected);
        expect(wallet.publicKey, canonical.publicKey);
        for (final setting in [config.mainnet, config.testnet]) {
          final direct = KasCoin(setting: setting)..initFromPrivateKey(Uint8List(32)..last = 1);
          final factory = KasCoin.fromPrivateKey(key, setting);
          final viaName = getPrivateKeyWallet(name, key, walletSetting: setting) as KasCoin;
          for (final imported in [direct, factory, viaName]) {
            expect(imported.setting, same(setting));
            expect(imported.publicKey, canonical.publicKey);
            expect(imported.address, expected);
            expect(AddressUtils.checkAddressValid(imported.address, setting), isTrue);
          }
          expect(setting.prefix, isEmpty);
          final message = '00' * 32;
          expect(viaName.verify(viaName.sign(message), message), isTrue);
        }
      });
    }

    test('explicit Karlsen settings take precedence over the Kaspa short name', () {
      final setting = KLSChain().mainnet;
      final wallet = getPrivateKeyWallet('kas', key, walletSetting: setting) as KasCoin;
      expect(wallet.setting, same(setting));
      expect(wallet.address, kls);
    });
  });

  group('Taproot network selection', () {
    final (mainnet, testnet) = vectors['taproot']!;
    final corrupted = '${mainnet.substring(0, mainnet.length - 1)}q';

    test('default settings validate Bitcoin addresses on mainnet', () {
      final direct = BtcCoin(isTaproot: true)..initFromPrivateKey(Uint8List(32)..last = 1);
      for (final wallet in [direct, BtcCoin.fromPrivateKey(key, null, true), getPrivateKeyWallet('TAPROOT', key)]) {
        final setting = _setting(wallet);
        expect(setting.bip44Path, TAPROOT_PATH);
        expect(wallet.address, mainnet);
        expect(AddressUtils.checkAddressValid(mainnet, setting), isTrue);
        expect(AddressUtils.checkAddressValid(testnet, setting), isFalse);
        expect(AddressUtils.checkAddressValid(corrupted, setting), isFalse);
        expect(AddressUtils.checkAddressValid('abc', setting), isFalse);
      }
    });

    for (final name in ['taproot', 'TAPROOT', 'TaPrOoT']) {
      test('$name uses the selected network for import and validation', () {
        final config = getChainConfig(name);
        for (final (setting, expected, other) in [(config.mainnet, mainnet, testnet), (config.testnet, testnet, mainnet)]) {
          final wallet = getPrivateKeyWallet(name, key, walletSetting: setting);
          expect(_setting(wallet), same(setting));
          expect(wallet.address, expected);
          expect(AddressUtils.checkAddressValid(expected, setting), isTrue);
          expect(AddressUtils.checkAddressValid(other, setting), isFalse);
          expect(AddressUtils.checkAddressValid(corrupted, setting), isFalse);
          expect(setting.bip44Path, BTC_PATH);
          expect(setting.networkType, isNull);
        }
      });
    }
  });

  group('replacing the network after private key import', () {
    for (final name in ['BTC', 'BtC', 'BCH', 'BcH', 'DOGE', 'DoGe', 'FIL', 'FiL', 'TAPROOT', 'TaPrOoT']) {
      final (mainnet, testnet) = vectors[name.toLowerCase()]!;
      for (final startOnTestnet in [false, true]) {
        test('$name switches both ways from ${startOnTestnet ? 'testnet' : 'the default wallet'}', () {
          final config = getChainConfig(name);
          final wallet = getPrivateKeyWallet(name, key, walletSetting: startOnTestnet ? config.testnet : null);
          final publicKey = wallet.publicKey;
          expect(wallet.address, startOnTestnet ? testnet : mainnet);
          for (final useTestnet in [!startOnTestnet, startOnTestnet]) {
            final setting = useTestnet ? config.testnet : config.mainnet;
            _replaceSetting(wallet, setting);
            expect(_setting(wallet), same(setting));
            expect(wallet.publicKey, publicKey);
            expect(wallet.address, useTestnet ? testnet : mainnet);
            expect(AddressUtils.checkAddressValid(wallet.address, setting), isTrue);
            if (mainnet != testnet) expect(AddressUtils.checkAddressValid(useTestnet ? mainnet : testnet, setting), isFalse);
          }
        });
      }
    }
  });

  group('BCH CashAddr network', () {
    final (mainnet, testnet) = vectors['bch']!;
    for (final useTestnet in [false, true]) {
      final network = useTestnet ? BCHChain().testnet.networkType : BCHChain().mainnet.networkType;
      final expected = useTestnet ? testnet : mainnet;
      final other = useTestnet ? mainnet : testnet;

      test('networkType overrides a stale prefix for $expected', () {
        final setting = useTestnet ? BCHChain().mainnet : BCHChain().testnet;
        final originalPrefix = setting.prefix;
        final wallet = getPrivateKeyWallet('bch', key, walletSetting: setting);
        expect(wallet.address, other);
        setting.networkType = network;
        expect(wallet.address, expected);
        expect(AddressUtils.checkAddressValid(expected, setting), isTrue);
        expect(AddressUtils.checkAddressValid(other, setting), isFalse);
        expect(setting.prefix, originalPrefix);
      });

      test('networkType supplies a missing prefix for $expected', () {
        final setting = WalletSetting(bip44Path: BCH_PATH, addressType: AddressType.BTC, networkType: network);
        final wallet = BchCoin.fromPrivateKey(key, setting);
        expect(wallet.address, expected);
        expect(AddressUtils.checkAddressValid(wallet.address, setting), isTrue);
        expect(AddressUtils.checkAddressValid(other, setting), isFalse);
        expect(setting.prefix, isEmpty);
      });
    }
  });

  for (final name in ['BTC', 'BCH']) {
    test('$name honors an explicit network override without replacing the fallback setting', () {
      final chain = name.toLowerCase();
      final (mainnet, testnet) = vectors[chain]!;
      final setting = getChainConfig(name).mainnet..networkType = getChainConfig(chain).testnet.networkType;
      final wallet = getPrivateKeyWallet(name, key, walletSetting: setting);
      expect(_setting(wallet), same(setting));
      expect(wallet.address, testnet);
      expect(AddressUtils.checkAddressValid(testnet, setting), isTrue);
      expect(AddressUtils.checkAddressValid(mainnet, setting), isFalse);
      setting.networkType = null;
      expect(wallet.address, mainnet);
      expect(AddressUtils.checkAddressValid(mainnet, setting), isTrue);
      expect(AddressUtils.checkAddressValid(testnet, setting), isFalse);
    });
  }

  for (final name in ['btc', 'BTC', 'BtC', 'bch', 'BCH', 'BcH', 'doge', 'DOGE', 'DoGe']) {
    final chain = name.toLowerCase();
    final (mainnet, testnet) = vectors[chain]!;
    final config = getChainConfig(name);

    test('$name validates the selected network and rejects invalid addresses', () {
      checkSamples(chain, config.mainnet);
      expect(AddressUtils.checkAddressValid(mainnet, config.mainnet), isTrue);
      expect(AddressUtils.checkAddressValid(testnet, config.testnet), isTrue);
      expect(AddressUtils.checkAddressValid(mainnet, config.testnet), mainnet == testnet);
      expect(AddressUtils.checkAddressValid(testnet, config.mainnet), mainnet == testnet);
    });

    test('$name defaults to mainnet and preserves an explicit network on import', () {
      final wallet = getPrivateKeyWallet(name, key);
      expect(wallet.address, mainnet);
      checkSamples(chain, _setting(wallet));
      final explicit = getChainConfig(chain).testnet;
      final imported = getPrivateKeyWallet(name, key, walletSetting: explicit);
      expect(_setting(imported), same(explicit));
      expect(imported.address, testnet);
    });

    for (final useTestnet in [false, true]) {
      test('$name ${useTestnet ? 'testnet' : 'mainnet'} settings work across all private key entry points', () {
        final setting = useTestnet ? config.testnet : config.mainnet;
        final (direct, factory) = switch (chain) {
          'btc' => (BtcCoin(setting: setting), BtcCoin.fromPrivateKey(key, setting)),
          'bch' => (BchCoin(setting: setting), BchCoin.fromPrivateKey(key, setting)),
          _ => (DogeCoin(setting: setting), DogeCoin.fromPrivateKey(key, setting)),
        };
        direct.initFromPrivateKey(Uint8List(32)..last = 1);
        final viaName = getPrivateKeyWallet(name, key, walletSetting: setting);
        for (final wallet in [direct, factory, viaName]) {
          expect(_setting(wallet), same(setting));
          expect(wallet.address, useTestnet ? testnet : mainnet);
          expect(AddressUtils.checkAddressValid(wallet.address, setting), isTrue);
        }
        if (name != chain) {
          expect(config.name, 'default');
          expect(setting.bip44Path, BTC_PATH);
          expect(setting.prefix, isEmpty);
          expect(setting.networkType, isNull);
          expect(setting.addressType, AddressType.NONE);
        }
      });
    }
  }
}
