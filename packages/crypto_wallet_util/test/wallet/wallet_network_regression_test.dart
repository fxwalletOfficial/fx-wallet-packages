import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:crypto_wallet_util/crypto_utils.dart';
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
