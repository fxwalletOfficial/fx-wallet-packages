import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:convert/convert.dart' show hex;
import 'package:crypto_wallet_util/src/transaction/sc/signing.dart';
import 'package:crypto_wallet_util/src/transaction/scp/scp_lib.dart';
import 'package:crypto_wallet_util/src/transaction/scp/scp_sig_hash.dart';
import 'package:crypto_wallet_util/src/type/tx_data_type.dart';
import 'package:crypto_wallet_util/src/utils/hex.dart' show strip0xHex;

/// SCP transaction, with one digest per signature slot in wire order.
class ScpTxData extends TxData {
  Map<String, dynamic> _transaction;
  Map<String, dynamic> get transaction => _transaction;
  final List<String> toSign;
  List<ScpTransactionSignature> _entries;
  List<ScpTransactionSignature> get transactionSignatures => _entries;

  String? _prepared;
  String? _signed;

  ScpTxData({
    required Map<String, dynamic> transaction,
    required List<String> toSign,
    List<ScpTransactionSignature> transactionSignatures = const [],
  })  : _transaction = copyScTransaction(ScpUnsignedTransaction.normalizeFields(transaction)),
        toSign = List.of(toSign),
        _entries = List.of(transactionSignatures);

  factory ScpTxData.fromJson(Map<String, dynamic> json) {
    final tx = (json['transaction_scp'] ?? json['transaction'] ?? json) as Map<String, dynamic>;
    final data = ScpTxData(transaction: tx, toSign: (json['to_sign'] ?? json['toSign'] ?? const []).cast<String>());
    final slots = data.transaction['transactionSignatures'] as List? ?? [];
    data._entries = slots.map((item) => ScpTransactionSignature.fromJson(item)).toList();
    return data;
  }

  /// Build once for both local signing and external signing requests.
  factory ScpTxData.fromUnsigned(Map<String, dynamic> transaction, {Uint8List? publicKey}) {
    final data = ScpTxData(transaction: transaction, toSign: []);
    final unsigned = _checkedUnsigned(data.transaction, publicKey);
    data.toSign.addAll(ScpSigHash.computeDigests(unsigned));
    data._entries = unsigned.transactionSignatures;
    data._prepared = data._payload;
    return data;
  }

  static ScpUnsignedTransaction _checkedUnsigned(Map<String, dynamic> raw, Uint8List? publicKey) {
    final slots = raw['transactionSignatures'];
    final inputs = raw['siacoinInputs'];
    if (slots is! List || inputs is! List || inputs.any((input) => input is! Map<String, dynamic>)) {
      throw StateError('Invalid SCP inputs or signatures');
    }
    if (slots.any((slot) => slot is! Map<String, dynamic>)) throw StateError('Unsupported SCP signature slot');
    final unsigned = ScpUnsignedTransaction.fromJson(raw);
    _checkSlots(unsigned, publicKey);
    return unsigned;
  }

  // Slots can be reordered. Resolve each one by parent and key index, not by input position.
  static void _checkSlots(ScpUnsignedTransaction tx, Uint8List? publicKey) {
    if (tx.siacoinInputs.isEmpty || tx.transactionSignatures.isEmpty) throw StateError('Missing SCP inputs or signatures');
    final inputs = <String, ScpUnlockConditions>{};
    final covered = <String, Set<int>>{};
    for (final input in tx.siacoinInputs) {
      final id = strip0xHex(input.parentID.toLowerCase());
      if (id.length != 64 || !isScDigest(id) || inputs.containsKey(id)) throw StateError('Invalid or duplicate SCP input');
      inputs[id] = input.unlockConditions;
      covered[id] = <int>{};
    }

    final expectedKey = publicKey == null ? null : hex.encode(publicKey);
    for (final entry in tx.transactionSignatures) {
      final id = strip0xHex(entry.parentID.toLowerCase());
      final conditions = inputs[id];
      final index = entry.publicKeyIndex;
      if (conditions == null || index < 0 || index >= conditions.publicKeys.length || !covered[id]!.add(index)) {
        throw StateError('Invalid or duplicate SCP signature slot');
      }
      if (!entry.coveredFields.wholeTransaction) throw StateError('Unsupported SCP signature coverage');
      checkScSigningKey(conditions.publicKeys[index], expectedKey);
    }
    for (final input in inputs.entries) {
      final required = input.value.signaturesRequired;
      if (required < 1 || covered[input.key]!.length != required) throw StateError('Incomplete SCP signature coverage');
    }
  }

  String get _payload => jsonEncode([transaction, toSign, transactionSignatures]);

  void validateForSigning(Uint8List publicKey) {
    if (_signed != null || toSign.isEmpty || toSign.length != transactionSignatures.length) throw StateError('Invalid SCP signing state');
    if (!toSign.every(isScDigest)) throw const FormatException('Invalid SCP digest');
    final tx = _checkedUnsigned(transaction, publicKey);
    final slots = tx.transactionSignatures;
    if (slots.length != transactionSignatures.length) throw StateError('SCP signature count mismatch');
    for (var i = 0; i < slots.length; i++) {
      final entry = transactionSignatures[i];
      if (slots[i].parentID != entry.parentID || slots[i].publicKeyIndex != entry.publicKeyIndex || !entry.coveredFields.wholeTransaction) {
        throw StateError('SCP signature metadata mismatch');
      }
    }
    // JSON and direct constructors must establish their binding by recomputing the digest.
    if (_prepared == null) {
      final digests = toSign.map((digest) => strip0xHex(digest).toLowerCase()).toList();
      if (!const ListEquality<String>().equals(ScpSigHash.computeDigests(tx), digests)) throw StateError('SCP digest mismatch');
      _prepared = _payload;
    } else if (_prepared != _payload) {
      throw StateError('SCP transaction changed after construction');
    }
  }

  void applySignatures(Uint8List publicKey, List<Uint8List> signatures) {
    validateForSigning(publicKey);
    checkScSignatures(publicKey, toSign, signatures);
    final next = copyScTransaction(transaction);
    final slots = next['transactionSignatures'] as List;
    final entries = <ScpTransactionSignature>[];
    for (var i = 0; i < signatures.length; i++) {
      slots[i]['signature'] = base64.encode(signatures[i]);
      entries.add(ScpTransactionSignature.fromJson(slots[i]));
    }
    final snapshot = jsonEncode([next, toSign, entries]);
    _transaction = next;
    _entries = entries;
    message = toSign.first;
    signature = entries.first.signature;
    _signed = snapshot;
    _prepared = null;
    isSigned = true;
  }

  bool get matchesSignedTransaction =>
      isSigned && _signed != null && _signed == _payload && message == toSign.first && signature == transactionSignatures.first.signature;

  @override
  Map<String, dynamic> toJson() => {'transaction_scp': transaction, 'to_sign': toSign};

  @override
  Map<String, dynamic> toBroadcast() => matchesSignedTransaction ? {'data': copyScTransaction(transaction)} : {};
}
