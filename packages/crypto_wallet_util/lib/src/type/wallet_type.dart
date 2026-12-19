import 'dart:typed_data';

import 'package:crypto_wallet_util/src/config/config.dart';
import 'package:crypto_wallet_util/src/utils/bip32/bip32.dart' show NetworkType;
import 'package:crypto_wallet_util/src/utils/utils.dart';

class WalletSetting {
  /// [WalletSetting] stores the essential information required for wallet generation.
  /// [bip44Path]     m/44'/60'/0'/0/0
  /// [prefix]        ckb, kaspa...
  /// [addressType]   bech32, base58.. For further details, refer to [AddressType].
  /// [networkType]   default bitcoin type.
  /// [bech32Length]  Employed for bech32 address verification.
  /// [regExp]        A regular expression for addresses, utilized in address verification.
  ///
  final String bip44Path;
  String prefix;
  AddressType addressType;
  NetworkType? networkType;
  int bech32Length;
  String regExp;

  /// Optional decoding check after a regular address matches [regExp].
  final bool Function(String)? addressValidator;

  /// Fallback prefix for private key imports and address validation only. Mnemonic derivation uses [prefix].
  final String? privateKeyPrefix;

  /// Bitcoin-family network for validation and private key imports only. Legacy derivation still reads [networkType].
  final NetworkType? privateKeyNetwork;

  WalletSetting(
      {required this.bip44Path,
      this.prefix = '',
      this.networkType,
      this.bech32Length = 38,
      this.regExp = COMMON_REG,
      this.addressValidator,
      this.privateKeyPrefix,
      this.privateKeyNetwork,
      this.addressType = AddressType.NONE});
}

abstract class WalletType {
  /// Null for wallets imported directly from a private key.
  late final String? mnemonic;
  late final Uint8List _privateKey;

  /// Callers can clear exported bytes without modifying the wallet.
  Uint8List get privateKey => Uint8List.fromList(_privateKey);

  /// Keep direct assignment on the same one-time import path as each wallet's factory.
  set privateKey(Uint8List value) => initFromPrivateKey(value);

  WalletType();

  Uint8List get publicKey => privateKeyToPublicKey(privateKey);
  String get address => publicKeyToAddress(publicKey);

  Future<void> initFromMnemonic(String mnemonic) async {
    _privateKey = await mnemonicToPrivateKey(mnemonic);
    this.mnemonic = mnemonic;
  }

  void initFromPrivateKey(Uint8List privateKey) {
    _privateKey = Uint8List.fromList(privateKey);
    mnemonic = null;
  }

  Future<String> mnemonicToAddress(String mnemonic) async {
    final privateKey = await mnemonicToPrivateKey(mnemonic);
    final publicKey = privateKeyToPublicKey(privateKey);
    return publicKeyToAddress(publicKey);
  }

  Future<Uint8List> mnemonicToPrivateKey(String mnemonic);
  Uint8List privateKeyToPublicKey(Uint8List privateKey);
  String publicKeyToAddress(Uint8List publicKey);
  String sign(String message);
  bool verify(String signature, String message);
}
