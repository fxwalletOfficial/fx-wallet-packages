import 'package:crypto_wallet_util/src/config/chain/type/chain_type.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/address.dart';

/// Both CKB networks use the same derivation path but distinct address prefixes.
class CKBChain extends ConfChain {
  CKBChain()
      : super(
            name: 'ckb',
            mainnet: WalletSetting(
              bip44Path: CKB_PATH,
              addressType: AddressType.BECH32,
              bech32Length: 42,
              prefix: CKB_PREFIX,
            ),
            testnet: WalletSetting(
              bip44Path: CKB_PATH,
              addressType: AddressType.BECH32,
              bech32Length: 42,
              prefix: CKB_TESTNET_PREFIX,
            ));
}
