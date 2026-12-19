import 'dart:typed_data';

import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

class _LegacyFilecoinConfig {
  final String prefix;

  _LegacyFilecoinConfig(this.prefix);
}

void main() {
  // Same synthetic scalar 1 and independently computed addresses as fil_private_key_test.dart.
  const mainnet = 'f1wcuzrs736zqzbbjjdgl2wvyyufuk4pefbymzf2i';
  const testnet = 't1wcuzrs736zqzbbjjdgl2wvyyufuk4pefbymzf2i';

  test('WalletType.privateKey assignment imports once and isolates key buffers', () {
    final WalletType wallet = FileCoin(setting: getChainConfig('FiL').testnet);
    final input = Uint8List(32)..last = 1;
    wallet.privateKey = input;

    input.last = 2;
    wallet.privateKey.last = 3;
    expect(wallet.privateKey.last, 1);
    expect(wallet.mnemonic, isNull);
    expect(wallet.address, testnet);

    expect(() => wallet.privateKey = input, throwsA(isA<Error>()));
    expect(wallet.address, testnet);
  });

  test('checkFilecoinAddress keeps the dynamic callback signature and network checks', () {
    final bool Function(String, dynamic) validate = AddressUtils.checkFilecoinAddress;
    final setting = getChainConfig('FiL').testnet;
    expect(validate(testnet, setting), isTrue);
    expect(validate(mainnet, setting), isFalse);
    expect(validate(testnet, null), isFalse);

    setting.prefix = FILECOIN_PREFIX_MAINNET;
    expect(validate(mainnet, setting), isTrue);
    expect(validate(testnet, setting), isFalse);
    setting.prefix = '';
    expect(validate(testnet, setting), isTrue);
  });

  group('Filecoin legacy configuration', () {
    const native = '16sy2zmxgry3qksg6vsieyr4eztv2wsb6yxy6gua';
    const delegated = '410fnoxwr77ghbwugw5g2jjstezrezhbi62cdqsv4ua';
    final bool Function(String, dynamic) validate = AddressUtils.checkFilecoinAddress;

    for (final (network, other) in [('f', 't'), ('t', 'f')]) {
      test('uses the ${network}1 prefix and still checks the network and checksum', () {
        final prefix = '${network}1';
        for (final config in [_LegacyFilecoinConfig(prefix), (prefix: prefix, regExp: r'.*')]) {
          for (final body in [native, delegated]) {
            expect(validate('$network$body', config), isTrue);
            expect(validate('$other$body', config), isFalse);
            expect(validate('$network${body.substring(0, body.length - 1)}q', config), isFalse);
          }
        }
      });
    }

    test('a custom regular expression cannot supply a missing network', () {
      const config = (regExp: r'.*',);
      expect(validate('f$native', config), isFalse);
      expect(validate('f$delegated', config), isFalse);
      expect(validate('0x23ab32843d51fd619464d5D4216d27F2b37e9110', config), isTrue);
    });
  });
}
