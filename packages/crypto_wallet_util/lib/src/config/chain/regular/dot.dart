/// @docImport 'package:crypto_wallet_util/src/wallets/dot.dart';
library;

import 'package:crypto_wallet_util/src/config/chain/type/chain_type.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/address.dart';

/// Provide default config for **dot**, address type is [AddressType.REGULAR], bip44 path is [DOT_PATH].  
/// Testnet and mainnet share the same setting. Use [mainnet] to instantiate [DotCoin].
class DOTChain extends ConfChain {
  DOTChain()
      : super(
            name: 'dot',
            mainnet: WalletSetting(
              regExp: DOT_ADDRESS_REG,
              bip44Path: DOT_PATH,
              addressType: AddressType.REGULAR,
            ),
            testnet: WalletSetting(
              regExp: DOT_ADDRESS_REG,
              bip44Path: DOT_PATH,
              addressType: AddressType.REGULAR,
            ));
}
