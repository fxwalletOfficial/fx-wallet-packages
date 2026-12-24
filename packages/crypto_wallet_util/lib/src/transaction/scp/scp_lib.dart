import 'dart:typed_data';

import 'package:collection/collection.dart' show ListEquality;
import 'package:convert/convert.dart' show hex;
import 'package:crypto_wallet_util/src/utils/blake2b.dart';

/// Data models for SCP (SiaCoin Prime) transactions.
///
/// The unsigned transaction structure differs from SC: uses `parentID` +
/// `unlockConditions` instead of `parent` + `satisfiedPolicy`, and has
/// `transactionSignatures`, `minerFees` (array), and `arbitraryData` fields.

/// Result after computing signing digests for an [ScpUnsignedTransaction].
class ScpDigestResult {
  /// The original unsigned transaction map.
  final Map<String, dynamic> transaction;

  /// Hex-encoded digests to be signed, one per [transactionSignatures] entry.
  final List<String> toSign;

  ScpDigestResult({
    required this.transaction,
    required this.toSign,
  });
}

/// Raw unsigned transaction input from the SCP API.
class ScpUnsignedTransaction {
  final List<ScpSiacoinInput> siacoinInputs;
  final List<ScpSiacoinOutput> siacoinOutputs;
  final List<String> minerFees;
  final List<ScpTransactionSignature> transactionSignatures;
  final List<String> arbitraryData;

  ScpUnsignedTransaction({
    this.siacoinInputs = const [],
    this.siacoinOutputs = const [],
    this.minerFees = const [],
    this.transactionSignatures = const [],
    this.arbitraryData = const [],
  });

  // The backend accepts either spelling of each top-level field and of the output address.
  static const _emptyFields = ['fileContracts', 'fileContractRevisions', 'storageProofs', 'siafundInputs', 'siafundOutputs'];
  static final _fieldNames = <String, String>{
    for (final name in ['siacoinInputs', 'siacoinOutputs', 'minerFees', 'transactionSignatures', 'arbitraryData', ..._emptyFields])
      ...{name: name, name.toLowerCase(): name},
  };

  static final _addressPattern = RegExp(r'^[0-9a-fA-F]{76}$');

  static void _checkAddress(Object? address) {
    if (address is! String || !_addressPattern.hasMatch(address)) throw const FormatException('Invalid SCP output address');

    // Only the 32-byte unlock hash is signed. Check the address suffix before confirmation or signing.
    final bytes = Uint8List.fromList(hex.decode(address));
    final checksum = Blake2b.getBlake2bHash(bytes.sublist(0, 32));
    if (!const ListEquality<int>().equals(bytes.sublist(32), checksum.sublist(0, 6))) {
      throw const FormatException('Invalid SCP output address checksum');
    }
  }

  static void _checkTimelock(Object? value) {
    // The existing SCP encoder writes only the low 32 bits of the input timelock.
    if (value is! int || value < 0 || value > 0xffffffff) throw const FormatException('Invalid SCP input timelock');
  }

  /// Typed callers can build or change the lists without going through JSON normalization.
  void validateForDigest() {
    if (siacoinOutputs.isEmpty) throw const FormatException('Missing SCP outputs');
    for (final output in siacoinOutputs) {
      _checkAddress(output.unlockHash);
    }
    for (final input in siacoinInputs) {
      _checkTimelock(input.unlockConditions.timelock);
    }
  }

  /// Use one spelling for the confirmation, digest and signed transaction. Never merge aliases.
  static Map<String, dynamic> normalizeFields(Map<String, dynamic> raw) {
    final fields = <String, dynamic>{};
    for (final entry in raw.entries) {
      final name = _fieldNames[entry.key];
      if (name == null || fields.containsKey(name)) throw const FormatException('Unknown or duplicate SCP field');
      final value = entry.value;
      // ScpSigHash encodes these sections as empty.
      if (_emptyFields.contains(name) && value != null && (value is! List || value.isNotEmpty)) {
        throw StateError('Unsupported SCP transaction field: $name');
      }
      fields[name] = value;
    }
    final inputs = fields['siacoinInputs'];
    if (inputs is List) {
      for (final input in inputs) {
        if (input case {'unlockConditions': Map conditions}) {
          _checkTimelockAliases(conditions);
          _checkTimelock(conditions['timelock'] ?? conditions['timeLock'] ?? 0);
        }
      }
    }
    final slots = fields['transactionSignatures'];
    if (slots is List) {
      for (final slot in slots) {
        if (slot is Map) {
          _checkTimelockAliases(slot);
          _checkSignatureTimelock(slot);
        }
      }
    }
    final outputs = fields['siacoinOutputs'];
    if (outputs is! List || outputs.isEmpty) throw const FormatException('Missing SCP outputs');
    fields['siacoinOutputs'] = outputs.map((output) {
      if (output is! Map || output.length != 2 || !output.containsKey('value')) throw const FormatException('Invalid SCP output fields');
      final address = output['unlockHash'] ?? output['unlockhash'];
      _checkAddress(address);
      return <String, dynamic>{'value': output['value'], 'unlockHash': address};
    }).toList();
    return fields;
  }

