import 'package:crypto_wallet_util/src/config/chain/btc/bch.dart';
import 'package:crypto_wallet_util/src/config/chain/btc/btc.dart';
import 'package:crypto_wallet_util/src/config/chain/btc/doge.dart';
import 'package:crypto_wallet_util/src/config/chain/btc/ltc.dart';
import 'package:crypto_wallet_util/src/config/chain/chain_configs.dart';
import 'package:crypto_wallet_util/src/config/chain/chain_name.dart';
import 'package:crypto_wallet_util/src/config/chain/type/chain_type.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/address.dart';

/// Keep the fallback derivation settings even when the address validator recognizes the chain.
class DefaultChain extends ConfChain {
  DefaultChain({String? requestedName})
      : super(
          name: 'default',
          mainnet: _setting(requestedName, testnet: false),
          testnet: _setting(requestedName, testnet: true),
        );

  static WalletSetting _setting(String? requestedName, {required bool testnet}) {
    final name = requestedName == null ? null : canonicalChainName(requestedName);
    // Mixed-case CKB and LTC Taproot settings historically derived accounts on BTC_PATH.
    if (name == 'ltc') {
      final chain = LTCChain();
      return WalletSetting(
        bip44Path: BTC_PATH,
        addressType: AddressType.BTC,
        networkType: (testnet ? chain.testnet : chain.mainnet).networkType,
      );
    }
    if (name == 'ckb') {
      return WalletSetting(
        bip44Path: BTC_PATH,
        addressType: AddressType.BECH32,
        bech32Length: 42,
        prefix: testnet ? CKB_TESTNET_PREFIX : CKB_PREFIX,
      );
    }
    // Do not populate networkType or change the path used by existing mnemonic wallets.
    final bitcoinChain = switch (name) {
      'btc' || 'taproot' => BTCChain(),
      'bch' => BCHChain(),
      'doge' => DOGEChain(),
      _ => null,
    };
    if (bitcoinChain != null) {
      final network = (testnet ? bitcoinChain.testnet : bitcoinChain.mainnet).networkType!;
      late final WalletSetting setting;
      setting = WalletSetting(
        bip44Path: BTC_PATH,
        privateKeyNetwork: network,
        addressValidator: (address) => AddressUtils.checkBtcAddress(address, setting.networkType ?? network),
      );
      return setting;
    }

    if (name == KAS_CHAIN_NAME || name == KLS_CHAIN_NAME) {
      // Only short aliases had a private key prefix. Mixed-case full names must keep
      // the legacy empty prefix on reimport, even though validation knows the chain.
      final prefix = name == KAS_CHAIN_NAME ? KAS_PREFIX : KLS_PREFIX;
      final shortAlias = requestedName?.toLowerCase() != name;
      late final WalletSetting setting;
      setting = WalletSetting(
        bip44Path: BTC_PATH,
        privateKeyPrefix: shortAlias ? prefix : null,
        addressValidator: (address) => AddressUtils.checkKasAddress(address, setting.prefix.isEmpty ? prefix : setting.prefix),
      );
      return setting;
    }

    final isFilecoin = name == 'fil';
    final filPrefix = testnet ? FILECOIN_PREFIX_TESTNET : FILECOIN_PREFIX_MAINNET;
    // Filecoin validation must see any explicit prefix set after lookup.
    late final WalletSetting setting;
    setting = WalletSetting(
      bip44Path: BTC_PATH,
      addressType: AddressType.NONE,
      privateKeyPrefix: isFilecoin ? filPrefix : null,
      addressValidator: isFilecoin
          ? (address) => AddressUtils.checkFilecoinAddress(address, setting)
          : _addressValidator(name, testnet: testnet),
    );
    return setting;
  }

  static bool Function(String)? _addressValidator(String? name, {required bool testnet}) {
    if (!const {'sol', 'trx', 'xrp', 'nano'}.contains(name)) return null;

    return (address) {
      for (final chain in chainConfigs) {
        if (chain.name == name) {
          return AddressUtils.checkAddressValid(address, testnet ? chain.testnet : chain.mainnet);
        }
      }
      return false;
    };
  }
}
