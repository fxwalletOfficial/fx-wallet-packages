import 'package:crypto_wallet_util/src/wallets/aptos.dart';

import '../ed25519_transfer.dart';
import 'tx_data.dart';

class AptosTxSigner extends Ed25519TransferSigner<AptosTxData> {
  AptosTxSigner(super.wallet, super.txData);

  @override
  bool get acceptsWallet => wallet is AptosCoin;
}
