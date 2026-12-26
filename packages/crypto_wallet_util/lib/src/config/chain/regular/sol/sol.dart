/// @docImport 'package:crypto_wallet_util/src/wallets/sol.dart';
library;

import 'package:bs58check/bs58check.dart' show base58;
import 'package:crypto_wallet_util/src/config/chain/type/chain_type.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/address.dart';

/// Provide default config for **sol**, address type is [AddressType.REGULAR], bip44 path is [SOL_PATH].  
/// Testnet and mainnet share the same setting. Use [mainnet] to instantiate [SolCoin].
class SOLChain extends ConfChain {
  SOLChain()
      : super(
          name: 'sol',
          mainnet: WalletSetting(
              regExp: SOL_ADDRESS_REG,
              addressValidator: _validate,
              bip44Path: SOL_PATH,
              addressType: AddressType.REGULAR),
          testnet: WalletSetting(
              regExp: SOL_ADDRESS_REG,
              addressValidator: _validate,
              bip44Path: SOL_PATH,
              addressType: AddressType.REGULAR),
        );

  static bool _validate(String address) => base58.decode(address).length == 32;
}
