/// @docImport 'package:crypto_wallet_util/src/wallets/icp.dart';
library;

import 'package:crypto_wallet_util/src/config/chain/type/chain_type.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/address.dart';

/// Provide default config for **icp**, address type is [AddressType.REGULAR], bip44 path is [ICP_PATH].  
/// Testnet and mainnet share the same setting. Use [mainnet] to instantiate [IcpCoin].
class ICPChain extends ConfChain {
  ICPChain()
      : super(
            name: 'icp',
            mainnet: WalletSetting(
                bip44Path: ICP_PATH,
                addressType: AddressType.REGULAR,
                regExp: ICP_ADDRESS_REG),
            testnet: WalletSetting(
                bip44Path: ICP_PATH,
                addressType: AddressType.REGULAR,
                regExp: ICP_ADDRESS_REG));
}
