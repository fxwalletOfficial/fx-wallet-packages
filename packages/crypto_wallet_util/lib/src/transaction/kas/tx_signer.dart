part of 'tx_data.dart';

/// Pass [transfer] for V1 payments. Digest-only callers cannot prove the previous outputs.
class KasTxSigner extends TxSigner {
  @override
  final KasTxData txData;
  final KasTransfer? transfer;

  KasTxSigner(WalletType wallet, this.txData, {this.transfer}) : super(wallet: wallet);

  static final _digest = RegExp(r'^[0-9a-fA-F]{64}$');
  static final _signature = RegExp(r'^[0-9a-fA-F]{128}$');
  static final _script = RegExp(r'^41[0-9a-fA-F]{128}01$');

  @override
  KasTxData sign() {
    if (wallet is! KasCoin) throw ArgumentError('KAS/KLS signing requires a KasCoin wallet');
    if (txData.isSigned || txData.messages.isNotEmpty) throw StateError('KAS/KLS transaction already signed');
    final inputs = txData.inputs;
    final messages = transfer?.check(txData) ?? inputs.map((input) => input.signatureScript).toList();
    if (inputs.isEmpty || inputs.toSet().length != inputs.length || !messages.every(_digest.hasMatch)) {
      throw const FormatException('Invalid KAS/KLS signing messages');
    }
    final context = transfer;
    if (context != null && !_matchesSender(context)) throw const FormatException('KAS/KLS signing account mismatch');
    // Commit only after every input has a valid signature for its own digest.
    final scripts = <String>[];
    for (final message in messages) {
      final signature = wallet.sign(message);
      final script = addFixs(signature);
      if (!wallet.verify(signature, message)) throw const FormatException('Invalid KAS/KLS signature');
      scripts.add(script);
    }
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
