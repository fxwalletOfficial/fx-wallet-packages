import 'package:crypto_wallet_util/src/wallets/algo.dart';

import '../ed25519_transfer.dart';
import 'tx_data.dart';

class AlgoTxSigner extends Ed25519TransferSigner<AlgoTxData> {
  AlgoTxSigner(super.wallet, super.txData);

  @override
  bool get acceptsWallet => wallet is AlgoCoin;
}