  factory ScpUnsignedTransaction.fromJson(Map<String, dynamic> raw) {
    final json = normalizeFields(raw);
    return ScpUnsignedTransaction(
      siacoinInputs: (json['siacoinInputs'] as List? ?? [])
          .map((item) => ScpSiacoinInput.fromJson(item))
          .toList(),
      siacoinOutputs: (json['siacoinOutputs'] as List? ?? [])
          .map((item) => ScpSiacoinOutput.fromJson(item))
          .toList(),
      minerFees: (json['minerFees'] as List? ?? [])
          .map((item) => '$item')
          .toList(),
      transactionSignatures: (json['transactionSignatures'] as List? ?? [])
          .map((item) => ScpTransactionSignature.fromJson(item))
          .toList(),
      arbitraryData: (json['arbitraryData'] as List? ?? [])
          .map((item) => '$item')
          .toList(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'siacoinInputs': siacoinInputs.map((item) => item.toJson()).toList(),
      'siacoinOutputs': siacoinOutputs.map((item) => item.toJson()).toList(),
      'minerFees': minerFees,
      'transactionSignatures':
          transactionSignatures.map((item) => item.toJson()).toList(),
      'arbitraryData': arbitraryData,
    };
  }
}

void _checkTimelockAliases(Map<Object?, Object?> fields) {
  if (fields.containsKey('timelock') && fields.containsKey('timeLock')) throw const FormatException('Duplicate SCP timelock');
}

// ScpSigHash encodes the signature slot timelock as zero, unlike the input timelock.
void _checkSignatureTimelock(Map<Object?, Object?> slot) {
  if ((slot['timelock'] ?? slot['timeLock'] ?? 0) != 0) throw StateError('Unsupported SCP signature slot');
}

// Nested fields are kept in the signed payload. Do not silently drop unrecognized keys when parsing the digest model.
void _checkScpFields(Map<String, dynamic> json, Set<String> allowed) {
  _checkTimelockAliases(json);
  if (!json.keys.every(allowed.contains)) throw const FormatException('Unknown or duplicate SCP field');
}

class ScpSiacoinInput {
  final String parentID;
  final ScpUnlockConditions unlockConditions;

  ScpSiacoinInput({
    required this.parentID,
    required this.unlockConditions,
  });

  factory ScpSiacoinInput.fromJson(Map<String, dynamic> json) {
    _checkScpFields(json, const {'parentID', 'unlockConditions'});
    return ScpSiacoinInput(
      parentID: json['parentID'] ?? '',
      unlockConditions:
          ScpUnlockConditions.fromJson(json['unlockConditions'] ?? {}),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'parentID': parentID,
      'unlockConditions': unlockConditions.toJson(),
    };
  }
}

class ScpUnlockConditions {
  final int timelock;
  final List<String> publicKeys;
  final int signaturesRequired;

  ScpUnlockConditions({
    this.timelock = 0,
    this.publicKeys = const [],
    this.signaturesRequired = 1,
  });

  factory ScpUnlockConditions.fromJson(Map<String, dynamic> json) {
    _checkScpFields(json, const {'timelock', 'timeLock', 'publicKeys', 'signaturesRequired'});
    return ScpUnlockConditions(
      timelock: json['timelock'] ?? json['timeLock'] ?? 0,
      publicKeys: (json['publicKeys'] as List? ?? [])
          .map((item) => '$item')
          .toList(),
      signaturesRequired: json['signaturesRequired'] ?? 1,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'timelock': timelock,
      'publicKeys': publicKeys,
      'signaturesRequired': signaturesRequired,
    };
  }
}

class ScpSiacoinOutput {
  final String value;
  final String unlockHash;

  ScpSiacoinOutput({
    required this.value,
    required this.unlockHash,
  });

  factory ScpSiacoinOutput.fromJson(Map<String, dynamic> json) {
    return ScpSiacoinOutput(
      value: '${json['value']}',
      unlockHash: json['unlockHash'] ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'value': value,
      'unlockHash': unlockHash,
    };
  }
}

class ScpTransactionSignature {
  final String parentID;
  final int publicKeyIndex;
  final ScpCoveredFields coveredFields;
  final String signature;

  ScpTransactionSignature({
    required this.parentID,
    this.publicKeyIndex = 0,
    ScpCoveredFields? coveredFields,
    this.signature = '',
  }) : coveredFields = coveredFields ?? ScpCoveredFields(wholeTransaction: true);

  factory ScpTransactionSignature.fromJson(Map<String, dynamic> json) {
    _checkScpFields(json, const {'parentID', 'publicKeyIndex', 'coveredFields', 'signature', 'timelock', 'timeLock'});
    _checkSignatureTimelock(json);
    return ScpTransactionSignature(
      parentID: json['parentID'] ?? '',
      publicKeyIndex: json['publicKeyIndex'] ?? 0,
      coveredFields: ScpCoveredFields.fromJson(json['coveredFields'] ?? {}),
      signature: json['signature'] ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'parentID': parentID,
      'publicKeyIndex': publicKeyIndex,
      'coveredFields': coveredFields.toJson(),
    };
    if (signature.isNotEmpty) {
      map['signature'] = signature;
    }
    return map;
  }
}

class ScpCoveredFields {
  final bool wholeTransaction;

  ScpCoveredFields({this.wholeTransaction = true});

  factory ScpCoveredFields.fromJson(Map<String, dynamic> json) {
    _checkScpFields(json, const {'wholeTransaction'});
    return ScpCoveredFields(
      wholeTransaction: json['wholeTransaction'] ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {'wholeTransaction': wholeTransaction};
  }
}
