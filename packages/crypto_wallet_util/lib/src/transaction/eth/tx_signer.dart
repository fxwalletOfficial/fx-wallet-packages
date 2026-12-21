import 'package:crypto_wallet_util/src/transaction/eth/tx_data.dart';
import 'package:crypto_wallet_util/src/type/tx_signer_type.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';

/// Require [EthTxData] and wallet.
class EthTxSigner extends TxSigner {
  @override
  final EthTxData txData;
  EthTxSigner(WalletType wallet, this.txData) : super(wallet: wallet);

  @override
  EthTxData sign() {
    if (txData.txType == EthTxType.eip7702) {
      txData.authorization.validateForSender(wallet.publicKeyToAddress(wallet.publicKey), txData.data.nonce);
    }
    final msg = txData.getMessageToSign();
    final result = EcdaSignature.signForEth(msg, wallet.privateKey);
    txData.txsMsg(result.v, hexToBigInt(result.r.toHex()), hexToBigInt(result.s.toHex()));
    txData.message = msg.toStr();
    return txData;
  }

  @override
  bool verify() {
    final r = txData.data.r;
    final s = txData.data.s;
    final v = txData.data.v;
    if (!txData.isSigned || r == null || s == null || v == null) return false;

    final typed = txData.txType != EthTxType.legacy;
    final chainId = txData.network.chainId;
    if (!EcdaSignature.isValidEthSignature(r, s, v, chainId: chainId, vIsBareRecoveryId: typed)) return false;
    final recoveryId = typed ? v : EcdaSignature.calculateEthSigRecovery(v, chainId: chainId);
    try {
      if (txData.serialize().toStr() != txData.signature) return false;
      final publicKey = EcdaSignature.recoverPublicKey(r, s, recoveryId, txData.getMessageToSign());
      if (publicKey == null) return false;
      final sender = getKeccakDigest(publicKey).sublist(12).toStr();
      if (sender != strip0xHex(wallet.publicKeyToAddress(wallet.publicKey).toLowerCase())) return false;
      if (txData.txType == EthTxType.eip7702) txData.authorization.validateForSender(sender, txData.data.nonce);
      return true;
    } on FormatException {
      return false;
    } on ArgumentError {
      return false;
    } on StateError {
      return false;
    }
  }
}
