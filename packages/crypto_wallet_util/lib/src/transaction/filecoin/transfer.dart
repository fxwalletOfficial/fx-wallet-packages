import 'dart:typed_data';

import 'package:blockchain_utils/cbor/cbor.dart';
import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/config/chain/base32/fil.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/address.dart';
import 'package:crypto_wallet_util/src/utils/base32.dart';
import 'package:crypto_wallet_util/src/utils/blake2b.dart';
import 'package:crypto_wallet_util/src/utils/hex.dart';

import '../ed25519_transfer.dart';
import 'fil_lib.dart';

void _check(bool valid) {
  if (!valid) throw const FormatException('Invalid Filecoin transfer');
}

WalletSetting filNetwork(AccountTransferNetwork network) => network == AccountTransferNetwork.mainnet ? FILChain().mainnet : FILChain().testnet;

CborBytesValue _address(String text, WalletSetting network) {
  _check(text.startsWith(network.prefix[0]) && AddressUtils.checkFilecoinAddress(text, network));
  final protocol = int.parse(text[1]);
  if (protocol == 0) {
    var id = int.parse(text.substring(2));
    final bytes = [0];
    while (id >= 128) {
      bytes.add((id & 127) | 128);
      id >>= 7;
    }
    return CborBytesValue([...bytes, id]);
  }
  // f410 encodes namespace 10 before the EVM address. The checksum is not part of the message.
  final decoded = Base32.decode(text.substring(protocol == 4 ? 5 : 2), type: Base32Type.RFC4648);
  return CborBytesValue([protocol, if (protocol == 4) 10, ...decoded.sublist(0, decoded.length - 4)]);
}

BigInt _quantity(String text) {
  _check(RegExp(r'^[0-9]{1,78}$').hasMatch(text));
  return BigInt.parse(text);
}

CborBytesValue _bigInt(BigInt value) {
  return CborBytesValue(value == BigInt.zero ? [] : [0, ...encodeBigInt(value, endian: Endian.big)]);
}

/// The wallet sends simple FIL transfers, including an empty F410 InvokeContract.
AccountTransfer decodeFilTransfer(FilTransaction tx, String digest, AccountTransferNetwork network) {
  final setting = filNetwork(network);
  _check(tx.from.startsWith(setting.prefix) && tx.nonce >= 0 && tx.gasLimit > 0);
  _check(tx.params.isEmpty && tx.method == (tx.to.startsWith('410f', 1) ? 3844450837 : 0));
  final value = _quantity(tx.value);
  final cap = _quantity(tx.gasFeeCap);
  final premium = _quantity(tx.gasPremium);
  _check(value > BigInt.zero && premium <= cap);

  final message = CborListValue<CborObject>.definite([
    const CborIntValue(0), _address(tx.to, setting), _address(tx.from, setting),
    CborIntValue(tx.nonce), _bigInt(value), CborIntValue(tx.gasLimit), _bigInt(cap), _bigInt(premium),
    CborIntValue(tx.method), CborBytesValue([]),
  ]).encode();
  // CIDv1 + dag-cbor + blake2b-256 multihash, followed by the message hash.
  final cid = Uint8List.fromList([0x01, 0x71, 0xa0, 0xe4, 0x02, 0x20, ...Blake2b.getBlake2bHash(Uint8List.fromList(message))]);
  _check(hex.encode(Blake2b.getBlake2bHash(cid)) == digest.toLowerCase());
  return AccountTransfer(sender: tx.from, recipient: tx.to, amount: value, fee: cap * BigInt.from(tx.gasLimit));
}
