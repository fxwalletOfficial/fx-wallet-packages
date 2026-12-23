import 'package:crypto_wallet_util/src/wallets/icp.dart';

import '../ed25519_transfer.dart';
import 'tx_data.dart';

class IcpTxSigner extends AccountTransferSigner<IcpTxData> {
  IcpTxSigner(super.wallet, super.txData);

  @override
  bool get acceptsWallet => wallet is IcpCoin &&
      (wallet as IcpCoin).icpWalletType == (txData.isStoic ? IcpWalletType.stoic : IcpWalletType.plug);
}
