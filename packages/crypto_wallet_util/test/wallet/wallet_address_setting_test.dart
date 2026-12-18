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

  // Independent P2PKH and CashAddr vectors for synthetic scalar 1. Both DOGE settings use version 0x1e.
  final key = '1'.padLeft(64, '0');
  const vectors = {
    'btc': ('1BgGZ9tcN4rm9KBzDn7KprQz87SZ26SAMH', 'mrCDrCybB6J1vRfbwM5hemdJz73FwDBC8r'),
    'bch': ('bitcoincash:qp63uahgrxged4z5jswyt5dn5v3lzsem6cy4spdc2h', 'bchtest:qp63uahgrxged4z5jswyt5dn5v3lzsem6cq85x00dt'),
    'doge': ('DFpN6QqFfUm3gKNaxN6tNcab1FArL9cZLE', 'DFpN6QqFfUm3gKNaxN6tNcab1FArL9cZLE'),
  };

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
