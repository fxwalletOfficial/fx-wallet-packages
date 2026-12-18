import 'package:crypto_wallet_util/crypto_utils.dart';

/// Filecoin settings retain their original network when a prefix override is cleared.
class FILChain extends ConfChain {
  FILChain()
      : super(
            name: 'fil',
            mainnet: WalletSetting(
                addressType: AddressType.FIL,
                prefix: FILECOIN_PREFIX_MAINNET,
                privateKeyPrefix: FILECOIN_PREFIX_MAINNET,
                bip44Path: FILECOIN_PATH,
                regExp: FILECOIN_MAINNET_REG),
            testnet: WalletSetting(
                addressType: AddressType.FIL,
                prefix: FILECOIN_PREFIX_TESTNET,
                privateKeyPrefix: FILECOIN_PREFIX_TESTNET,
                bip44Path: FILECOIN_PATH,
                regExp: FILECOIN_TESTNET_REG));
}
