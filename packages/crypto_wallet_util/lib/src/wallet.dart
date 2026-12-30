import 'package:blockchain_utils/blockchain_utils.dart' show Bip39Mnemonic, Bip39MnemonicValidator;
import 'package:crypto_wallet_util/src/config/chain/chain_configs.dart' show createWalletConfig;
import 'package:crypto_wallet_util/src/config/chain/chain_name.dart';
import 'package:crypto_wallet_util/src/config/config.dart';
import 'package:crypto_wallet_util/src/type/type.dart';
import 'package:crypto_wallet_util/src/utils/bip39/bip39.dart';
import 'package:crypto_wallet_util/wallets.dart';
import 'package:unorm_dart/unorm_dart.dart' as unicode;

/// Here is provided a suite of methods for the swift generation of [WalletType].
/// You can utilize the [Wallet] enumerated to generate the corresponding wallets,
/// either through a **mnemonic** or a **privateKey**.
enum Wallet {
  DOT,
  XRP,
  SUI,
  SC,
  SCP,
  CKB,
  HNS,
  ALPH,
  ATOM,
  SEI,
  KAVA,
  KAS,
  KLS,
  SOL,
  NEAR,
  APTOS,
  FIL,
  ETH,
  ICP,
  ALGO,
  TRX,
  BTC,
  BTCB2,
  DOGE,
  LTC,
  BCH,
  TAPROOT,
  NANO,
  NONE,
}

/// Restore a wallet without silently redirecting an existing account.
///
/// Set [standard] explicitly for a new import that uses canonical names and
/// NFKD with the English BIP39 list. Default recovery also accepts valid
/// non-English phrases verbatim. For ambiguous inputs, use [restoreLegacyMnemonicWallet].
/// An explicit [walletSetting] always takes precedence over name resolution.
Future<WalletType> getMnemonicWallet(
  String coin,
  String mnemonic, {
  WalletSetting? walletSetting,
  bool standard = false,
}) async {
  final name = canonicalChainName(coin);
  final wallet = _walletForName(name);
  final normalized = unicode.nfkd(mnemonic);
  // SOL's old fallback was invalid. Default DOT uses sr25519 and never consults the BIP44 path.
  if (!standard && walletSetting == null && coin != name && wallet != Wallet.SOL && wallet != Wallet.DOT) {
    final old = createWalletConfig(coin).mainnet;
    final setting = createWalletConfig(name).mainnet;
    if (old.bip44Path != setting.bip44Path || old.prefix != setting.prefix) {
      throw ArgumentError('Ambiguous historical chain name. Choose standard import or verify the original account.');
    }
  }
  if (!standard && mnemonic != normalized) {
    throw ArgumentError('Mnemonic normalization changes the input. Choose standard import or verify the original account.');
  }
  // Sia also supports its own 28/29-word recovery format.
  final sia = (wallet == Wallet.SC || wallet == Wallet.SCP) && const {28, 29}.contains(normalized.split(' ').length);
  if (!sia && !BIP39.validateMnemonic(normalized)) {
    // The multilingual validator folds whitespace. Never validate one phrase and derive from a different one.
    if (standard || Bip39Mnemonic.fromString(mnemonic).toStr() != mnemonic || !Bip39MnemonicValidator().isValid(mnemonic)) {
      throw const FormatException('Invalid mnemonic');
    }
  }
  return _deriveMnemonicWallet(wallet, name, normalized, walletSetting);
}

/// Replay the original spelling, bytes and optional saved derivation settings.
/// Never return a wallet that does not match the locally recorded [expectedAddress].
Future<WalletType> restoreLegacyMnemonicWallet(
  String coin,
  String mnemonic, {
  required String expectedAddress,
  WalletSetting? walletSetting,
}) async {
  if (expectedAddress.isEmpty) throw ArgumentError('Missing original address');
  final type = _walletForName(historicalChainName(coin));
  if (type == Wallet.CKB) {
    return CkbCoin.restoreMnemonic(mnemonic, walletSetting ?? createWalletConfig(coin).mainnet, expectedAddress);
  }
  final wallet = await _deriveMnemonicWallet(type, coin, mnemonic, walletSetting);
  if (wallet.address != expectedAddress) throw StateError('Restored account does not match the original address');
  return wallet;
}

