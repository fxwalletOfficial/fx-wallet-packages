import 'dart:typed_data';

import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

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
}
