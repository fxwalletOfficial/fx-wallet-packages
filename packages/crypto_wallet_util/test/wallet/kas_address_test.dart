import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

// Independent Node.js vectors for versions 0 (Schnorr), 1 (ECDSA) and 8 (script hash).
const _valid = {
  'kaspa': [
    'kaspa:qpumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqtes4ypce9sf',
    'kaspa:qyp8n0nx0muaewav2ksx99wwsu9swq5mlndjmn3gm9vl9q2mzmup0xqyr5q6q2p',
    'kaspa:ppumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqtesue0vp3gc',
  ],
  'karlsen': [
    'karlsen:qpumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqteslng0hgsz',
    'karlsen:qyp8n0nx0muaewav2ksx99wwsu9swq5mlndjmn3gm9vl9q2mzmup0xqt0h94xcv',
    'karlsen:ppumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqteskwxm0ugn',
  ],
};

// Each checksum covers the actual data, including invalid sizes, version 255 and nonzero padding.
const _invalid = {
  'kaspa': [
    'kaspa:qzlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vq0py6fq04',
    'kaspa:qqp8n0nx0muaewav2ksx99wwsu9swq5mlndjmn3gm9vl9q2mzmup0xqn98lfvyv',
    'kaspa:q9umuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqtesrma2uapq',
    'kaspa:pqp8n0nx0muaewav2ksx99wwsu9swq5mlndjmn3gm9vl9q2mzmup0xqvmvxcl8h',
    'kaspa:laumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqtesapexsywu',
    'kaspa:qpumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqte3x8cnqxrg',
    'kaspa:qyp8n0nx0muaewav2ksx99wwsu9swq5mlndjmn3gm9vl9q2mzmup0xphqdtrreq',
  ],
  'karlsen': [
    'karlsen:qzlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqyzwxfmlu',
    'karlsen:qqp8n0nx0muaewav2ksx99wwsu9swq5mlndjmn3gm9vl9q2mzmup0xqufy6x2kp',
    'karlsen:q9umuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqtesfv5ajspt',
    'karlsen:pqp8n0nx0muaewav2ksx99wwsu9swq5mlndjmn3gm9vl9q2mzmup0xqrh0rhe46',
    'karlsen:laumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqteshks37fwh',
    'karlsen:qpumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqte3vs3ywtrr',
    'karlsen:qyp8n0nx0muaewav2ksx99wwsu9swq5mlndjmn3gm9vl9q2mzmup0xpcvwwv9td',
  ],
};

void main() {
  final key = '1'.padLeft(64, '0');
  const x = '79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798';
  final message = '00' * 32;

  void expectAccount(KasCoin wallet, String prefix) {
    final address = _valid[prefix]!.first;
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
    final valid = _valid[prefix]!;
    final body = valid.first.split(':').last;

    void checkAddress(String address, bool expected) {
      expect(AddressUtils.checkKasAddress(address, prefix), expected, reason: address);
      for (final name in names) {
        final config = getChainConfig(name);
        for (final setting in [config.mainnet, config.testnet]) {
          expect(AddressUtils.checkAddressValid(address, setting), expected, reason: '$name $address');
        }
      }
    }

    group('$prefix address validation', () {
      test('accepts all three supported address versions', () {
        for (final address in valid) {
          checkAddress(address, true);
        }
      });

      test('requires the exact prefix and one separator', () {
        for (final address in [
          '${prefix}test:$body',
          '$prefix::$body',
          '$prefix:extra:$body',
          '$prefix$body',
          '$prefix:',
          _valid[other]!.first,
        ]) {
          checkAddress(address, false);
        }
      });

      test('rejects a bad checksum, a truncated checksum and an invalid character', () {
        for (final address in ['${valid.first.substring(0, valid.first.length - 1)}q', '$prefix:q', '$prefix:${body.substring(1)}!']) {
          checkAddress(address, false);
        }
      });

      for (final (index, reason) in [
        'short Schnorr key',
        'long Schnorr key',
        'short ECDSA key',
        'long script hash',
        'unknown version',
        'Schnorr padding',
        'ECDSA padding',
      ].indexed) {
        test('rejects $reason even with a correct checksum', () {
          checkAddress(_invalid[prefix]![index], false);
        });
      }
    });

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
        expect(AddressUtils.checkAddressValid(_valid[other]!.first, setting), isFalse);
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
    for (final wallet in [direct, factory]) {
      expectAccount(wallet, KAS_PREFIX);
      expect(wallet.setting!.bip44Path, KAS_PATH);
      for (final address in ['abc', _valid[KLS_PREFIX]!.first, _invalid[KAS_PREFIX]!.first]) {
        expect(AddressUtils.checkAddressValid(address, wallet.setting!), isFalse);
      }
    }
    direct.setting!.prefix = KLS_PREFIX;
    expectAccount(direct, KLS_PREFIX);
    expectAccount(factory, KAS_PREFIX);
  });
}
