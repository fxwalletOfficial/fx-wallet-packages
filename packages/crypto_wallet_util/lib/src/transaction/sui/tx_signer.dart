import 'package:crypto_wallet_util/src/wallets/sui.dart';

import '../ed25519_transfer.dart';
import 'tx_data.dart';

class SuiTxSigner extends Ed25519TransferSigner<SuiTxData> {
  SuiTxSigner(super.wallet, super.txData);

  @override
  bool get acceptsWallet => wallet is SuiCoin;
}
