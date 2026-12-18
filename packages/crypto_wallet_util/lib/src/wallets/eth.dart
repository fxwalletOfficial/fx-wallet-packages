import 'dart:typed_data';

import 'package:blockchain_utils/blockchain_utils.dart' show Secp256k1PublicKey;
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';

/// Create a **eth** wallet using mnemonic or private key,
/// with a signature algorithm of [EcdaSignature] and an address type of eth.
class EthCoin extends WalletType {
  final _default = WalletSetting(bip44Path: ETH_PATH);
  WalletSetting? setting;

  EthCoin({setting}) {
    this.setting = setting ?? _default;
  }

  static Future<EthCoin> fromMnemonic(String mnemonic,
      [WalletSetting? setting]) async {
    final wallet = EthCoin(setting: setting);
    await wallet.initFromMnemonic(mnemonic);
    return wallet;
  }

  factory EthCoin.fromPrivateKey(dynamic privateKey, [WalletSetting? setting]) {
    final wallet = EthCoin(setting: setting);
    wallet.initFromPrivateKey(dynamicToUint8List(privateKey));
    return wallet;
  }

  @override
  Future<Uint8List> mnemonicToPrivateKey(String mnemonic) async {
    return HDWallet.bip32DerivePath(mnemonic, setting!.bip44Path);
  }

  @override
  Uint8List privateKeyToPublicKey(Uint8List privateKey) {
    return EcdaSignature.privateKeyToPublicKey(privateKey);
  }

  @override
  String publicKeyToAddress(Uint8List publicKey) {
    final encoded = publicKey.length == 64 ? [0x04, ...publicKey] : publicKey;
    final compressed = encoded.length == 33 && (encoded.first == 0x02 || encoded.first == 0x03);
    if (!compressed && !(encoded.length == 65 && encoded.first == 0x04)) {
      throw ArgumentError('Invalid secp256k1 public key encoding');
    }
    final Secp256k1PublicKey point;
    try {
      point = Secp256k1PublicKey.fromBytes(encoded);
    } catch (_) {
      throw ArgumentError('Invalid secp256k1 public key');
    }
    final addressBytes = getKeccakDigest(Uint8List.fromList(point.uncompressed.sublist(1)));
    return addressBytes.sublist(12).toHex();
  }

  @override
  String sign(String message) {
    return EcdaSignature.sign(message, privateKey).getSignature();
  }

  String signForSponsor(String message) {
    return EcdaSignature.signForEth(message.toUint8List(), privateKey)
        .getSignature();
  }

  @override
  bool verify(String signature, String message) {
    return EcdaSignature.verify(message, publicKey, signature);
  }
}
