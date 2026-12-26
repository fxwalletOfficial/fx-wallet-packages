import 'package:crypto_wallet_util/src/config/chain/type/chain_type.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/address.dart';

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
