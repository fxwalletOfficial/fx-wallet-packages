import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:crypto_wallet_util/src/config/chain/chain_name.dart';

/// Provide default config for **karlsen**, address type is [AddressType.KAS], bip44 path is [KLS_PATH].  
/// Testnet and mainnet share the same setting. Use [mainnet] to instantiate [KasCoin].
class KLSChain extends ConfChain {
  KLSChain()
      : super(
          name: KLS_CHAIN_NAME,
          mainnet: WalletSetting(
            bip44Path: KLS_PATH,
            prefix: KLS_PREFIX,
            privateKeyPrefix: KLS_PREFIX,
            addressType: AddressType.KAS,
          ),
          testnet: WalletSetting(
            bip44Path: KLS_PATH,
            prefix: KLS_PREFIX,
            privateKeyPrefix: KLS_PREFIX,
            addressType: AddressType.KAS,
          ),
        );
}
