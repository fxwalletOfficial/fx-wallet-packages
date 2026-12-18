import 'package:crypto_wallet_util/crypto_utils.dart';

/// Keep the fallback derivation settings even when the address validator recognizes the chain.
class DefaultChain extends ConfChain {
  DefaultChain({String? requestedName})
      : super(
          name: 'default',
          mainnet: _setting(requestedName, testnet: false),
          testnet: _setting(requestedName, testnet: true),
        );

  static WalletSetting _setting(String? requestedName, {required bool testnet}) {
    final name = requestedName?.toLowerCase();
    final filPrefix = testnet ? FILECOIN_PREFIX_TESTNET : FILECOIN_PREFIX_MAINNET;
    return WalletSetting(
      bip44Path: BTC_PATH,
      addressType: AddressType.NONE,
      privateKeyPrefix: name == 'fil' ? filPrefix : null,
      addressValidator: _addressValidator(name, testnet: testnet),
    );
  }

  static bool Function(String)? _addressValidator(String? name, {required bool testnet}) {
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
