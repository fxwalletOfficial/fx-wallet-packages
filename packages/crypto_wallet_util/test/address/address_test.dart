import 'dart:convert';
import 'dart:io';

import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

void main() {
  final jsonData = json.decode(File('./test/address/data/address.json')
      .readAsStringSync(encoding: utf8));
  group('check address', () {
    for (final data in jsonData['example']) {
      final String name = data['name'];
      List<dynamic> addresses = data['address'];
      List<dynamic> errorAddresses = data['error'];
      final chainConfig = getChainConfig(name);
      final walletSetting = chainConfig.mainnet;
      test(name, () {
        expect(addresses, isNotEmpty);
        for (final address in addresses) {
          expect(AddressUtils.checkAddressValid(address, walletSetting), isTrue);
        }
      });

      test('error $name', () {
        expect(errorAddresses, isNotEmpty);
        for (final address in errorAddresses) {
          expect(AddressUtils.checkAddressValid(address, walletSetting), isFalse, reason: address);
        }
      });
    }
  });

  group('case-insensitive address validation', () {
    for (final name in ['sol', 'trx', 'xrp', 'fil', 'nano']) {
      test('$name validates the same samples for uppercase and mixed-case names', () {
        final data = jsonData['example'].singleWhere((row) => row['name'] == name);
        for (final spelling in [name.toUpperCase(), '${name[0].toUpperCase()}${name.substring(1)}']) {
          final config = getChainConfig(spelling);
          for (final address in data['address']) {
            expect(AddressUtils.checkAddressValid(address, config.mainnet), isTrue, reason: spelling);
            if (name != 'fil') expect(AddressUtils.checkAddressValid(address, config.testnet), isTrue, reason: spelling);
          }
          for (final address in data['error']) {
            expect(AddressUtils.checkAddressValid(address, config.mainnet), isFalse, reason: '$spelling: $address');
            expect(AddressUtils.checkAddressValid(address, config.testnet), isFalse, reason: '$spelling: $address');
          }
        }
      });
    }

    test('validation preserves fallback derivation settings and unrelated chain handling', () {
      final fallback = getChainConfig('unknown');
      for (final name in ['SOL', 'TrX', 'XRP', 'FIL']) {
        final config = getChainConfig(name);
        expect(config.name, fallback.name);
        for (final setting in [config.mainnet, config.testnet]) {
          expect(setting.bip44Path, "m/44'/0'/0'/0/0");
          expect(setting.prefix, isEmpty);
          expect(setting.networkType, isNull);
          expect(setting.addressType, AddressType.NONE);
        }
      }
      expect(AddressUtils.checkAddressValid('abc', fallback.mainnet), isTrue);
      expect(AddressUtils.checkAddressValid('abc!', fallback.mainnet), isFalse);
      expect(getChainConfig('XBT').name, 'btcb2');
    });

    test('XRP validation leaves the existing mnemonic derivation for each spelling unchanged', () async {
      const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
      const original = 'rLqBGSKuXnyY7o8jxTnqGCF71XKYYWe2bw';
      expect((await restoreLegacyMnemonicWallet('XRP', mnemonic, expectedAddress: original)).address, original);
      expect((await getMnemonicWallet('xrp', mnemonic)).address, 'rHsMGQEkVNJmpGWs8XUBoTBiAAbwxZN5v3');
    });
  });

  group('Filecoin network validation', () {
    test('historical ID, actor and BLS recipients retain network and payload checks', () {
      // Synthetic payloads 00..13 and 00..2f; checksums independently computed with hashlib.blake2b.
      const actor = '2aaaqeayeaudaocajbifqydiob4ibceqtuzr55aq';
      const bls = '3aaaqeayeaudaocajbifqydiob4ibceqtcqkrmfyydenbwha5dypsaijcemsckjrhfausukzmfuxc7xayzmkq';
      for (final (network, other, config) in [('f', 't', FILChain().mainnet), ('t', 'f', FILChain().testnet)]) {
        for (final body in ['01000', '09223372036854775807', actor, bls]) {
          expect(AddressUtils.checkAddressValid('$network$body', config), isTrue);
          expect(AddressUtils.checkAddressValid('$other$body', config), isFalse);
        }
        for (final body in ['0', '001', '09223372036854775808', '1${actor.substring(1)}', '${bls.substring(0, bls.length - 1)}a']) {
          expect(AddressUtils.checkAddressValid('$network$body', config), isFalse);
        }
      }
    });

    const native = '16sy2zmxgry3qksg6vsieyr4eztv2wsb6yxy6gua';
    const delegated = '410fnoxwr77ghbwugw5g2jjstezrezhbi62cdqsv4ua';
    const evm = '0x23ab32843d51fd619464d5D4216d27F2b37e9110';

    void expectNetwork(WalletSetting setting, String network) {
      final other = network == 'f' ? 't' : 'f';
      final originalPrefix = setting.prefix;
      for (final check in [AddressUtils.checkAddressValid, AddressUtils.checkFilecoinAddress]) {
        for (final body in [native, delegated]) {
          expect(check('$network$body', setting), isTrue, reason: '$check $network$body');
          expect(check('$other$body', setting), isFalse, reason: '$check $other$body');
          expect(check('T$body', setting), isFalse);
          expect(check('$network${body.substring(0, body.length - 1)}q', setting), isFalse);
        }
        expect(check(evm, setting), isTrue);
        expect(check('${evm}0', setting), isFalse);
      }
      expect(setting.prefix, originalPrefix);
    }

    for (final name in ['fil', 'fiL', 'fIl', 'fIL', 'Fil', 'FiL', 'FIl', 'FIL']) {
      test('$name uses the configured network for both validators', () {
        final fil = getChainConfig(name);
        expectNetwork(fil.mainnet, 'f');
        expectNetwork(fil.testnet, 't');
      });

      test('$name honors an explicit prefix in both directions', () {
        // The lowercase lookup returns a shared configuration. Only mutate local settings.
        final fil = name == 'fil' ? FILChain() : getChainConfig(name);
        fil.mainnet.prefix = FILECOIN_PREFIX_TESTNET;
        fil.testnet.prefix = FILECOIN_PREFIX_MAINNET;
        expectNetwork(fil.mainnet, 't');
        expectNetwork(fil.testnet, 'f');
      });
    }

    test('invalid explicit prefixes do not fall back to the original network', () {
      final setting = getChainConfig('FIL').mainnet..prefix = 'x1';
      for (final check in [AddressUtils.checkAddressValid, AddressUtils.checkFilecoinAddress]) {
        expect(check('f$native', setting), isFalse);
        expect(check('t$delegated', setting), isFalse);
        expect(check(evm, setting), isTrue);
      }
      setting.prefix = '';
      expectNetwork(setting, 'f');
    });
  });

  test('each address matches exactly the expected mainnet formats', () {
    for (final data in jsonData['example']) {
      final String name = data['name'];
      for (final address in data['address']) {
        final expected = switch (name) {
          'btc' || 'btcb2' => ['btc', 'btcb2'],
          'eth' || 'fil' when address.startsWith('0x') => ['eth', 'fil'],
          'aptos' || 'sui' => ['aptos', 'sui'],
          'sc' || 'scp' => ['sc', 'scp'],
          // Both SDK patterns match 64 hex digits. This does not establish ICP checksum validity.
          'near' || 'icp' => ['near', 'icp'],
          _ => [name],
        };
        final matches = [
          for (final config in chainConfigs)
            if (config.name != 'default' && AddressUtils.checkAddressValid(address, config.mainnet)) config.name,
        ];
        expect(matches, unorderedEquals(expected), reason: '$name: $address');
      }
    }
  });

  test('checkBase58', () {
    const address = 'DR75LKecs7pjC944zskRkDUw5dKDoHz6ph';
    final isValid = checkBase58(address);
    expect(isValid, true);
  });

  test('toEthChecksumAddress', () {
    const address = '0x742d35Cc6634C0532925A3B8D4C9dB96C4B4d8B6';
    final checksumAddress = toEthChecksumAddress(address);
    expect(checksumAddress, '0x742d35Cc6634C0532925A3B8D4C9dB96C4B4d8B6');
  });

  test('getAddressType', () {
    final addressType = getAddressType('bech32');
    expect(addressType, AddressType.BECH32);
  });
}
