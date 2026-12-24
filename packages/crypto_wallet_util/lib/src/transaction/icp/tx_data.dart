import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/utils/compact_signature.dart';
import 'package:crypto_wallet_util/src/utils/ed25519.dart';
import 'package:crypto_wallet_util/src/wallets/icp.dart';

import '../account_transfer.dart';
import 'transfer.dart';

class IcpTxData extends AccountTransferData {
  String transaction;
  String to_sign;

  IcpTxData({required this.transaction, required this.to_sign});

  factory IcpTxData.fromJson(Map<String, dynamic> json) {
    final transaction = json['transaction'];
    final message = json['to_sign'];
    if (transaction is! String || message is! String) throw const FormatException('Missing ICP request');
    return IcpTxData(transaction: transaction, to_sign: message);
  }

  // Only the 43-byte challenge and its 32-byte SHA-256 digest are supported.
  // The signer also checks the local wallet type and sender before signing.
  bool get isStoic => to_sign.length == 86;

  @override
  String get rawTransaction => transaction;

  @override
  String get signingMessage => to_sign;

  String get rawPublicKey => signingPublicKey ?? '';
  set rawPublicKey(String value) => signingPublicKey = value;

  @override
  AccountTransfer get transfer => decodeIcpTransfer(transaction, to_sign, isStoic: isStoic);

  @override
  String addressOf(Uint8List key) {
    if (isStoic ? key.length != 32 : key.length != 65 || key.first != 4) throw const FormatException('Invalid ICP public key');
    return IcpCoin(walletType: isStoic ? IcpWalletType.stoic : IcpWalletType.plug).publicKeyToAddress(key);
  }

  @override
  bool verifySignature(String value, {String? publicKey}) {
    try {
      if (value.length != 128 || publicKey == null || publicKey.length != (isStoic ? 64 : 130)) return false;
      final key = Uint8List.fromList(hex.decode(publicKey));
      if (addressOf(key) != transfer.sender) return false;
      return isStoic ? ED25519.verify(key, value, to_sign) : verifyCompactSignature(key, value, to_sign, withRecovery: false);
    } catch (_) {
      return false;
    }
  }

  @override
  Map<String, dynamic> toBroadcast() {
    if (!hasValidSignature) throw StateError('Invalid or unsigned ICP transaction');
    // The service wraps this raw key in the DER prefix for the selected wallet.
    return {'signature': signature, 'rawPublicKey': rawPublicKey, 'isStoic': isStoic, 'transaction': transaction};
  }

  @override
  Map<String, dynamic> toJson() => {'signature': signature, 'transaction': transaction, 'to_sign': to_sign};
}
