import 'package:crypto_wallet_util/src/config/config.dart';
import 'package:crypto_wallet_util/src/forked_lib/psbt/psbt.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/wallets/btc.dart';

import 'psbt_tx_data.dart';
import 'psbt_tx_signer.dart';

class PSBTSigner {
  String psbtSignature;
  BtcTransferInfo tx;

  PSBTSigner(this.psbtSignature, this.tx);

  WalletSetting get chainConf => getChainConfig(tx.chain).mainnet;

  static String serializeTxToPsbtData(BtcTransferInfo tx) {
    return PSBT.fromTransferPsbt(tx).serialize();
  }

  sign() {
    final original = PsbtTxData.fromHash(tx.origin.hex, isTaproot: tx.txType == BtcTxType.TAPROOT, chain: tx.chain);
    final response = PSBT.parse(psbtSignature);
    final plan = original.psbt;
    if (response.psbtMap['global']['00'] != plan.psbtMap['global']['00']) {
      throw const FormatException('Signed PSBT does not match the unsigned transaction');
    }

    // A device may omit metadata. Only import the signatures, and verify
    // against the amounts and scripts in the original request.
    for (var i = 0; i < plan.inputs.length; i++) {
      final source = response.inputs[i];
      final parent = plan.inputs[i].previousTransaction;
      if (parent != null && parent.transactionHash != plan.unsignedTransaction!.inputs[i].transactionHash) {
        throw const FormatException('Incorrect previous transaction');
      }
      final partial = source.partialSigs!;
      final tapSignature = source.taprootKeySpendSignature;
      if (original.isTaproot && tapSignature != null && partial.isEmpty) {
        plan.setTaprootKeySpendSignature(i, tapSignature);
      } else if (!original.isTaproot && tapSignature == null && partial.length == 2) {
        plan.addSignature(i, partial[0], partial[1]);
      } else {
        throw FormatException('Unexpected PSBT signatures for input $i');
      }
    }
    if (!PsbtTxSigner(BtcCoin(), original).verify()) throw const FormatException('Invalid PSBT signatures');
    original.isSigned = true;
    return original.getSignedTxHex();
  }
}
