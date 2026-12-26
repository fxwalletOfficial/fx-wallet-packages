/// @docImport 'package:crypto_wallet_util/src/wallets/sc.dart';
library;

import 'package:crypto_wallet_util/src/config/chain/type/chain_type.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/address.dart';

/// Provide default config for **sc**, address type is [AddressType.REGULAR], bip44 path is [BTC_PATH].  
/// Testnet and mainnet share the same setting. Use [mainnet] to instantiate [SiaCoin].
class SCChain extends ConfChain {
  SCChain()
      : super(
            name: 'sc',
            mainnet: WalletSetting(
                bip44Path: BTC_PATH,
                addressType: AddressType.REGULAR,
                regExp: SC_ADDRESS_REG),
            testnet: WalletSetting(
                bip44Path: BTC_PATH,
                addressType: AddressType.REGULAR,
                regExp: SC_ADDRESS_REG));
}
