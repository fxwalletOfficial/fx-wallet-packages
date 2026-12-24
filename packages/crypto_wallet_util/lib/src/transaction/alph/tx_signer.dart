part of 'tx_data.dart';

/// Use [AlphTxSigner.forTransfer] for outgoing payments.
class AlphTxSigner extends TxSigner {
  @override
  final AlphTxData txData;
  final AlphTransfer? _transfer;

  /// Compatibility entry point. Checks the transaction ID but has no confirmed payment details.
  AlphTxSigner(WalletType wallet, this.txData) : _transfer = null, super(wallet: wallet);

  /// Use locally confirmed payment details to check both signing and verification.
  AlphTxSigner.forTransfer(AlphCoin wallet, this.txData, {required AlphTransfer transfer}) : _transfer = transfer, super(wallet: wallet);

  void _checkTransaction() {
    if (wallet is! AlphCoin) throw ArgumentError('ALPH signing requires an AlphCoin wallet');
    final bytes = txData.checkedBytes();
    _transfer?.check(bytes, publicKey: wallet.publicKey);
  }

  @override
  bool checkTxData() {
    try {
      _checkTransaction();
      return true;
    } on FormatException {
      return false;
    } on ArgumentError {
      return false;
    }
  }

  @override
  AlphTxData sign() {
    final raw = txData.unsignedTx;
    final id = txData.txId;
    _checkTransaction();
    final signature = wallet.sign(id);
    if (!wallet.verify(signature, id)) throw const FormatException('Invalid ALPH signature');
    if (raw != txData.unsignedTx || id != txData.txId) throw StateError('ALPH transaction changed during signing');
    txData._setSignature(signature);
    return txData;
  }

  @override
  bool verify() {
    if (!txData._matchesSignature) return false;
    try {
      _checkTransaction();
      return wallet.verify(txData.signature, txData.txId);
    } on ArgumentError {
      return false;
    } on FormatException {
      return false;
    }
  }
}
