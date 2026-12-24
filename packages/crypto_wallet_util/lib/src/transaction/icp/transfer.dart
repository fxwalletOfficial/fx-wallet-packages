import 'dart:convert';
import 'dart:typed_data';

import 'package:blockchain_utils/cbor/cbor.dart';
import 'package:blockchain_utils/layout/constant/constant.dart';
import 'package:blockchain_utils/utils/binary/utils.dart';
import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';
import 'package:crypto_wallet_util/src/utils/hex.dart' show decodeBigInt;
import 'package:crypto_wallet_util/src/wallets/icp.dart';

import '../account_transfer.dart';

// The existing Ledger transfer endpoint encodes exactly one Candid TransferArgs record.
// Type table: blob, Tokens, opt blob, TimeStamp, opt TimeStamp, TransferArgs.
// The fields are in Candid field-id order. Require the schema before reading any amounts.
const _transferSchema = '4449444c06' // DIDL, six types
    '6d7b6c01e0a9b302786e006c01d6f68e8001786e03' // blob, Tokens and optional fields
    '6c06fbca0100c6fcb60201ba89e5c20478' // record: to, fee, memo
    'a2de94eb060282f3f3910c04d8a38ca80d01' // from_subaccount, created_at_time, amount
    '0105'; // one argument of type 5
const _ledger = '00000000000000020101'; // ryjl3-tyaaa-aaaaa-aaaba-cai

void _require(bool condition) {
  if (!condition) throw const FormatException('Invalid ICP Ledger transfer');
}

AccountTransfer _transferArgs(List<int> arg, List<int> sender) {
  const start = _transferSchema.length ~/ 2;
  _require(arg.length == start + 59 && hex.encode(arg.sublist(0, start)) == _transferSchema);
  // to (vec nat8), fee, memo, from_subaccount, created_at_time, amount.
  final values = arg.sublist(start);
  _require(values.first == 32);
  final recipient = Uint8List.fromList(values.sublist(1, 33));
  _require(ByteData.sublistView(recipient).getUint32(0) == getCrc32(recipient.sublist(4)));
  final fee = decodeBigInt(values.sublist(33, 41));
  // The existing order has a zero nat64 memo and two absent optional fields.
  _require(values.getRange(41, 51).every((byte) => byte == 0));
  final amount = decodeBigInt(values.sublist(51));
  _require(amount > BigInt.zero && fee > BigInt.zero);
  return AccountTransfer(
    sender: IcpCoin().addressFromPrincipal(Principal(Uint8List.fromList(sender))),
    recipient: hex.encode(recipient),
    amount: amount,
    fee: fee,
  );
}

// IC request IDs hash each key/value independently, sorted by hashed key. The CBOR
// envelope itself is not signed. The only integer in this request is ingress_expiry.
List<int> _challenge(Map<String, List<int>> fields) {
  final pairs = [
    for (final entry in fields.entries)
      [...sha256.convert(utf8.encode(entry.key)).bytes, ...sha256.convert(entry.value).bytes],
  ]..sort(BytesUtils.compareBytes);
  final requestId = sha256.convert(pairs.expand((pair) => pair).toList());
  return [...ascii.encode('\x0aic-request'), ...requestId.bytes];
}

AccountTransfer decodeIcpTransfer(String transaction, String message, {required bool isStoic}) {
  try {
    _require(transaction.length <= 1024 && message.length == (isStoic ? 86 : 64));
    final bytes = hex.decode(transaction);
    final root = CborObject.fromCbor(bytes);
    _require(root is CborTagValue && root.tags.length == 1 && root.tags.single == 55799);
    final content = root.value as CborMapValue;
    // Reject duplicate fields and trailing bytes even if the decoder accepts a prefix.
    _require(content.isDefinite && content.value.length == 7 && BytesUtils.bytesEqual(root.encode(), bytes));
    final fields = <String, CborObject>{
      for (final entry in content.value.entries) (entry.key as CborStringValue).value: entry.value,
    };
    List<int> blob(String name) => (fields[name] as CborBytesValue).value;
    _require((fields['request_type'] as CborStringValue).value == 'call');
    _require((fields['method_name'] as CborStringValue).value == 'transfer');
    _require(hex.encode(blob('canister_id')) == _ledger);
    final sender = blob('sender');
    _require(sender.length == 29 && sender.last == 2 && blob('nonce').length == 16);
    final expiry = (fields['ingress_expiry'] as CborIntValue).value;
    _require(expiry > 0);
    final transfer = _transferArgs(blob('arg'), sender);
    final challenge = _challenge({
      'request_type': ascii.encode('call'),
      'method_name': ascii.encode('transfer'),
      'canister_id': blob('canister_id'),
      'arg': blob('arg'),
      'sender': sender,
      'nonce': blob('nonce'),
      'ingress_expiry': LayoutConst.lebU64().serialize(BigInt.from(expiry)),
    });
    _require(hex.encode(isStoic ? challenge : sha256.convert(challenge).bytes) == message.toLowerCase());
    return transfer;
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException('Malformed ICP Ledger request');
  }
}
