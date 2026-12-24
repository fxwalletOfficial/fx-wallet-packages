part of 'tx_data.dart';

/// Use [KasTxSigner.forTransfer] for KAS and KLS payments.
class KasTxSigner extends TxSigner {
  @override
  final KasTxData txData;
  final KasTransfer? transfer;

  /// Compatibility entry point. Without [transfer] only the supplied input digests are available.
  KasTxSigner(WalletType wallet, this.txData, {this.transfer}) : super(wallet: wallet);

  /// Recompute each V1 payment digest from the confirmed outputs and previous UTXOs.
  KasTxSigner.forTransfer(KasCoin wallet, KasTxData txData, {required KasTransfer transfer}) : this(wallet, txData, transfer: transfer);

  @override
  bool checkTxData() {
    if (txData.isSigned) return verify();
    try {
      _checkedMessages();
      return true;
    } on StateError {
      return false;
    } on FormatException {
      return false;
    } on ArgumentError {
      return false;
    }
  }

  static final _digest = RegExp(r'^[0-9a-fA-F]{64}$');
  static final _signature = RegExp(r'^[0-9a-fA-F]{128}$');
  static final _script = RegExp(r'^41[0-9a-fA-F]{128}01$');

  List<String> _checkedMessages() {
    if (wallet is! KasCoin) throw ArgumentError('KAS/KLS signing requires a KasCoin wallet');
    if (txData.isSigned || txData.messages.isNotEmpty) throw StateError('KAS/KLS transaction already signed');
    final inputs = txData.inputs;
    final context = transfer;
    final messages = context?.check(txData) ?? inputs.map((input) => input.signatureScript).toList();
    if (inputs.isEmpty || inputs.toSet().length != inputs.length || !messages.every(_digest.hasMatch)) {
      throw const FormatException('Invalid KAS/KLS signing messages');
    }
    if (context != null && !_matchesSender(context)) throw const FormatException('KAS/KLS signing account mismatch');
    return messages;
  }

  @override
  KasTxData sign() {
    final messages = _checkedMessages();
    // Even digest-only callers can check that the transaction did not change during signing.
    final original = txData._snapshot;
    final scripts = <String>[];
    for (final message in messages) {
      final signature = wallet.sign(message);
      final script = addFixs(signature);
      if (!wallet.verify(signature, message)) throw const FormatException('Invalid KAS/KLS signature');
      scripts.add(script);
    }
    if (original != txData._snapshot) throw StateError('KAS/KLS transaction changed during signing');
    txData._setSignatures(messages, scripts);
    return txData;
  }

  @override
  bool verify() {
    if (wallet is! KasCoin || !txData.matchesSignedTransaction) return false;
    if (txData.inputs.isEmpty || txData.inputs.length != txData.messages.length) return false;
    try {
      final context = transfer;
      if (context != null && !_matchesSender(context)) return false;
      final messages = context?.signingHashes(txData) ?? txData.messages;
      for (final (i, input) in txData.inputs.indexed) {
        if (!_digest.hasMatch(messages[i]) || messages[i] != txData.messages[i] || !_script.hasMatch(input.signatureScript) ||
            !wallet.verify(deleteFixs(input.signatureScript), messages[i])) return false;
      }
      return true;
    } on Exception {
      return false;
    } on ArgumentError {
      return false;
    }
  }

  bool _matchesSender(KasTransfer context) {
    // Imported KLS accounts may still use the legacy KAS prefix. Bind the x-only key instead.
    final key = wallet.publicKey;
    final x = key.length == 33 ? key.sublist(1) : key;
    return '20${hex.encode(x)}ac' == KasTransfer.addressScript(context.sender, context.chain);
  }

  String addFixs(String signature) {
    if (!_signature.hasMatch(signature)) throw const FormatException('Invalid KAS/KLS signature');
    return '41${signature}01';
  }

  String deleteFixs(String signature) {
    if (!_script.hasMatch(signature)) throw const FormatException('Invalid KAS/KLS signature script');
    return signature.substring(2, 130);
  }
}
