import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto_wallet_util/src/type/tx_data_type.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/ed25519.dart';
import 'package:crypto_wallet_util/src/utils/hex.dart';
import 'package:crypto_wallet_util/src/wallets/sc.dart';

/// SC and SCP share the validation order, but own different wire formats and signature slots.
abstract class ScSigningData extends TxData {
  final List<String> toSign;
  ScSigningData(List<String> digests) : toSign = List.of(digests);

  Map<String, dynamic> get transaction;
  void validateForSigning(Uint8List publicKey);
  void applySignatures(Uint8List publicKey, List<Uint8List> signatures);
}

T signScTransaction<T extends ScSigningData>(WalletType wallet, T data, String chain) {
  if (wallet is! SiaCoin) throw ArgumentError('$chain signing requires a SiaCoin wallet');
  final key = wallet.publicKey;
  data.validateForSigning(key);
  data.applySignatures(key, signScDigests(wallet, data.toSign));
  return data;
}

/// Revalidate after signing and verify every slot before staging any writes.
Map<String, dynamic> prepareScSignatureUpdate(ScSigningData data, Uint8List publicKey, List<Uint8List> signatures) {
  data.validateForSigning(publicKey);
  checkScSignatures(publicKey, data.toSign, signatures);
  return copyScTransaction(data.transaction);
}

bool isScDigest(String digest) => isHexString(complete0xHex(digest), length: 32);

Map<String, dynamic> copyScTransaction(Map<String, dynamic> transaction) => jsonDecode(jsonEncode(transaction)) as Map<String, dynamic>;

void checkScSigningKey(String key, String? expectedKey) {
  if (!key.startsWith('ed25519:')) throw StateError('Unsupported SC/SCP signing key');
  final keyHex = strip0xHex(key.substring('ed25519:'.length).toLowerCase());
  if (keyHex.length != 64 || !isScDigest(keyHex) || (expectedKey != null && keyHex != expectedKey)) {
    throw StateError('SC/SCP input key does not match the signing account');
  }
}

List<Uint8List> signScDigests(SiaCoin wallet, List<String> digests) {
  return digests.map((digest) {
    final encoded = wallet.sign(digest);
    final bytes = base64.decode(encoded);
    if (base64.encode(bytes) != encoded) throw const FormatException('Invalid SC/SCP signature encoding');
    return bytes;
  }).toList();
}

/// Both local and external signatures must pass the same checks before any slot is written.
void checkScSignatures(Uint8List publicKey, List<String> digests, List<Uint8List> signatures) {
  if (digests.isEmpty || signatures.length != digests.length) throw ArgumentError('Signature count mismatch');
  for (var i = 0; i < digests.length; i++) {
    if (!ED25519.verify(publicKey, signatures[i], digests[i])) throw const FormatException('Invalid SC/SCP signature');
  }
}
