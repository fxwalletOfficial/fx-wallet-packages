import 'package:crypto_wallet_util/crypto_utils.dart';

/// Provide default config for **nano**, address type is [AddressType.REGULAR], bip44 path is [NANO_PATH].
/// Nano has a single live network; testnet and mainnet share the same setting.
class NANOChain extends ConfChain {
  NANOChain()
      : super(
          name: 'nano',
          mainnet: WalletSetting(
              prefix: NANO_PREFIX,
              regExp: NANO_ADDRESS_REG,
              addressValidator: AddressUtils.checkNanoAddress,
              bip44Path: NANO_PATH,
              addressType: AddressType.REGULAR),
          testnet: WalletSetting(
              prefix: NANO_PREFIX,
              regExp: NANO_ADDRESS_REG,
              addressValidator: AddressUtils.checkNanoAddress,
              bip44Path: NANO_PATH,
              addressType: AddressType.REGULAR),
        );
}
