/// @docImport 'package:crypto_wallet_util/src/wallets/near.dart';
library;

import 'package:crypto_wallet_util/src/config/chain/type/chain_type.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/address.dart';

/// Provide default config for **near**, address type is [AddressType.REGULAR], bip44 path is [NEAR_PATH].  
/// Testnet and mainnet share the same setting. Use [mainnet] to instantiate [NearCoin].
class NEARChain extends ConfChain {
  NEARChain()
      : super(
            name: 'near',
            mainnet: WalletSetting(
                bip44Path: NEAR_PATH,
                addressType: AddressType.REGULAR,
                regExp: NEAR_ADDRESS_REG),
            testnet: WalletSetting(
                bip44Path: NEAR_PATH,
                addressType: AddressType.REGULAR,
                regExp: NEAR_ADDRESS_REG));
}