Future<WalletType> _deriveMnemonicWallet(Wallet wallet, String coin, String mnemonic, WalletSetting? walletSetting) {
  final setting = walletSetting ?? createWalletConfig(coin).mainnet;
  switch (wallet) {
    case Wallet.NONE:
      throw Exception('Unsupported chain');
    case Wallet.DOT:
      return DotCoin.fromMnemonic(mnemonic, setting);
    case Wallet.XRP:
      return XrpCoin.fromMnemonic(mnemonic, setting);
    case Wallet.SUI:
      return SuiCoin.fromMnemonic(mnemonic, setting);
    case Wallet.SC:
      return SiaCoin.fromMnemonic(mnemonic, setting);
    case Wallet.SCP:
      return SiaCoin.fromMnemonic(mnemonic, setting);
    case Wallet.CKB:
      return CkbCoin.fromMnemonic(mnemonic, setting);
    case Wallet.HNS:
      return HnsCoin.fromMnemonic(mnemonic, setting);
    case Wallet.ALPH:
      return AlphCoin.fromMnemonic(mnemonic, setting);
    case Wallet.ATOM:
      return Cosmos.fromMnemonic(mnemonic, setting);
    case Wallet.SEI:
      return Cosmos.fromMnemonic(mnemonic, setting);
    case Wallet.KAVA:
      return Cosmos.fromMnemonic(mnemonic, setting);
    case Wallet.KAS:
      return KasCoin.fromMnemonic(mnemonic, setting);
    case Wallet.KLS:
      return KasCoin.fromMnemonic(mnemonic, setting);
    case Wallet.SOL:
      return SolCoin.fromMnemonic(mnemonic, setting);
    case Wallet.NEAR:
      return NearCoin.fromMnemonic(mnemonic, setting);
    case Wallet.APTOS:
      return AptosCoin.fromMnemonic(mnemonic, setting);
    case Wallet.FIL:
      return FileCoin.fromMnemonic(mnemonic, setting);
    case Wallet.ETH:
      return EthCoin.fromMnemonic(mnemonic, setting);
    case Wallet.ICP:
      return IcpCoin.fromMnemonic(mnemonic, setting);
    case Wallet.ALGO:
      return AlgoCoin.fromMnemonic(mnemonic, setting);
    case Wallet.TRX:
      return TrxCoin.fromMnemonic(mnemonic, setting);
    case Wallet.BTC:
      return BtcCoin.fromMnemonic(mnemonic, setting);
    case Wallet.BTCB2:
      return Btcb2Coin.fromMnemonic(mnemonic, setting);
    case Wallet.DOGE:
      return DogeCoin.fromMnemonic(mnemonic, setting);
    case Wallet.LTC:
      return LtcCoin.fromMnemonic(mnemonic, setting);
    case Wallet.BCH:
      return BchCoin.fromMnemonic(mnemonic, setting);
    case Wallet.TAPROOT:
      return BtcCoin.fromMnemonic(mnemonic, walletSetting, true);
    case Wallet.NANO:
      return NanoCoin.fromMnemonic(mnemonic, setting);
  }
}

