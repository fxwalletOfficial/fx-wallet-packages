part of 'tx_data.dart';

/// Require [AlphTxData] and wallet. 
class AlphTxSigner extends TxSigner {
  @override
  final AlphTxData txData;
  AlphTxSigner(WalletType wallet, this.txData) : super(wallet: wallet);

  @override
  AlphTxData sign() {
    if (wallet is! AlphCoin) throw ArgumentError('ALPH signing requires an AlphCoin wallet');
    txData.checkedBytes();
    final signature = wallet.sign(txData.txId);
    if (!wallet.verify(signature, txData.txId)) throw const FormatException('Invalid ALPH signature');
    txData._setSignature(signature);
    return txData;
  }

  @override
  bool verify() {
    if (wallet is! AlphCoin || !txData.matchesSignedTransaction) return false;
    try {
      return wallet.verify(txData.signature, txData.txId);
    } on ArgumentError {
      return false;
    } on FormatException {
      return false;
    }
  }
}
