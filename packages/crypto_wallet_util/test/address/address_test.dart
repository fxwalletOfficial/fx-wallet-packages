import 'dart:convert';
import 'dart:io';

import 'package:crypto_wallet_util/src/config/chain/chain_configs.dart';
import 'package:test/test.dart';

import 'package:crypto_wallet_util/src/utils/utils.dart';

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

  test('FIL validates each network prefix and preserves EVM aliases', () {
    final fil = getChainConfig('fil');
    const native = '16sy2zmxgry3qksg6vsieyr4eztv2wsb6yxy6gua';
    const delegated = '410fnoxwr77ghbwugw5g2jjstezrezhbi62cdqsv4ua';
    for (final body in [native, delegated]) {
      expect(AddressUtils.checkAddressValid('f$body', fil.mainnet), isTrue);
      expect(AddressUtils.checkAddressValid('t$body', fil.testnet), isTrue);
      expect(AddressUtils.checkAddressValid('f$body', fil.testnet), isFalse);
      expect(AddressUtils.checkAddressValid('t$body', fil.mainnet), isFalse);
    }
    const evm = '0x23ab32843d51fd619464d5D4216d27F2b37e9110';
    expect(AddressUtils.checkAddressValid(evm, fil.testnet), isTrue);
    expect(checkRFC4648Base32('xxf$native', 'f1'), isFalse);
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
