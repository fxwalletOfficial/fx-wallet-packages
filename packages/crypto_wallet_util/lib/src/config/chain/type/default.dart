import 'package:crypto_wallet_util/crypto_utils.dart';

/// Keep the fallback derivation settings even when the address validator recognizes the chain.
class DefaultChain extends ConfChain {
  DefaultChain({String? requestedName})
      : super(
            name: 'default',
            mainnet: WalletSetting(
              bip44Path: BTC_PATH,
              addressType: AddressType.NONE,
              addressValidator: _addressValidator(requestedName, testnet: false),
            ),
            testnet: WalletSetting(
              bip44Path: BTC_PATH,
              addressType: AddressType.NONE,
              addressValidator: _addressValidator(requestedName, testnet: true),
            ));

  static bool Function(String)? _addressValidator(String? requestedName, {required bool testnet}) {
    final name = requestedName?.toLowerCase();
    if (!const {'sol', 'trx', 'xrp', 'fil'}.contains(name)) return null;

    return (address) {
      for (final chain in chainConfigs) {
        if (chain.name == name) {
          return AddressUtils.checkAddressValid(address, testnet ? chain.testnet : chain.mainnet);
        }
      }
      return false;
    };
  }
}
