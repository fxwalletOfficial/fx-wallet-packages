import 'package:crypto_wallet_util/src/transaction/sol/tx_data.dart';
import 'package:crypto_wallet_util/src/transaction/sol/v2/messages/message.dart';
import 'package:crypto_wallet_util/src/type/tx_signer_type.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';

/// Require [SolTxData] and wallet. 
class SolTxSigner extends TxSigner {
  @override
  final SolTxData txData;
  SolTxSigner(WalletType wallet, this.txData) : super(wallet: wallet);

  // Validate both messages before signing either one.
  void _checkMessages() {
    Message.fromList(txData.transaction.toUint8List());
    final initTokenAddress = txData.initTokenAddress;
    if (initTokenAddress != null) Message.fromList(initTokenAddress.toUint8List());
  }

  @override
  SolTxData sign() {
    _checkMessages();
    txData.signature = wallet.sign(txData.transaction);
    if (txData.initTokenAddress != null) {
      txData.initTokenAddressSignature = wallet.sign(txData.initTokenAddress!);
    }
    txData.isSigned = true;
    return txData;
  }

  @override
  bool verify() {
    if (!txData.isSigned) return false;
    try {
      _checkMessages();
    } on FormatException {
      return false;
    } on ArgumentError {
      return false;
    }
    if (!wallet.verify(txData.signature, txData.transaction)) return false;
    if (txData.initTokenAddress != null) {
      if (!wallet.verify(
          txData.initTokenAddressSignature!, txData.initTokenAddress!))
        return false;
    }
    return true;
  }
}
