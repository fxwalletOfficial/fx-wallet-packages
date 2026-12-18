import 'dart:typed_data';

import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/bip32/bip32.dart' show NetworkType;
import 'package:crypto_wallet_util/src/utils/utils.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';

import 'package:crypto_wallet_util/src/forked_lib/bitcoin_flutter/src/payments/p2pkh.dart';
import 'package:crypto_wallet_util/src/forked_lib/bitcoin_base_hd/src/crypto/keypair/ec_private.dart';

/// Create a **btc** wallet using mnemonic or private key,
/// with a signature algorithm of [EcdaSignature] or [Schnorr] and an address type of [btc]
class BtcCoin extends WalletType {
  final _default = WalletSetting(bip44Path: BTC_PATH, addressType: AddressType.BTC);
  final _taproot = WalletSetting(bip44Path: TAPROOT_PATH);
  final isTaproot;
  WalletSetting? setting;
  NetworkType? _importNetwork;
  BtcCoin({WalletSetting? setting, this.isTaproot = false}) {
    // Keep the caller's setting by reference so any later network state
    // (`networkType`) stays observable. The network and derivation scheme are
    // independent choices: a caller may pass BTCChain().testnet to select
    // testnet, but Taproot keys must still derive on the BIP86 path — that is
    // handled in [mnemonicToPrivateKey] rather than by copying the setting.
    this.setting = setting ?? (isTaproot ? _taproot : _default);
  }

  static Future<BtcCoin> fromMnemonic(
    String mnemonic, [
    WalletSetting? setting,
    bool isTaproot = false,
  ]) async {
    final wallet = BtcCoin(setting: setting, isTaproot: isTaproot);
    await wallet.initFromMnemonic(mnemonic);
    return wallet;
  }

  factory BtcCoin.fromPrivateKey(
    dynamic privateKey, [
    WalletSetting? setting,
    bool isTaproot = false,
  ]) {
    final wallet = BtcCoin(setting: setting, isTaproot: isTaproot);
    wallet.initFromPrivateKey(dynamicToUint8List(privateKey));
    return wallet;
  }

  @override
  void initFromPrivateKey(Uint8List privateKey) {
    super.initFromPrivateKey(privateKey);
    _importNetwork = setting?.privateKeyNetwork;
  }

  @override
  Future<Uint8List> mnemonicToPrivateKey(String mnemonic) async {
    // Taproot always derives on the BIP86 path, independent of the network
    // carried by [setting]; other script types honour the setting's path.
    final path = isTaproot ? TAPROOT_PATH : setting!.bip44Path;
    return HDWallet.bip32DerivePath(mnemonic, path);
  }

  @override
  Uint8List privateKeyToPublicKey(Uint8List privateKey) {
    return EcdaSignature.privateKeyToPublicKey(privateKey);
  }

  @override
  String publicKeyToAddress(Uint8List publicKey) {
    final networkType = setting?.networkType ?? _importNetwork;
    if (isTaproot) {
      final hrp = networkType == null ? 'bc' : networkType.bech32;
      if (hrp == null) {
        throw ArgumentError('Taproot networkType must define a bech32 HRP');
      }
      return P2PKH.getTaprootAddress(publicKey, hrp);
    } else {
      final addressBytes = sha160fromByte(publicKey);
      Uint8List versionedHash = Uint8List(21);
      versionedHash[0] = networkType?.pubKeyHash ?? 0x00;
      versionedHash.setRange(1, 21, addressBytes);
      return getBase58Address(versionedHash);
    }
  }

  @override
  String sign(String message) {
    final ecPrivateKey = ECPrivate.fromBytes(privateKey);

    if (isTaproot) {
      return ecPrivateKey.signTapRoot(message.toUint8List()).toHex();
    } else {
      return ecPrivateKey.signInput(message.toUint8List()).toHex();
    }
  }

  @override
  bool verify(String signature, String message) {
    if (isTaproot) {
      // A key-path signature verifies against the tweaked output key
      // committed to by the P2TR address, not the untweaked public key.
      final outputKey = P2PKH.getTaprootOutputKey(publicKey);
      return Schnorr.verify(
          Uint8List.fromList(outputKey), signature, message);
    } else {
      // Non-Taproot sign() returns DER + a trailing sighash byte, not raw
      // 64-byte r||s.
      return EcdaSignature.verifyDerWithHashType(message, publicKey, signature);
    }
  }
}
