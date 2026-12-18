import 'dart:typed_data';

import 'package:crypto_wallet_util/src/config/chain/btc/bch.dart';
import 'package:crypto_wallet_util/src/forked_lib/bitcoin_base_hd/src/crypto/keypair/ec_private.dart';
import 'package:crypto_wallet_util/src/forked_lib/bitcoin_flutter/bitcoin_flutter.dart' as btc;
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/bip32/bip32.dart' show NetworkType;
import 'package:crypto_wallet_util/src/utils/utils.dart';

/// Create a **bch** wallet using mnemonic or private key,
/// with a signature algorithm of [EcdaSignature] and an address type of [bch]
/// Schnorr for bch not implemented

class BchCoin extends WalletType {
  final _defaultWalletSetting = BCHChain().mainnet;
  final sighashType = btc.SIGHASH_ALL | btc.SIGHASH_BITCOINCASHBIP143;
  late WalletSetting setting;
  bool _isPrivateKeyImport = false;
  BchCoin({setting}) {
    this.setting = setting ?? _defaultWalletSetting;
  }

  static Future<BchCoin> fromMnemonic(String mnemonic, [WalletSetting? setting]) async {
    final wallet = BchCoin(setting: setting);
    await wallet.initFromMnemonic(mnemonic);
    return wallet;
  }

  factory BchCoin.fromPrivateKey(dynamic privateKey, [WalletSetting? setting]) {
    final wallet = BchCoin(setting: setting);
    wallet.initFromPrivateKey(dynamicToUint8List(privateKey));
    return wallet;
  }

  @override
  void initFromPrivateKey(Uint8List privateKey) {
    super.initFromPrivateKey(privateKey);
    _isPrivateKeyImport = true;
  }

  @override
  Future<Uint8List> mnemonicToPrivateKey(String mnemonic) async {
    return HDWallet.bip32DerivePath(mnemonic, setting.bip44Path);
  }

  @override
  Uint8List privateKeyToPublicKey(Uint8List privateKey) {
    return EcdaSignature.privateKeyToPublicKey(privateKey);
  }

  /// Address generation and GSPL signing must use the same network.
  NetworkType get effectiveNetwork => (setting.networkType ?? (_isPrivateKeyImport ? setting.privateKeyNetwork : null))!;

  @override
  String publicKeyToAddress(Uint8List publicKey) {
    // First generate Legacy format address
    final addressBytes = sha160fromByte(publicKey);
    Uint8List versionedHash = Uint8List(21);
    final network = effectiveNetwork;
    versionedHash[0] = network.pubKeyHash;
    versionedHash.setRange(1, 21, addressBytes);
    final legacyAddress = getBase58Address(versionedHash);

    // On private key imports the CashAddr prefix must follow the same network as the version byte.
    final prefix = _isPrivateKeyImport ? network.prefix ?? setting.prefix : setting.prefix;
    return btc.Address.legacyToBch(address: legacyAddress, prefix: prefix);
  }

  @override
  String sign(String message) {
    final ecPrivateKey = ECPrivate.fromBytes(privateKey);
    return ecPrivateKey.signInput(message.toUint8List(), sigHash: sighashType).toHex();
  }

  /// Sign with an explicit sighash type, keeping the digest's committed
  /// hashType consistent with the hashType byte embedded in the DER
  /// signature (GSPL callers compute both from the same value).
  String signWithHashType(String message, int hashType) {
    final ecPrivateKey = ECPrivate.fromBytes(privateKey);
    return ecPrivateKey.signInput(message.toUint8List(), sigHash: hashType).toHex();
  }

  @override
  bool verify(String signature, String message) {
    // sign() returns DER + a trailing sighash byte, not raw 64-byte r||s.
    return EcdaSignature.verifyDerWithHashType(message, publicKey, signature);
  }
}
