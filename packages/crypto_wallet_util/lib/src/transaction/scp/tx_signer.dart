import 'package:crypto_wallet_util/src/transaction/sc/signing.dart';
import 'package:crypto_wallet_util/src/transaction/scp/tx_data.dart';
import 'package:crypto_wallet_util/src/type/tx_signer_type.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/wallets/sc.dart';

class ScpTxSigner extends TxSigner {
  @override
  final ScpTxData txData;

  ScpTxSigner(WalletType wallet, this.txData) : super(wallet: wallet);

  @override
  ScpTxData sign() => signScTransaction(wallet, txData, 'SCP');

  @override
  bool verify() {
    if (wallet is! SiaCoin || !txData.matchesSignedTransaction) return false;
    for (var i = 0; i < txData.toSign.length; i++) {
      if (!wallet.verify(txData.transactionSignatures[i].signature, txData.toSign[i])) return false;
    }
    return true;
  }
}
