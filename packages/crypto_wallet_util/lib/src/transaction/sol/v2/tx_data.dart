import 'dart:typed_data';

import 'package:crypto_wallet_util/src/transaction/sol/v2/solana.dart';
import 'package:crypto_wallet_util/src/type/type.dart';

/// Provide another way to get [SolTxData]
class SolTxDataV2 extends TxData {
  final SolanaTransaction solanaTransaction;

  SolTxDataV2(this.solanaTransaction);

  factory SolTxDataV2.fromJson(Map<String, dynamic> params) {
    final tx = SolanaTransaction.legacy(
        payer: Pubkey.fromString(params['feePayer']),
        recentBlockhash: params['recentBlockhash'],
        instructions: (params['instructions'] as List).map((item) {
          return TransactionInstruction(
              data: _parseInstructionData(item['data']),
              programId: Pubkey.fromString(item['programId']),
              keys: (item['keys'] as List)
                  .map((k) => AccountMeta(Pubkey.fromString(k['pubkey']),
                      isSigner: k['isSigner'], isWritable: k['isWritable']))
                  .toList());
        }).toList());

    return SolTxDataV2(tx);
  }

  static Uint8List _parseInstructionData(Object? data) {
    if (data is! List) throw const FormatException('Expected a list of Solana instruction bytes');
    final bytes = Uint8List(data.length);
    for (final (index, value) in data.indexed) {
      // Validate before integer conversion or Uint8List assignment can discard part of the value.
      final byte = value is String ? int.tryParse(value, radix: 10) : value;
      if (byte is! num || !byte.isFinite || byte < 0 || byte > 255 || byte != byte.truncate()) {
        throw FormatException('Invalid Solana instruction byte at index $index');
      }
      bytes[index] = byte.toInt();
    }
    return bytes;
  }

  @override
  Map<String, dynamic> toBroadcast() {
    return {};
  }

  @override
  Map<String, dynamic> toJson() {
    return {};
  }
}
