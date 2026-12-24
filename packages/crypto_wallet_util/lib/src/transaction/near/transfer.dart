import 'dart:convert';

import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';
import 'package:crypto_wallet_util/src/utils/hex.dart';

import '../ed25519_transfer.dart';
import 'near_lib.dart';

void _check(bool valid) {
  if (!valid) throw const FormatException('Invalid NEAR transfer');
}

// The supported FT registration attaches exactly 0.00125 NEAR, in canonical decimal yoctoNEAR.
const _ftRegistrationDepositYoctoNear = '1250000000000000000000';

BigInt _amount(String value) {
  _check(RegExp(r'^[0-9]{1,39}$').hasMatch(value));
  final amount = BigInt.parse(value);
  _check(amount > BigInt.zero && amount.bitLength <= 128);
  return amount;
}

void _account(String value) {
  _check(value.length >= 2 && value.length <= 64 && RegExp(r'^[a-z0-9]+(?:[._-][a-z0-9]+)*$').hasMatch(value));
}

/// The legacy endpoint uses implicit Ed25519 senders and Borsh V0 transactions.
/// Hash the original argument bytes, not a re-encoding of the parsed JSON.
AccountTransfer decodeNearTransfer(Transaction tx, String hash) {
  _check(tx.publicKey.keyType == 0 && RegExp(r'^[0-9a-f]{64}$').hasMatch(tx.signerId));
  _check(tx.publicKey.data == tx.signerId && tx.blockHash.length == 64 && hash.length == 64);
  _check(tx.actions.isNotEmpty && tx.actions.length <= 2);
  _account(tx.receiverId);
  final nonce = _amount(tx.nonce);
  _check(nonce.bitLength <= 64);
  List<int> sized(List<int> data) => [...encodeBigInt(BigInt.from(data.length), bitLength: 32), ...data];
  final bytes = [
    ...sized(utf8.encode(tx.signerId)), tx.publicKey.keyType, ...hex.decode(tx.publicKey.data),
    ...encodeBigInt(nonce, bitLength: 64), ...sized(utf8.encode(tx.receiverId)), ...hex.decode(tx.blockHash),
    ...encodeBigInt(BigInt.from(tx.actions.length), bitLength: 32),
  ];

  String recipient = tx.receiverId;
  String? contract;
  String? tokenId;
  String? storageAccount;
  BigInt? storageDeposit;
  var amount = BigInt.zero;
  var gas = 0;
  for (final (index, action) in tx.actions.indexed) {
    final native = action.transfer;
    if (native != null) {
      _check(tx.actions.length == 1 && action.enumValue == NearTransferType.transfer && action.functionCall == null);
      amount = _amount(native.deposit);
      bytes.addAll([3, ...encodeBigInt(amount, bitLength: 128)]);
      continue;
    }

    final call = action.functionCall;
    if (call == null || action.enumValue != NearTransferType.functionCall) throw const FormatException('Invalid NEAR action');
    contract = tx.receiverId;
    final deposit = _amount(call.deposit);
    final args = hex.decode(call.args);
    gas += call.gas;
    _check(call.gas > 0 && call.gas <= 300000000000000 && gas <= 300000000000000);
    bytes.addAll([
      2, ...sized(utf8.encode(call.methodName)), ...sized(args),
      ...encodeBigInt(BigInt.from(call.gas), bitLength: 64), ...encodeBigInt(deposit, bitLength: 128),
    ]);

    // Only flat arguments are supported. Duplicate keys can mask a different receiver or amount.
    final keys = <String>{};
    final fields = jsonDecode(utf8.decode(args), reviver: (key, value) {
      if (key is String) _check(keys.add(key));
      return value;
    });
    if (fields is! Map || fields.values.any((v) => v is! String)) throw const FormatException('Invalid NEAR arguments');
    if (call.methodName == 'storage_deposit') {
      // Only the existing FT registration may precede a transfer to that same account.
      _check(index == 0 && tx.actions.length == 2 && fields.length == 1);
      _check(call.deposit == _ftRegistrationDepositYoctoNear && fields['account_id'] is String);
      storageAccount = fields['account_id'];
      storageDeposit = deposit;
      continue;
    }

    _check(index == tx.actions.length - 1 && fields.length == 2 && deposit == BigInt.one && fields['receiver_id'] is String);
    recipient = fields['receiver_id'];
    _account(recipient);
    _check(storageAccount == null || storageAccount == recipient);
    if (call.methodName == 'ft_transfer' && fields['amount'] is String) {
      amount = _amount(fields['amount']);
    } else if (call.methodName == 'nft_transfer' && storageAccount == null && fields['token_id'] is String) {
      tokenId = fields['token_id'];
      _check(tokenId!.isNotEmpty);
      amount = BigInt.one;
    } else {
      throw const FormatException('Unsupported NEAR transfer method');
    }
  }
  _check(amount > BigInt.zero && sha256.convert(bytes).toString() == hash.toLowerCase());
  return AccountTransfer(
    sender: tx.signerId, recipient: recipient, amount: amount, asset: contract, senderPublicKey: tx.publicKey.data,
    isObject: tokenId != null, tokenId: tokenId, storageDeposit: storageDeposit,
  );
}
