import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/wallets/sol.dart' show SolCoin;

import 'v2/crypto/nacl.dart' as nacl;
import 'v2/crypto/pubkey.dart';

/// Local signers require a Solana wallet. External signatures use SolanaTransaction.addSignature.
Pubkey solSignerKey(WalletType wallet) {
  if (wallet is! SolCoin) throw ArgumentError('SOL signing requires a SolCoin wallet');
  final bytes = wallet.publicKey;
  if (bytes.length != nacl.pubkeyLength) throw const FormatException('Invalid Solana public key length');
  return Pubkey.fromUint8List(bytes);
}