WalletType getPrivateKeyWallet(
  String coin,
  String privateKey, {
  WalletSetting? walletSetting,
}) {
  final wallet = getWallet(coin);
  // Historically these imports use built-ins even if the public registry contains a custom entry with the same name.
  final setting = walletSetting ??
      switch (wallet) {
        Wallet.BTC => BTCChain().mainnet,
        Wallet.BCH => BCHChain().mainnet,
        Wallet.DOGE => DOGEChain().mainnet,
        Wallet.FIL => FILChain().mainnet,
        Wallet.KAS => KASChain().mainnet,
        Wallet.KLS => KLSChain().mainnet,
        Wallet.SOL when coin == 'sol' => SOLChain().mainnet,
        Wallet.TRX when coin == 'trx' => TRXChain().mainnet,
        Wallet.XRP when coin == 'xrp' => XRPChain().mainnet,
        _ => createWalletConfig(coin).mainnet,
      };
  switch (wallet) {
    case Wallet.NONE:
      throw Exception('Unsupported chain');
    case Wallet.DOT:
      return DotCoin.fromPrivateKey(privateKey, setting);
    case Wallet.XRP:
      return XrpCoin.fromPrivateKey(privateKey, setting);
    case Wallet.SUI:
      return SuiCoin.fromPrivateKey(privateKey, setting);
    case Wallet.SC:
      return SiaCoin.fromPrivateKey(privateKey, setting);
    case Wallet.SCP:
      return SiaCoin.fromPrivateKey(privateKey, setting);
    case Wallet.CKB:
      return CkbCoin.fromPrivateKey(privateKey, setting);
    case Wallet.HNS:
      return HnsCoin.fromPrivateKey(privateKey, setting);
    case Wallet.ALPH:
      return AlphCoin.fromPrivateKey(privateKey, setting);
    case Wallet.ATOM:
      return Cosmos.fromPrivateKey(privateKey, setting);
    case Wallet.SEI:
      return Cosmos.fromPrivateKey(privateKey, setting);
    case Wallet.KAVA:
      return Cosmos.fromPrivateKey(privateKey, setting);
    case Wallet.KAS:
      return KasCoin.fromPrivateKey(privateKey, setting);
    case Wallet.KLS:
      return KasCoin.fromPrivateKey(privateKey, setting);
    case Wallet.SOL:
      return SolCoin.fromPrivateKey(privateKey, setting);
    case Wallet.NEAR:
      return NearCoin.fromPrivateKey(privateKey, setting);
    case Wallet.APTOS:
      return AptosCoin.fromPrivateKey(privateKey, setting);
    case Wallet.FIL:
      return FileCoin.fromPrivateKey(privateKey, setting);
    case Wallet.ETH:
      return EthCoin.fromPrivateKey(privateKey, setting);
    case Wallet.ICP:
      return IcpCoin.fromPrivateKey(privateKey, setting);
    case Wallet.ALGO:
      return AlgoCoin.fromPrivateKey(privateKey, setting);
    case Wallet.TRX:
      return TrxCoin.fromPrivateKey(privateKey, setting);
    case Wallet.BTC:
      return BtcCoin.fromPrivateKey(privateKey, setting);
    case Wallet.BTCB2:
      return Btcb2Coin.fromPrivateKey(privateKey, setting);
    case Wallet.DOGE:
      return DogeCoin.fromPrivateKey(privateKey, setting);
    case Wallet.LTC:
      return LtcCoin.fromPrivateKey(privateKey, setting);
    case Wallet.BCH:
      return BchCoin.fromPrivateKey(privateKey, setting);
    case Wallet.TAPROOT:
      return BtcCoin.fromPrivateKey(privateKey, walletSetting, true);
    case Wallet.NANO:
      return NanoCoin.fromPrivateKey(privateKey, setting);
  }
}

Wallet getWallet(coin) => _walletForName(canonicalChainName(coin));

Wallet _walletForName(String name) {
  if (name == KAS_CHAIN_NAME) return Wallet.KAS;
  if (name == KLS_CHAIN_NAME) return Wallet.KLS;
  final ticker = name.toUpperCase();
  return Wallet.values.firstWhere((wallet) => wallet.name == ticker, orElse: () => Wallet.NONE);
}

List<String> supportCrypto() => Wallet.values.map((wallet) => wallet.name).toList();
