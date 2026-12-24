import 'package:crypto_wallet_util/src/wallets/fil.dart';

import '../account_transfer.dart';
import 'tx_data.dart';

class FilTxSigner extends AccountTransferSigner<FilTxData> {
  FilTxSigner(super.wallet, super.txData);

  @override
  bool get acceptsWallet => wallet is FileCoin && txData.acceptsNetwork(wallet as FileCoin);
}
