part of 'tx_data.dart';

/// Require [SolTxData] and wallet. 
class SolTxSigner extends TxSigner {
  @override
  final SolTxData txData;
  SolTxSigner(WalletType wallet, this.txData) : super(wallet: wallet);

  // Use temporary V2 transactions to validate signatures without changing the legacy payload.
  SolanaTransaction _parse(String message) => SolanaTransaction(message: Message.fromList(message.toUint8List()));

  Uint8List _signatureBytes(String? signature) {
    if (signature == null || strip0xHex(signature).length != nacl.signatureLength * 2) {
      throw const FormatException('Invalid Solana signature length');
    }
    return signature.toUint8List();
  }

  (Pubkey, SolanaTransaction, SolanaTransaction?) _checkedTransactions(_SolSigningRequest request) {
    final key = solSignerKey(wallet);
    final init = request.initTokenAddress;
    final tx = _parse(request.transaction);
    final initTx = init == null ? null : _parse(init);
    if (tx.blockhash != request.blockhash || (initTx != null && initTx.blockhash != request.blockhash)) {
      throw const FormatException('Solana blockhash does not match the signing request');
    }
    tx.signerIndex(key);
    initTx?.signerIndex(key);
    // Both messages must be serializable before requesting either signature.
    tx.checkedMessage();
    initTx?.checkedMessage();
    return (key, tx, initTx);
  }

  @override
  bool checkTxData() {
    try {
      _checkedTransactions(txData._signingRequest);
      return true;
    } on Exception {
      return false;
    } on ArgumentError {
      return false;
    }
  }

  @override
  SolTxData sign() {
    final request = txData._signingRequest;
    final (key, tx, initTx) = _checkedTransactions(request);
    final init = request.initTokenAddress;
    final signature = wallet.sign(request.transaction);
    tx.addSignature(key, _signatureBytes(signature));
    final initSignature = init == null ? null : wallet.sign(init);
    initTx?.addSignature(key, _signatureBytes(initSignature));

    if (request != txData._signingRequest) throw StateError('Solana request changed during signing');
    txData.signature = signature;
    txData.initTokenAddressSignature = initSignature;
    txData._signed = (request, signature, initSignature);
    txData.isSigned = true;
    return txData;
  }

  @override
  bool verify() {
    if (!txData._matchesSignedTransaction) return false;
    try {
      final key = solSignerKey(wallet);
      _parse(txData.transaction).addSignature(key, _signatureBytes(txData.signature));
      final init = txData.initTokenAddress;
      if (init == null) return txData.initTokenAddressSignature == null;
      _parse(init).addSignature(key, _signatureBytes(txData.initTokenAddressSignature));
      return true;
    } on Exception {
      return false;
    } on ArgumentError {
      return false;
    }
  }
}
