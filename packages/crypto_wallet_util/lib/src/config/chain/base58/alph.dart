/// @docImport 'package:crypto_wallet_util/src/wallets/alph.dart';
library;

import 'package:crypto_wallet_util/src/config/chain/type/chain_type.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/address.dart';

/// Provide default config for **alph**, address type is [AddressType.BASE58], bip44 path is [ALPH_PATH].  
/// Testnet and mainnet share the same setting. Use [mainnet] to instantiate [AlphCoin].
class ALPHChain extends ConfChain {
  ALPHChain()
      : super(
            name: 'alph',
            mainnet: WalletSetting(
                addressType: AddressType.BASE58,
                bip44Path: ALPH_PATH,
                regExp: ALPH_ADDRESS_REG),
            testnet: WalletSetting(
                addressType: AddressType.BASE58,
                bip44Path: ALPH_PATH,
                regExp: ALPH_ADDRESS_REG));
}
