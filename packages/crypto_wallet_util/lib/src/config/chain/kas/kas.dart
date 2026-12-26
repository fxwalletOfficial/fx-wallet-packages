/// @docImport 'package:crypto_wallet_util/src/wallets/kas.dart';
library;

import 'package:crypto_wallet_util/src/config/chain/chain_name.dart';
import 'package:crypto_wallet_util/src/config/chain/type/chain_type.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/address.dart';

/// Provide default config for **kaspa**, address type is [AddressType.KAS], bip44 path is [KAS_PATH].  
/// Testnet and mainnet share the same setting. Use [mainnet] to instantiate [KasCoin].
class KASChain extends ConfChain {
  KASChain()
      : super(
            name: KAS_CHAIN_NAME,
            mainnet: WalletSetting(
              bip44Path: KAS_PATH,
              prefix: KAS_PREFIX,
              privateKeyPrefix: KAS_PREFIX,
              addressType: AddressType.KAS,
            ),
            testnet: WalletSetting(
              bip44Path: KAS_PATH,
              prefix: KAS_PREFIX,
              privateKeyPrefix: KAS_PREFIX,
              addressType: AddressType.KAS,
            ));
}
