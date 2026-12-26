import 'package:crypto_wallet_util/src/config/chain/chain_name.dart';
import 'package:crypto_wallet_util/src/config/chain/chains.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart' show WalletSetting;
import 'package:crypto_wallet_util/src/utils/bip32/bip32.dart' show Bip32Type, NetworkType;

// Keep the registration order. Several chains share a path and the first match wins.
final _builtIns = <ConfChain>{
  // btc type address
  LTCChain(),
  DOGEChain(),
  BTCChain(),
  BTCB2Chain(),
  BCHChain(),
  BELChain(),
  // bech32 type address
  CKBChain(),
  HNSChain(),
  // cosmos type address
  ATOMChain(),
  KAVAChain(),
  SEIChain(),
  // eth type address
  ETHChain(),
  // kas type address
  KASChain(),
  KLSChain(),
  // sol type address
  SOLChain(),
  TONChain(),
  // base58 type address
  ALPHChain(),
  // base32 type address
  FILChain(),
  // regular type address
  ALEOChain(),
  APTOSChain(),
  DOTChain(),
  NEARChain(),
  SCChain(),
  SCPChain(),
  SUIChain(),
  TRXChain(),
  XRPChain(),
  ICPChain(),
  ALGOChain(),
  NANOChain(),
  // none type
  DefaultChain(),
};

/// Chain config list supported in this repository.
final List<ConfChain> chainConfigs = _builtIns.toList();

/// Snapshot the effective defaults at import time, including caller-configured networks.
ConfChain createWalletConfig(String name) {
  final config = getChainConfig(name);
  // Keep custom registrations by reference. Fresh fallback validators capture their own setting.
  if (!_builtIns.contains(config)) return config;
  return ConfChain(name: config.name, mainnet: _copySetting(config.mainnet), testnet: _copySetting(config.testnet));
}

WalletSetting _copySetting(WalletSetting source) => WalletSetting(
  bip44Path: source.bip44Path,
  prefix: source.prefix,
  addressType: source.addressType,
  networkType: _copyNetwork(source.networkType),
  bech32Length: source.bech32Length,
  regExp: source.regExp,
  addressValidator: source.addressValidator,
  privateKeyPrefix: source.privateKeyPrefix,
  privateKeyNetwork: _copyNetwork(source.privateKeyNetwork),
);

NetworkType? _copyNetwork(NetworkType? source) {
  if (source == null) return null;
  return NetworkType(
    messagePrefix: source.messagePrefix,
    bech32: source.bech32,
    prefix: source.prefix,
    bip32: Bip32Type(public: source.bip32.public, private: source.bip32.private),
    pubKeyHash: source.pubKeyHash,
    scriptHash: source.scriptHash,
    wif: source.wif,
  );
}

/// Obtain chain configuration through unique index [name].
ConfChain getChainConfig(String name) {
  final lookup = historicalChainName(name);
  if (lookup == KAS_CHAIN_NAME) return KASChain();
  if (lookup == KLS_CHAIN_NAME) return KLSChain();
  if (lookup == 'scp') return SCPChain();
  if (lookup == BTCB2_CHAIN_NAME) return BTCB2Chain();
  for (final chainConfig in chainConfigs) {
    if (chainConfig.name == lookup) {
      return _walletConfig(chainConfig);
    }
  }
  // Preserve the original derivation fallback while retaining the name for validation and FIL private key imports.
  return DefaultChain(requestedName: name);
}

/// get chain configuration by bip44Path
ConfChain getChainConfigByBip44Path(String bip44Path) {
  for (final chainConfig in chainConfigs) {
    if (chainConfig.mainnet.bip44Path == bip44Path) {
      return _walletConfig(chainConfig);
    }
  }
  return DefaultChain();
}

// These wallets read mutable network parameters whenever their address is requested.
// A lookup must not let one import change other wallets or the validation registry.
ConfChain _walletConfig(ConfChain chain) => switch (chain) {
  CKBChain() => CKBChain(),
  LTCChain() => LTCChain(),
  FILChain() => FILChain(),
  _ => chain,
};
