import 'package:crypto_wallet_util/src/config/chain/type/chain_type.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/address.dart';

/// Provide default config for **ton**, address type is [AddressType.REGULAR], bip44 path is [SOL_PATH].  
/// Testnet and mainnet share the same setting. 
class TONChain extends ConfChain {
  TONChain()
      : super(
            name: 'ton',
            mainnet: WalletSetting(
                bip44Path: SOL_PATH, addressType: AddressType.TON),
            testnet: WalletSetting(
                bip44Path: SOL_PATH, addressType: AddressType.TON));
}
