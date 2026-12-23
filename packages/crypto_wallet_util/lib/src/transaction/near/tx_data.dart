import 'dart:convert';
import 'dart:typed_data';

import 'package:convert/convert.dart';

import '../ed25519_transfer.dart';
import 'near_lib.dart';
import 'transfer.dart';

class NearTxData extends Ed25519TransferData {
  Transaction transaction;
  String hash;

  NearTxData({required this.transaction, required this.hash});

  factory NearTxData.fromJson(Map<String, dynamic> json) {
    return NearTxData(
      transaction: Transaction.fromJson(Map<String, dynamic>.from(json['transaction'])),
      hash: json['hash'],
    );
  }

  @override
  String get rawTransaction => jsonEncode(transaction.toJson());

  @override
  String get signingMessage => hash;

  @override
  AccountTransfer get transfer => decodeNearTransfer(transaction, hash);

  @override
  String addressOf(Uint8List key) => hex.encode(key);

  @override
  Map<String, dynamic> toBroadcast() {
    if (!hasValidSignature) throw StateError('Invalid or unsigned NEAR transaction');
    return {'signature': signature, 'transaction': transaction.toJson()};
  }

  @override
  Map<String, dynamic> toJson() {
    return {'transaction': transaction.toJson(), 'hash': hash};
  }
}
