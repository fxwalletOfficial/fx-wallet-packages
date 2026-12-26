import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:crypto_wallet_util/src/forked_lib/xrpl_dart/src/xrpl/bytes/serializer.dart' show Amount;
import 'package:crypto_wallet_util/src/forked_lib/xrpl_dart/xrpl_dart.dart';
import 'package:crypto_wallet_util/src/transaction/xrp/tx_data.dart';
import 'package:crypto_wallet_util/src/transaction/xrp/xrp_lib.dart';
import 'package:crypto_wallet_util/src/type/tx_signer_type.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/secp256k1.dart';
import 'package:decimal/decimal.dart';

XRPTransaction _buildTransaction(XrpTxData data) => XRPTransaction.fromXrpl(data.toJson());

/// Require [XrpTxData] and wallet.
class XrpTxSigner extends TxSigner {
  @override
  final XrpTxData txData;
  XrpTxSigner(WalletType wallet, this.txData) : super(wallet: wallet);

  @override
  XrpTxData sign() {
    final request = XrpSigningRequest._(txData, wallet.publicKey, buildTransaction);
    return request.applySignature(wallet.sign(request.message));
  }

  XRPTransaction buildTransaction(XrpTxData txData) => _buildTransaction(txData);
}

/// A single XRP signing payload, including the STX prefix and the expected public key.
final class XrpSigningRequest {
  static final _drops = RegExp(r'^[0-9]+$');
  final XrpTxData _data;
  late final XRPTransaction _transaction;
  late final XRPPublicKey _key;
  late final String message;
  bool _applied = false;

  XrpSigningRequest(XrpTxData data, Uint8List publicKey) : this._(data, publicKey, _buildTransaction);

  XrpSigningRequest._(this._data, Uint8List publicKey, XRPTransaction Function(XrpTxData) build) {
    final amount = _data.amount;
    if (!_drops.hasMatch(_data.fee) || (amount is XrpAmount && !_drops.hasMatch(amount.amount))) {
      throw const FormatException('XRP amount and fee must be whole drops');
    }
    final issued = _data.transactionType == XrpTransactionType.trustSet ? _data.limitAmount : amount;
    if (issued is XrpTokenAmount) {
      // The XRPL codec can truncate an over-precise mantissa or encode a tiny value as zero.
      final value = Decimal.parse(issued.value);
      if (value < Decimal.zero || Decimal.parse(Amount.fromValue(issued.toJson()).toJson()['value']) != value) {
        throw const FormatException('Invalid or inexact XRP issued amount');
      }
    }
    if (publicKey.length != 33 || (publicKey.first != 2 && publicKey.first != 3)) throw const FormatException('Invalid XRP signing key');
    _key = XRPPublicKey.fromBytes(publicKey);
    final signingKey = hex.encode(publicKey);
    if (_data.isSigned && _data.signingPubKey != signingKey) throw StateError('XRP signing key changed');
    _data.signingPubKey = signingKey;
    _transaction = build(_data);
    message = _transaction.toBlob();
  }

  /// A device may return the complete signed transaction instead of a DER signature.
  XrpTxData applySignedBlob(String blob) {
    if (_applied) throw StateError('XRP signature already applied');
    final signature = XRPTransaction.fromBlob(blob).txnSignature;
    if (signature == null) throw const FormatException('Missing XRP signature');
    return _apply(signature, blob);
  }

  XrpTxData applySignature(String signature) => _apply(signature, null);

  XrpTxData _apply(String signature, String? blob) {
    if (_applied) throw StateError('XRP signature already applied');
    if (_data.signingPubKey != _transaction.signingPubKey) throw StateError('XRP signing key changed');
    final der = Uint8List.fromList(hex.decode(signature));
    if (der.length < 8 || der[1] + 2 != der.length) throw const FormatException('Invalid XRP signature length');
    EcdaSignature.derToRaw(der);
    if (!_key.verifySignature(message, signature)) throw const FormatException('Invalid XRP signature');

    _transaction.setSignature(signature);
    final encoded = _transaction.toBlob(forSigning: false);
    if (blob != null && encoded != blob.toUpperCase()) throw const FormatException('XRP transaction mismatch');
    final hash = _transaction.getHash();
    _data.message = message;
    _data.signature = signature;
    _data.signedBlob = encoded;
    _data.txHash = hash;
    _data.isSigned = true;
    _applied = true;
    return _data;
  }
}
