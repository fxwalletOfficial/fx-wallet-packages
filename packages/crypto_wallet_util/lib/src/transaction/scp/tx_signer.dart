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
  ScpTxData sign() {
    final signer = wallet;
    if (signer is! SiaCoin) throw ArgumentError('SCP signing requires a SiaCoin wallet');
    final key = signer.publicKey;
    txData.validateForSigning(key);
    txData.applySignatures(key, signScDigests(signer, txData.toSign));
    return txData;
  }

  @override
  bool verify() {
    if (wallet is! SiaCoin || !txData.matchesSignedTransaction) return false;
    for (var i = 0; i < txData.toSign.length; i++) {
      if (!wallet.verify(txData.transactionSignatures[i].signature, txData.toSign[i])) return false;
    }
    return true;
  }
}
