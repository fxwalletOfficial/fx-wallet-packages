import 'dart:typed_data';

import 'package:blockchain_utils/blockchain_utils.dart'
    show
        BLAKE2b,
        Ed25519Blake2bPrivateKey,
        Ed25519Blake2bPublicKey,
        NanoAddrEncoder;
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';

/// Create a **nano** wallet using mnemonic or private key,
/// with a signature algorithm of Ed25519 over Blake2b-512 (Nano's variant of [ED25519]).
///
/// Keys follow the BIP39 + SLIP-10 scheme Nano wallets use: the account key is
/// the hardened path [NANO_PATH] (`m/44'/165'/0'`), and the address is the
/// `nano_` encoding of the 32-byte public key.
class NanoCoin extends WalletType {
  final _default = WalletSetting(bip44Path: NANO_PATH, prefix: NANO_PREFIX);
  WalletSetting? setting;

  NanoCoin({setting}) {
    this.setting = setting ?? _default;
  }

  static Future<NanoCoin> fromMnemonic(
    String mnemonic, [
    WalletSetting? setting,
  ]) async {
    final wallet = NanoCoin(setting: setting);
    await wallet.initFromMnemonic(mnemonic);
    return wallet;
  }

  factory NanoCoin.fromPrivateKey(
    dynamic privateKey, [
    WalletSetting? setting,
  ]) {
    final wallet = NanoCoin(setting: setting);
    final key = dynamicToUint8List(privateKey);
    if (key.length != 32) throw Exception('Unsupported private key');
    wallet.initFromPrivateKey(key);
    return wallet;
  }

  static BLAKE2b _blake2b512() => BLAKE2b(digestLength: 64);

  @override
  Future<Uint8List> mnemonicToPrivateKey(String mnemonic) async {
    final privateKey = await HDWallet.bip44DerivePath(
      mnemonic,
      setting!.bip44Path,
    );
    return Uint8List.fromList(privateKey);
  }

  @override
  Uint8List privateKeyToPublicKey(Uint8List privateKey) {
    final publicKey = Ed25519Blake2bPrivateKey.fromBytes(privateKey).publicKey;
    // Drop the one-byte Ed25519 prefix of the compressed form.
    return Uint8List.fromList(publicKey.compressed.sublist(1));
  }

  @override
  String publicKeyToAddress(Uint8List publicKey) {
    return NanoAddrEncoder().encodeKey(publicKey);
  }

  /// Sign [message] (hex, usually a 32-byte block hash) and return the
  /// 64-byte signature as hex.
  @override
  String sign(String message) {
    final signature = Ed25519Blake2bPrivateKey.fromBytes(
      privateKey,
    ).privateKey.sign(dynamicToUint8List(message), _blake2b512);
    return dynamicToString(Uint8List.fromList(signature));
  }

  @override
  bool verify(String signature, String message) {
    try {
      return Ed25519Blake2bPublicKey.fromBytes(publicKey).publicKey.verify(
        dynamicToUint8List(message),
        dynamicToUint8List(signature),
        _blake2b512,
      );
    } catch (_) {
      return false;
    }
  }
}
