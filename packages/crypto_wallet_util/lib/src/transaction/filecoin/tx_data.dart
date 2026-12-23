import 'dart:convert';
import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/utils/compact_signature.dart';
import 'package:crypto_wallet_util/src/wallets/fil.dart';
import 'package:secp256k1_ecdsa/secp256k1.dart';

import '../ed25519_transfer.dart';
import 'fil_lib.dart';
import 'transfer.dart';

class FilTxData extends AccountTransferData {
  final FilTransaction transaction;
  final String to_sign;

  FilTxData({required this.transaction, required this.to_sign, super.network});

  factory FilTxData.fromJson(Map<String, dynamic> json, {AccountTransferNetwork network = AccountTransferNetwork.mainnet}) {
    final raw = Map<String, dynamic>.from(json['transaction']);
    if (raw.containsKey('Version') && raw['Version'] != 0) throw const FormatException('Unsupported FIL message version');
    return FilTxData(transaction: FilTransaction.fromJson(raw), to_sign: json['to_sign'], network: network);
  }

  @override
  String get rawTransaction => jsonEncode(transaction.toJson());

  @override
  String get signingMessage => to_sign;

  @override
  AccountTransfer get transfer => decodeFilTransfer(transaction, to_sign, network);

  // Legacy mnemonic callers pass only a derivation path. Select the prefix locally, never from the order.
  bool acceptsNetwork(FileCoin wallet) {
    final settings = wallet.setting!;
    final prefix = settings.prefix.isEmpty ? settings.privateKeyPrefix : settings.prefix;
    return prefix == null || prefix == filNetwork(network).prefix;
  }

  @override
  String addressOf(Uint8List key) => FileCoin(setting: filNetwork(network)).publicKeyToAddress(key);

  @override
  bool verifySignature(String value, {String? publicKey}) {
    try {
      if (value.length != 130) return false;
      final sender = transfer.sender;
      if (publicKey != null) {
        final key = Uint8List.fromList(hex.decode(publicKey));
        return addressOf(key) == sender && verifyCompactSignature(key, value, to_sign, withRecovery: true);
      }
      // The legacy response has no key. Recover it from the actual signature and bind it to From.
      final bytes = Uint8List.fromList(hex.decode(value));
      if (bytes.last > 1) return false;
      final signature = Signature.fromCompactBytes(bytes);
      final digest = Uint8List.fromList(hex.decode(to_sign));
      final key = signature.recoverPublicKey(digest);
      return addressOf(key.toBytes(false)) == sender && key.verify(signature, digest);
    } catch (_) {
      return false;
    }
  }

  @override
  Map<String, dynamic> toJson() => {'transaction': transaction.toJson(), 'to_sign': to_sign};

  @override
  Map<String, dynamic> toBroadcast() {
    if (!hasValidSignature) throw StateError('Invalid or unsigned FIL transaction');
    return {'transaction': transaction.toJson(), 'signature': signature};
  }
}
