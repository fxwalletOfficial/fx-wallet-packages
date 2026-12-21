import 'dart:typed_data';

import 'package:crypto_wallet_util/src/config/chain/bech32/ckb.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/transaction/ckb/lib/ckb_lib.dart' as ckb;
import 'package:crypto_wallet_util/src/utils/bech32/bech32.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart';

enum _AddressFormat { short, full, legacyFull }

/// Create a **ckb** wallet using mnemonic or private key,
/// with a signature algorithm of [EcdaSignature] and an address type of [bech32]
class CkbCoin extends WalletType {
  WalletSetting? setting;
  _AddressFormat _format = _AddressFormat.short;
  CkbCoin({setting}) {
    this.setting = setting ?? CKBChain().mainnet;
  }

  static Future<CkbCoin> fromMnemonic(String mnemonic,
      [WalletSetting? setting]) async {
    final wallet = CkbCoin(setting: setting);
    await wallet.initFromMnemonic(mnemonic);
    return wallet;
  }

  factory CkbCoin.fromPrivateKey(dynamic privateKey, [WalletSetting? setting]) {
    final wallet = CkbCoin(setting: setting);
    wallet.initFromPrivateKey(dynamicToUint8List(privateKey));
    return wallet;
  }

  /// Preserve the recorded representation only for this exact network, key and type-hash lock.
  static Future<CkbCoin> restoreMnemonic(String mnemonic, WalletSetting setting, String expectedAddress) async {
    final wallet = await fromMnemonic(mnemonic, setting);
    final args = wallet.pubKeyToArg(wallet.publicKey);
    for (final format in _AddressFormat.values) {
      if (wallet._encode(args, format) == expectedAddress) {
        wallet._format = format;
        return wallet;
      }
    }
    throw StateError('Restored account does not match the original address');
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
    return _encode(pubKeyToArg(publicKey), _format);
  }

  @override
  String sign(String message) {
    final signature = EcdaSignature.sign(message, privateKey);
    return dynamicToHex(signature.getSignatureWithRecId());
  }

  @override
  bool verify(String signature, String message) {
    return EcdaSignature.verify(message, publicKey, signature);
  }

  String toLongAddress() {
    return argToAddress(pubKeyToArg(publicKey), addressType: ckb.AddressType.LONG);
  }

  Uint8List pubKeyToArg(Uint8List publicKey) {
    final hash = Blake2b.getBlake2bHash(publicKey,
        personalization: ckb.CKB_HASH_PERSONALIZATION);
    return hash.sublist(0, 20);
  }

  String argToAddress(Uint8List hash,
      {String hashType = ckb.Script.Type,
      ckb.AddressType addressType = ckb.AddressType.SHORT}) {
    return _encode(hash, addressType == ckb.AddressType.SHORT ? _AddressFormat.short : _AddressFormat.full, hashType);
  }

  String _encode(Uint8List hash, _AddressFormat format, [String hashType = ckb.Script.Type]) {
    // Historical path-only settings use mainnet.
    final prefix = setting!.prefix.isEmpty ? CKB_PREFIX : setting!.prefix;
    if (prefix != CKB_PREFIX && prefix != CKB_TESTNET_PREFIX) throw ArgumentError('Invalid CKB network');
    final data = switch (format) {
      _AddressFormat.short => [0x01, ckb.SHORT_ID, ...hash],
      _AddressFormat.full => [0x00, ...dynamicToUint8List(ckb.CKB_CODE_HASH), ckb.hashTypeToCode(hashType), ...hash],
      _AddressFormat.legacyFull => [0x04, ...dynamicToUint8List(ckb.CKB_CODE_HASH), ...hash],
    };
    final encoding = format == _AddressFormat.full ? 'bech32m' : 'bech32';
    return bech32.encode(Bech32(prefix, toUint5Array(data)), maxLength: ckb.MAX_LENGTH, encoding: encoding);
  }
}
