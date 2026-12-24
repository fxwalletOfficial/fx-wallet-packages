import 'dart:typed_data';

import 'package:bs58check/bs58check.dart' show base58;
import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/utils/blake2b.dart';

/// Confirmed payment values in raw units, supplied independently of the unsigned transaction.
/// For a native sweep [amount] is the exact confirmed receipt and [maximumDebit] is the spending limit.
class AlphTransfer {
  final int networkId;
  final String sender;
  final String recipient;
  final BigInt amount;
  final BigInt fee;
  final String? tokenId;
  final BigInt? maximumDebit;

  const AlphTransfer({
    required this.networkId,
    required this.sender,
    required this.recipient,
    required this.amount,
    required this.fee,
    this.tokenId,
    this.maximumDebit,
  });

  void check(Uint8List bytes, {required Uint8List publicKey}) {
    final tx = AlphDecodedTx.decode(bytes, expectedNetworkId: networkId, expectedPublicKey: publicKey);
    final limit = maximumDebit;
    if (limit == null) {
      tx.checkTransfer(sender: sender, recipient: recipient, amount: amount, expectedFee: fee, tokenId: tokenId);
      return;
    }
    if (tokenId != null) throw const FormatException('ALPH sweeps require the native asset');
    final output = tx.checkMaxTransfer(sender: sender, recipient: recipient, maximumDebit: limit, expectedFee: fee);
    if (output.attoAlphAmount != amount) throw const FormatException('ALPH sweep amount mismatch');
  }
}

/// Native and token transfers built without a stateful script. All amounts are raw units.
class AlphDecodedTx {
  final int networkId;
  final BigInt fee;

  /// Null when the input hints do not establish one valid P2PKH asset group.
  final int? sourceGroup;
  final List<String> inputAddresses;
  final List<AlphDecodedOutput> outputs;

  AlphDecodedTx._(this.networkId, this.fee, this.sourceGroup, this.inputAddresses, this.outputs);

  /// Reads the unsigned v0 codec. Reject unsupported scripts and unconsumed bytes.
  factory AlphDecodedTx.decode(Uint8List bytes, {Uint8List? expectedPublicKey, int? expectedNetworkId}) {
    final reader = _Reader(bytes);
    if (reader.byte() != 0) throw const FormatException('Unsupported ALPH version');
    final networkId = reader.byte();
    if (expectedNetworkId != null && networkId != expectedNetworkId) throw const FormatException('ALPH network mismatch');
    if (reader.byte() != 0) throw const FormatException('Unsupported ALPH stateful script');
    final fee = BigInt.from(reader.count()) * reader.u256();
    final inputs = <String>[];
    final inputCount = reader.count();
    int? sourceGroup;
    var validGroup = true;
    for (var i = 0; i < inputCount; i++) {
      // AssetOutputRef contains a big-endian hint and an opaque 32-byte key.
      final hint = ByteData.sublistView(reader.take(36)).getUint32(0);
      final group = _group(hint);
      sourceGroup ??= group;
      if (hint.isEven || group != sourceGroup) validGroup = false;
      final unlock = reader.byte();
      if (unlock == 0) {
        final key = reader.take(33);
        if (expectedPublicKey != null && !_sameKey(key, expectedPublicKey)) throw const FormatException('ALPH signing key mismatch');
        final hash = Blake2b.getBlake2bHash(key);
        if (_p2pkhGroup(hash) != group) validGroup = false;
        inputs.add(base58.encode(Uint8List.fromList([0, ...hash])));
      } else if (unlock == 3 && inputs.isNotEmpty) {
        inputs.add(inputs.last);
      } else {
        throw const FormatException('Unsupported ALPH unlock script');
      }
    }
    final outputs = <AlphDecodedOutput>[];
    final outputCount = reader.count();
    for (var i = 0; i < outputCount; i++) {
      final amount = reader.u256();
      final script = reader.take(33);
      if (script.first != 0 && script.first != 2) throw const FormatException('Unsupported ALPH lockup script');
      if (reader.take(8).any((byte) => byte != 0)) throw const FormatException('Unexpected ALPH lock time');
      final tokens = <AlphDecodedToken>[];
      final tokenCount = reader.count();
      for (var j = 0; j < tokenCount; j++) {
        tokens.add(AlphDecodedToken._(hex.encode(reader.take(32)), reader.u256()));
      }
      if (reader.count() != 0) throw const FormatException('Unexpected ALPH output data');
      outputs.add(AlphDecodedOutput._(base58.encode(script), amount, List.unmodifiable(tokens)));
    }
    if (reader.offset != bytes.length) throw const FormatException('Trailing ALPH transaction data');
    return AlphDecodedTx._(networkId, fee, validGroup ? sourceGroup : null, List.unmodifiable(inputs), List.unmodifiable(outputs));
  }

