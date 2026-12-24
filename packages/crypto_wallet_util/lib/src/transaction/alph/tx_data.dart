import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/transaction/alph/transfer.dart' show AlphTransfer;
import 'package:crypto_wallet_util/src/utils/blake2b.dart';
import 'package:crypto_wallet_util/src/type/tx_data_type.dart';
import 'package:crypto_wallet_util/src/type/tx_signer_type.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/wallets/alph.dart' show AlphCoin;

part 'tx_signer.dart';

/// [AlphTxData] requires [unsignedTx], [txId],
/// [txId] is the parameter to be signed.
class AlphTxData extends TxData {
  String unsignedTx;
  String txId;
  @override
  String signature = '';
  (String, String)? _signed;

  AlphTxData({required this.unsignedTx, required this.txId});

  factory AlphTxData.fromJson(Map<String, dynamic> json) {
    if (json['rawTransaction'] is! String || json['txId'] is! String) throw const FormatException('Missing ALPH transaction');
    return AlphTxData(
      unsignedTx: json['rawTransaction'],
      txId: json['txId'],
    );
  }

  /// ALPH signs the BLAKE2b-256 digest of the exact serialized unsigned transaction.
  Uint8List checkedBytes() {
    if (unsignedTx.isEmpty || unsignedTx.length.isOdd || txId.length != 64) {
      throw const FormatException('Invalid ALPH transaction encoding');
    }
    final bytes = Uint8List.fromList(hex.decode(unsignedTx));
    if (hex.encode(Blake2b.getBlake2bHash(bytes)) != txId.toLowerCase()) {
      throw const FormatException('ALPH transaction ID mismatch');
    }
    return bytes;
  }

  /// Only the signer may commit a verified signature and enable export.
  void _setSignature(String value) {
    if (!RegExp(r'^[0-9a-fA-F]{128}$').hasMatch(value)) throw const FormatException('Invalid ALPH signature');
    message = txId;
    signature = value;
    _signed = (txId, value);
    isSigned = true;
  }

  bool get _matchesSignature => isSigned && _signed == (txId, signature);

  /// Recheck mutable fields before verification or serialization.
  bool get matchesSignedTransaction {
    if (!_matchesSignature) return false;
    try {
      checkedBytes();
      return true;
    } on FormatException {
      return false;
    }
  }

  @override
  Map<String, dynamic> toBroadcast() {
    if (!matchesSignedTransaction) return {};
    return {
      'signature': signature,
      'unsignedTx': unsignedTx,
    };
  }

  @override
  Map<String, dynamic> toJson() {
    return {'signature': signature, 'unsignedTx': unsignedTx, 'txId': txId};
  }
}
