import 'package:crypto_wallet_util/src/wallets/near.dart';

import '../ed25519_transfer.dart';
import 'tx_data.dart';

class NearTxSigner extends Ed25519TransferSigner<NearTxData> {
  NearTxSigner(super.wallet, super.txData);

  @override
  bool get acceptsWallet => wallet is NearCoin;
}