  static bool _sameKey(Uint8List key, Uint8List expected) {
    if (key.length != expected.length) return false;
    for (var i = 0; i < key.length; i++) {
      if (key[i] != expected[i]) return false;
    }
    return true;
  }

  // groupOfP2pkhAddress in Alephium Web3 folds the 32-bit DJB2 asset hint into four groups.
  static int _p2pkhGroup(List<int> hash) {
    var hint = 5381;
    for (final byte in hash) {
      hint = (hint * 33 + byte) & 0xffffffff;
    }
    return _group(hint | 1);
  }

  static int _group(int hint) => (hint ^ (hint >> 8) ^ (hint >> 16) ^ (hint >> 24)) & 3;

  /// A cold signer only has the transaction. Outgoing payments also supply the confirmed fee.
  void checkSourceAndFee({required String sender, BigInt? expectedFee}) {
    if (inputAddresses.any((address) => address != sender)) {
      throw const FormatException('Unsupported ALPH transaction: input not owned by signer');
    }
    if (sourceGroup == null || inputAddresses.isEmpty || outputs.isEmpty || fee <= BigInt.zero || (expectedFee != null && fee != expectedFee)) {
      throw const FormatException('ALPH transfer source or fee mismatch');
    }
  }

  /// A native sweep pays one recipient with no change. The wallet balance is a spending cap,
  /// not proof that the node included every spendable input.
  AlphDecodedOutput checkMaxTransfer({
    required String sender,
    required String recipient,
    required BigInt maximumDebit,
    required BigInt expectedFee,
  }) {
    checkSourceAndFee(sender: sender, expectedFee: expectedFee);
    if (outputs.length != 1 || outputs.single.address != recipient || outputs.single.tokens.isNotEmpty) {
      throw const FormatException('Invalid ALPH sweep destination');
    }
    final output = outputs.single;
    if (output.attoAlphAmount <= BigInt.zero || output.attoAlphAmount + fee > maximumDebit) {
      throw const FormatException('Invalid ALPH sweep amount');
    }
    return output;
  }

  // The supported single-token or NFT transfer attaches exactly 0.001 ALPH to the recipient.
  static final _tokenDustAttoAlph = BigInt.from(1_000_000_000_000_000);

  /// Only the sender may receive change. For self-transfers the first output is the destination.
  AlphDecodedOutput checkTransfer({
    required String sender,
    required String recipient,
    required BigInt amount,
    required BigInt expectedFee,
    String? tokenId,
  }) {
    checkSourceAndFee(sender: sender, expectedFee: expectedFee);
    if (amount <= BigInt.zero) throw const FormatException('Invalid ALPH transfer amount');
    final external = outputs.where((output) => output.address != sender).toList();
    final target = external.isEmpty ? outputs.first : external.first;
    if (external.length > 1 || target.address != recipient) throw const FormatException('ALPH recipient mismatch');
    if (tokenId == null) {
      if (target.tokens.isNotEmpty || target.attoAlphAmount != amount) throw const FormatException('ALPH amount mismatch');
    } else {
      if (target.tokens.length != 1 || target.tokens.single.tokenId != tokenId.toLowerCase() ||
          target.tokens.single.amount != amount || target.attoAlphAmount != _tokenDustAttoAlph) {
        throw const FormatException('ALPH token transfer mismatch');
      }
    }
    return target;
  }
}

class AlphDecodedOutput {
  final String address;
  final BigInt attoAlphAmount;
  final List<AlphDecodedToken> tokens;
  AlphDecodedOutput._(this.address, this.attoAlphAmount, this.tokens);
}

class AlphDecodedToken {
  final String tokenId;
  final BigInt amount;
  AlphDecodedToken._(this.tokenId, this.amount);
}

class _Reader {
  final Uint8List bytes;
  int offset = 0;
  _Reader(this.bytes);

  int byte() {
    if (offset >= bytes.length) throw const FormatException('Truncated ALPH transaction');
    return bytes[offset++];
  }

  Uint8List take(int size) {
    if (offset + size > bytes.length) throw const FormatException('Truncated ALPH transaction');
    offset += size;
    return Uint8List.sublistView(bytes, offset - size, offset);
  }

  // Compact signed I32 for nonnegative counts and gas, unsigned U256 for amounts.
  int count() => _compact(signed: true).toInt();
  BigInt u256() => _compact(signed: false);

  BigInt _compact({required bool signed}) {
    final header = byte();
    final mode = header >> 6;
    final width = mode == 3 ? (header & 63) + 4 : (1 << mode) - 1;
    if (width > (signed ? 4 : 32) || (signed && mode != 3 && (header & 32) != 0)) {
      throw const FormatException('Invalid ALPH compact integer');
    }
    var value = BigInt.from(mode == 3 ? 0 : header & 63);
    for (final next in take(width)) {
      value = (value << 8) | BigInt.from(next);
    }
    if (signed && value.bitLength > 31) throw const FormatException('Negative ALPH integer');
    return value;
  }
}
