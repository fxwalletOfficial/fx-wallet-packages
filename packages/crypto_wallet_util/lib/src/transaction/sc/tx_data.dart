import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:convert/convert.dart' show hex;
import 'package:crypto_wallet_util/src/transaction/sc/sc_lib.dart';
import 'package:crypto_wallet_util/src/transaction/sc/sc_wasm_bridge.dart';
import 'package:crypto_wallet_util/src/transaction/sc/signing.dart';
import 'package:crypto_wallet_util/src/type/tx_data_type.dart';
import 'package:crypto_wallet_util/src/wallets/sc.dart';

/// Holds the assembled SC transaction plus its signing digests.
class ScTxData extends TxData {
  static final _zeroParentId = '00' * 32;

  Map<String, dynamic> _transaction;
  Map<String, dynamic> get transaction => _transaction;
  final List<String> toSign;

  // Only the local bridge can establish this binding. JSON cannot supply it.
  String? _prepared;
  String? _signed;

  ScTxData({required Map<String, dynamic> transaction, required List<String> toSign})
      : _transaction = copyScTransaction(transaction),
        toSign = List.of(toSign);

  /// Restores transport data. Use [rebuild] before signing a deserialized transaction.
  factory ScTxData.fromJson(Map<String, dynamic> json) {
    final tx = json['transaction_sc'] ?? json['transaction'] ?? json;
    return ScTxData(
      transaction: tx as Map<String, dynamic>,
      toSign: (json['to_sign'] ?? json['toSign'] ?? const []).cast<String>(),
    );
  }

  static Future<ScTxData> fromUnsigned(ScUnsignedTransaction unsigned, ScWasmBridge bridge) async {
    final result = await bridge.processUnsignedTransaction(unsigned);
    final data = ScTxData(transaction: result.transaction, toSign: result.toSign);
    final inputs = data.transaction['siacoinInputs'];
    if (inputs is! List || inputs.isEmpty || inputs.length != data.toSign.length) throw StateError('Invalid SC signing inputs');
    for (var i = 0; i < inputs.length; i++) {
      final signatures = inputs[i]['satisfiedPolicy']['signatures'];
      final digest = data.toSign[i];
      if (!isScDigest(digest) || signatures is! List || signatures.length != 1 || signatures.single != digest.padRight(128, '0')) {
        throw StateError('Invalid SC bridge signing slot');
      }
    }
    data._prepared = data._payload;
    return data;
  }

  /// Recomputes the digest once for an unsigned JSON round trip.
  Future<ScTxData> rebuild(ScTransactionBuilder builder) async {
    final rebuilt = await builder.build(ScUnsignedTransaction.fromJson(transaction));
    if (!const DeepCollectionEquality().equals(toJson(), rebuilt.toJson())) throw StateError('SC transaction or digest mismatch');
    return rebuilt;
  }

  String get _payload => jsonEncode([transaction, toSign]);

  void validateForSigning(Uint8List publicKey) {
    final inputs = transaction['siacoinInputs'];
    if (inputs is! List || inputs.length != toSign.length) throw StateError('Invalid SC signing inputs');
    if (!toSign.every(isScDigest)) throw const FormatException('Invalid SC digest');
    if (_prepared == null || _prepared != _payload) throw StateError('Build or revalidate the SC transaction before signing');

    // InputSigHash omits both the parent output and the witness policy. Check both against the same account.
    if (publicKey.length != SiaCoin.SC_ADDRESS_LENGTH) throw StateError('Invalid SC signing key');
    final expectedKey = hex.encode(publicKey);
    final expectedAddress = SiaCoin().publicKeyToAddress(publicKey);
    final parentIds = <String>{};
    for (final input in inputs) {
      final parent = input['parent'];
      final id = parent?['id'];
      if (id is! String || id == _zeroParentId || !parentIds.add(id.toLowerCase())) throw StateError('Invalid or duplicate SC parent ID');
      final address = parent['siacoinOutput']?['address'];
      if (address is! String || address.toLowerCase() != expectedAddress) {
        throw StateError('SC parent output does not match the signing account');
      }
      final policy = input['satisfiedPolicy']['policy'];
      // SiaCoin.publicKeyToAddress derives the standard single-key policy with a zero timelock.
      if (policy case {'type': 'uc', 'policy': {'timelock': 0, 'signaturesRequired': 1, 'publicKeys': [String key]}}) {
        checkScSigningKey(key, expectedKey);
      } else {
        throw StateError('Unsupported SC signing policy');
      }
    }
  }

  void applySignatures(Uint8List publicKey, List<Uint8List> signatures) {
    validateForSigning(publicKey);
    checkScSignatures(publicKey, toSign, signatures);
    final next = copyScTransaction(transaction);
    final inputs = next['siacoinInputs'] as List;
    for (var i = 0; i < signatures.length; i++) {
      inputs[i]['satisfiedPolicy']['signatures'] = [hex.encode(signatures[i])];
    }
    final snapshot = jsonEncode([next, toSign]);
    _transaction = next;
    message = toSign.first;
    signature = hex.encode(signatures.first);
    _signed = snapshot;
    _prepared = null;
    isSigned = true;
  }

  bool get matchesSignedTransaction =>
      isSigned && _signed != null && _signed == _payload && message == toSign.first &&
      signature == transaction['siacoinInputs'][0]['satisfiedPolicy']['signatures'][0];

  @override
  Map<String, dynamic> toJson() => {'transaction_sc': transaction, 'to_sign': toSign};

  @override
  Map<String, dynamic> toBroadcast() {
    if (!matchesSignedTransaction) return {};
    final data = copyScTransaction(transaction);
    data['transactionSignatures'] = [
      {'signature': base64.encode(hex.decode(signature))},
    ];
    return {'data': data};
  }
}
