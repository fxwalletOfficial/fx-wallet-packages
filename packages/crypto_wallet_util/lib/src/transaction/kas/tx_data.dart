import 'dart:convert';

import 'package:convert/convert.dart' show hex;
import 'package:crypto_wallet_util/src/transaction/kas/transfer.dart';
import 'package:crypto_wallet_util/src/type/tx_data_type.dart';
import 'package:crypto_wallet_util/src/type/tx_signer_type.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/wallets/kas.dart' show KasCoin;
import 'kas_lib.dart';

part 'tx_signer.dart';

/// [KasTxData] requires [version], [inputs], [outputs], [lockTime], [subnetworkId], [allowOrphan]
/// [inputs] is the parameter to be signed.
class KasTxData extends TxData {
  final int version;
  final List<Input> inputs;
  final List<Output> outputs;
  final String lockTime;
  final String subnetworkId;
  final bool allowOrphan;
  List<String> messages = [];
  String? _signedSnapshot;

  KasTxData(
      {required this.version,
      required this.inputs,
      required this.outputs,
      required this.lockTime,
      required this.subnetworkId,
      required this.allowOrphan});

  factory KasTxData.fromJson(Map<String, dynamic> json) {
    final raw = json['transaction_kaspa'];
    // The V1 codec cannot represent a non-native gas or payload commitment.
    if (raw is! Map || (raw.containsKey('gas') && raw['gas'] != 0 && raw['gas'] != '0') ||
        (raw.containsKey('payload') && raw['payload'] != '')) {
      throw const FormatException('Unsupported KAS/KLS transaction');
    }
    List<Input> inputs = (json['transaction_kaspa']['inputs'] as List)
        .map((input) => Input.fromJson(input))
        .toList();
    List<Output> outputs = (json['transaction_kaspa']['outputs'] as List)
        .map((output) => Output.fromJson(output))
        .toList();

    return KasTxData(
      version: json['transaction_kaspa']['version'],
      inputs: inputs,
      outputs: outputs,
      lockTime: json['transaction_kaspa']['lockTime'],
      subnetworkId: json['transaction_kaspa']['subnetworkId'],
      allowOrphan: json['allowOrphan'],
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'transaction_kaspa': {
        'version': version,
        'inputs': inputs.map((input) => input.toJson()).toList(),
        'outputs': outputs.map((output) => output.toJson()).toList(),
        'lockTime': lockTime,
        'subnetworkId': subnetworkId
      },
      'allowOrphan': allowOrphan,
    };
  }

  /// Only the signer may commit the full set of verified scripts and enable export.
  void _setSignatures(List<String> hashes, List<String> scripts) {
    if (hashes.length != inputs.length || scripts.length != inputs.length || inputs.isEmpty) {
      throw const FormatException('KAS/KLS input count mismatch');
    }
    for (var i = 0; i < inputs.length; i++) {
      inputs[i].signatureScript = scripts[i];
    }
    messages = hashes;
    _signedSnapshot = _snapshot;
    isSigned = true;
  }

  String get _snapshot => jsonEncode(toJson());

  /// The public models remain mutable. Never export a different transaction after signing.
  bool get matchesSignedTransaction => isSigned && _signedSnapshot == _snapshot;

  @override
  Map<String, dynamic> toBroadcast() {
    if (!matchesSignedTransaction) return {};
    return {
      'transaction': {
        'version': version,
        'inputs': inputs.map((input) => input.toJson()).toList(),
        'outputs': outputs.map((output) => output.toJson()).toList(),
        'lockTime': lockTime,
        'subnetworkId': subnetworkId
      },
      'allowOrphan': allowOrphan,
    };
  }
}
