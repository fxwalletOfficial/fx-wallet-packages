import 'dart:typed_data';

import 'package:crypto_wallet_util/src/forked_lib/xrpl_dart/xrpl_dart.dart';

import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';

/// Create a **xrp** wallet using mnemonic or private key,
/// with a signature algorithm of [EcdaSignature].
class XrpCoin extends WalletType {
  final _default = WalletSetting(bip44Path: XRP_PATH);
  WalletSetting? setting;
  XrpCoin({setting}) {
    this.setting = setting ?? _default;
  }

  static Future<XrpCoin> fromMnemonic(String mnemonic,
      [WalletSetting? setting]) async {
    final wallet = XrpCoin(setting: setting);
    await wallet.initFromMnemonic(mnemonic);
    return wallet;
  }

  factory XrpCoin.fromPrivateKey(dynamic privateKey, [WalletSetting? setting]) {
    final wallet = XrpCoin(setting: setting);
    wallet.initFromPrivateKey(dynamicToUint8List(privateKey));
    return wallet;
  }

  @override
  Future<Uint8List> mnemonicToPrivateKey(String mnemonic) async {
    return HDWallet.bip32DerivePath(mnemonic, setting!.bip44Path);
  }

  @override
  Uint8List privateKeyToPublicKey(Uint8List privateKey) {
    final wallet = privateKeyToWallet(privateKey);
    final publicKey = wallet.getPublic().toBytes();
    return Uint8List.fromList(publicKey);
  }

  @override
  String publicKeyToAddress(Uint8List publicKey) {
    final pubKey = XRPPublicKey.fromBytes(publicKey);
    return pubKey.toAddress().toString();
  }

  @override
  String sign(String message) {
    // XrpTxData txData
    final wallet = privateKeyToWallet(privateKey);
    return wallet.sign(message);
  }

  @override
  bool verify(String signature, String message) {
    final pubKey = XRPPublicKey.fromBytes(publicKey);
    return pubKey.verifySignature(message, signature);
  }

  XRPPrivateKey privateKeyToWallet(Uint8List privateKey) {
    // A raw 32-byte scalar can itself start with the 0x00 version byte.
    if (privateKey.length == 32) {
      return XRPPrivateKey.fromBytes(privateKey, algorithm: XRPKeyAlgorithm.secp256k1);
    }
    if (privateKey.length == 33 && privateKey.first == 0) {
      return XRPPrivateKey.fromBytes(privateKey);
    }
    throw ArgumentError('Expected a 32-byte XRP key or a 33-byte key with a 0x00 prefix');
  }
}
