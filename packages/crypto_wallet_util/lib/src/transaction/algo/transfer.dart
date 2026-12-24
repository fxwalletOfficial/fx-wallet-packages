import 'dart:convert';
import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/wallets/algo.dart';

import '../account_transfer.dart';

AccountTransfer decodeAlgoTransfer(String transaction, String message, AccountTransferNetwork network) {
  // algosdk bytesToSign() prefixes the canonical MessagePack bytes with "TX".
  if (message.toLowerCase() != '5458${transaction.toLowerCase()}') {
    throw const FormatException('ALGO signing message mismatch');
  }
  final fields = _AlgoReader(Uint8List.fromList(hex.decode(transaction))).read();
  final asset = fields['type'] == 'axfer';
  final allowed = {
    'type', 'snd', 'fee', 'fv', 'lv', 'gen', 'gh',
    if (asset) ...['arcv', 'aamt', 'xaid'] else ...['rcv', 'amt'],
  };
  // Neither the payment nor registration flow requests a note, lease or extra operation.
  if ((!asset && fields['type'] != 'pay') || !allowed.containsAll(fields.keys)) {
    throw const FormatException('Unexpected ALGO operation');
  }
  // Genesis ID is optional. The genesis hash always binds the transaction to its network.
  final hash = fields['gh'];
  if (hash is! Uint8List || hash.length != 32 || base64Encode(hash) != network.algoGenesisHash ||
      (fields.containsKey('gen') && fields['gen'] != network.algoGenesisId)) {
    throw const FormatException('ALGO network mismatch');
  }

  Uint8List key(String name) {
    final value = fields[name];
    if (value is! Uint8List || value.length != 32) throw const FormatException('Invalid ALGO address');
    return value;
  }

  BigInt number(String name) {
    final value = fields[name] ?? BigInt.zero;
    if (value is! BigInt) throw const FormatException('Invalid ALGO integer');
    return value;
  }

  // Only check the signed interval. Current round and expiry are external state.
  if (!fields.containsKey('fv') || !fields.containsKey('lv') || number('fv') > number('lv')) {
    throw const FormatException('Invalid ALGO validity rounds');
  }

  final sender = key('snd');
  final recipient = key(asset ? 'arcv' : 'rcv');
  final amount = number(asset ? 'aamt' : 'amt');
  final assetId = asset ? number('xaid') : null;
  if (assetId == BigInt.zero) throw const FormatException('Missing ALGO asset');
  final coin = AlgoCoin();
  final from = coin.publicKeyToAddress(sender);
  final to = coin.publicKeyToAddress(recipient);
  return AccountTransfer(
    sender: from,
    senderPublicKey: hex.encode(sender),
    recipient: to,
    amount: amount,
    asset: assetId?.toString(),
    fee: number('fee'),
    register: asset && from == to && amount == BigInt.zero,
  );
}

/// The two supported transactions are flat maps of strings, bytes and uints.
class _AlgoReader {
  final Uint8List data;
  int offset = 0;
  _AlgoReader(this.data);

  Uint8List take(int count) {
    if (count > data.length - offset) throw const FormatException('Truncated ALGO transaction');
    offset += count;
    return Uint8List.sublistView(data, offset - count, offset);
  }

  int byte() => take(1).first;

  Object value() {
    final tag = byte();
    if (tag <= 127) return BigInt.from(tag);
    if (tag >= 0xcc && tag <= 0xcf) return BigInt.parse(hex.encode(take(1 << (tag - 0xcc))), radix: 16);
    if (tag >= 0xa0 && tag <= 0xbf) return utf8.decode(take(tag & 31));
    if (tag == 0xd9) return utf8.decode(take(byte()));
    if (tag == 0xc4) return take(byte());
    if (tag == 0xc5) return take(ByteData.sublistView(take(2)).getUint16(0));
    throw const FormatException('Unsupported ALGO field');
  }

  Map<String, Object> read() {
    final header = byte();
    if (header < 0x80 || header > 0x8f) throw const FormatException('Expected ALGO field map');
    final fields = <String, Object>{};
    for (var i = 0; i < (header & 15); i++) {
      final key = value();
      if (key is! String || fields.containsKey(key)) throw const FormatException('Invalid ALGO field');
      fields[key] = value();
    }
    if (offset != data.length) throw const FormatException('Trailing ALGO bytes');
    return fields;
  }
}
