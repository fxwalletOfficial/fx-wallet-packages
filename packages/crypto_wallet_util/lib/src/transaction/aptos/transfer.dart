import 'dart:convert';
import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/utils/digest.dart';

import '../ed25519_transfer.dart';
import '../move_reader.dart';

final _domain = hex.encode(getSHA3Digest(utf8.encode('APTOS::RawTransaction')));
final _framework = '0x${'1'.padLeft(64, '0')}';

/// Single-sender RawTransaction, restricted to the wallet's framework calls.
AccountTransfer decodeAptosTransfer(String transaction, String message, AccountTransferNetwork network) {
  if (message.toLowerCase() != '$_domain${transaction.toLowerCase()}') {
    throw const FormatException('APT signing message mismatch');
  }
  final reader = MoveReader(Uint8List.fromList(hex.decode(transaction)));
  final sender = reader.address();
  reader.u64(); // sequence number
  reader.require(reader.byte() == 2 && reader.address() == _framework);
  final entry = '${reader.text()}::${reader.text()}';
  final register = entry == 'managed_coin::register';
  final object = entry == 'object::transfer';
  final native = entry == 'aptos_account::transfer';
  reader.require(native || object || register || entry == 'coin::transfer' || entry == 'aptos_account::transfer_coins');
  reader.require(reader.length() == (native ? 0 : 1));
  var asset = native ? null : reader.typeTag();
  reader.require(reader.length() == (register ? 0 : 2));
  if (object) {
    reader.require(asset == '$_framework::object::ObjectCore' && reader.length() == 32);
    asset = reader.address();
  }
  if (!register) reader.require(reader.length() == 32);
  final recipient = register ? sender : reader.address();
  if (!object && !register) reader.require(reader.length() == 8);
  final amount = register ? BigInt.zero : object ? BigInt.one : reader.u64();
  final fee = reader.u64() * reader.u64();
  reader.u64(); // expiration
  reader.require(reader.byte() == network.aptosChainId);
  reader.finish();
  return AccountTransfer(
    sender: sender,
    recipient: recipient,
    amount: amount,
    fee: fee,
    asset: asset == '$_framework::aptos_coin::AptosCoin' ? null : asset,
    register: register,
    isObject: object,
  );
}
