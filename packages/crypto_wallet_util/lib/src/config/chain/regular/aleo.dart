import 'package:crypto_wallet_util/src/config/chain/type/chain_type.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/address.dart';

/// Provide default config for **aleo**, address type is [AddressType.REGULAR], bip44 path is [BTC_PATH].  
/// Testnet and mainnet share the same setting. 
class ALEOChain extends ConfChain {
  ALEOChain()
      : super(
          name: 'aleo',
          mainnet: WalletSetting(
              bip44Path: BTC_PATH,
              addressType: AddressType.REGULAR,
              regExp: ALEO_REG),
          testnet: WalletSetting(
              bip44Path: BTC_PATH,
              addressType: AddressType.REGULAR,
              regExp: ALEO_REG),
        );
}
