import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

// Independent scalar-1 vectors for the two wallet prefixes.
const _addresses = {
  KAS_PREFIX: 'kaspa:qpumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqtes4ypce9sf',
  KLS_PREFIX: 'karlsen:qpumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqteslng0hgsz',
};

void main() {
  final key = '1'.padLeft(64, '0');
  const x = '79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798';
  final message = '00' * 32;

  void expectAccount(KasCoin wallet, String prefix) {
    final address = _addresses[prefix]!;
    expect(wallet.prefix, prefix);
    expect(hex.encode(wallet.publicKey), prefix == KAS_PREFIX ? '02$x' : x);
    expect(wallet.address, address);
    expect(AddressUtils.checkAddressValid(address, wallet.setting!), isTrue);
    final signature = wallet.sign(message);
    expect(wallet.verify(signature, message), isTrue);
    expect(wallet.verify(signature, '01' * 32), isFalse);
  }

  for (final prefix in [KAS_PREFIX, KLS_PREFIX]) {
    final other = prefix == KAS_PREFIX ? KLS_PREFIX : KAS_PREFIX;
    final names = prefix == KAS_PREFIX ? ['kaspa', 'kas', 'KAS', 'KaS'] : ['karlsen', 'kls', 'KLS', 'KlS'];

    for (final name in names.take(2)) {
      test('$name restores the configured chain after clearing an override', () {
        final setting = getChainConfig(name).mainnet;
        final wallet = KasCoin.fromPrivateKey(key, setting);
        wallet.prefix = other;
        expect(setting.prefix, other);
        expectAccount(wallet, other);
        setting.prefix = '';
        expectAccount(wallet, prefix);
        expect(setting.prefix, isEmpty);
        expect(AddressUtils.checkAddressValid(_addresses[other]!, setting), isFalse);
      });
    }

    for (final name in names) {
      test('$name follows a prefix override and its restoration on the same setting', () {
        final setting = getChainConfig(name).testnet;
        final original = setting.prefix;
        final wallet = getPrivateKeyWallet(name, key, walletSetting: setting) as KasCoin;
        expectAccount(wallet, prefix);
        setting.prefix = other;
        expectAccount(wallet, other);
        setting.prefix = original;
        expectAccount(wallet, prefix);
        expect(wallet.setting, same(setting));
        expect(setting.prefix, original);
      });

      test('$name reads the current prefix at direct initialization', () {
        final setting = getChainConfig(name).mainnet;
        final wallet = KasCoin(setting: setting);
        setting.prefix = other;
        wallet.initFromPrivateKey(Uint8List(32)..last = 1);
        expectAccount(wallet, other);
      });

      test('$name follows replacement of the entire setting in both directions', () {
        final original = getChainConfig(name).mainnet;
        final wallet = KasCoin.fromPrivateKey(key, original);
        final replacement = getChainConfig(other == KAS_PREFIX ? 'KAS' : 'KLS').testnet;
        wallet.setting = replacement;
        expectAccount(wallet, other);
        expect(wallet.setting, same(replacement));
        wallet.setting = original;
        expectAccount(wallet, prefix);
      });
    }
  }

  test('direct and factory defaults use independent Kaspa validation settings', () {
    final direct = KasCoin()..initFromPrivateKey(Uint8List(32)..last = 1);
    final factory = KasCoin.fromPrivateKey(key);
    expect(direct.setting, isNot(same(factory.setting)));
    expect(direct.setting, isNot(same(getChainConfig('kaspa').mainnet)));
    final badChecksum = direct.address.replaceRange(direct.address.length - 1, null, 'q');
    for (final wallet in [direct, factory]) {
      expectAccount(wallet, KAS_PREFIX);
      expect(wallet.setting!.bip44Path, KAS_PATH);
      for (final address in ['abc', _addresses[KLS_PREFIX]!, badChecksum]) {
        expect(AddressUtils.checkAddressValid(address, wallet.setting!), isFalse);
      }
    }
    direct.setting!.prefix = KLS_PREFIX;
    expectAccount(direct, KLS_PREFIX);
    expectAccount(factory, KAS_PREFIX);
  });
}
