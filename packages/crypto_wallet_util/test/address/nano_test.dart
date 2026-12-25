import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

void main() {
  const genesis =
      'nano_3t6k35gi95xu6tergt6p69ck76ogmitsa8mnijtpxm9fkcm736xtoncuohr3';

  test('nano accepts nano_ and legacy xrb_ addresses', () {
    expect(AddressUtils.checkNanoAddress(genesis), isTrue);
    expect(
      AddressUtils.checkNanoAddress('xrb_${genesis.substring(5)}'),
      isTrue,
    );
    final setting = getChainConfig('nano').mainnet;
    expect(AddressUtils.checkAddressValid(genesis, setting), isTrue);
  });

  test('nano rejects a changed checksum or prefix', () {
    expect(
      AddressUtils.checkNanoAddress('${genesis.substring(0, 64)}1'),
      isFalse,
    );
    expect(
      AddressUtils.checkNanoAddress('ban_${genesis.substring(5)}'),
      isFalse,
    );
    expect(AddressUtils.checkNanoAddress(genesis.substring(0, 64)), isFalse);
  });

  test('nano validation is the same for every spelling of the chain name', () {
    const invalid = [
      'nano_3t6k35gi95xu6tergt6p69ck76ogmitsa8mnijtpxm9fkcm736xtoncuohr1',
      'abc',
    ];
    for (final spelling in ['nano', 'NANO', 'Nano']) {
      final config = getChainConfig(spelling);
      for (final setting in [config.mainnet, config.testnet]) {
        expect(
          AddressUtils.checkAddressValid(genesis, setting),
          isTrue,
          reason: spelling,
        );
        expect(
          AddressUtils.checkAddressValid(
            'xrb_${genesis.substring(5)}',
            setting,
          ),
          isTrue,
          reason: spelling,
        );
        for (final address in invalid) {
          expect(
            AddressUtils.checkAddressValid(address, setting),
            isFalse,
            reason: '$spelling: $address',
          );
        }
      }
    }
  });
}
