import 'dart:convert' show ascii;
import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/config/constants/constants.dart' show KAS_PREFIX, KLS_PREFIX;
import 'package:crypto_wallet_util/src/transaction/kas/kas_lib.dart';
import 'package:crypto_wallet_util/src/transaction/kas/tx_data.dart';
import 'package:crypto_wallet_util/src/utils/address.dart' show AddressUtils;
import 'package:crypto_wallet_util/src/utils/base32.dart';
import 'package:crypto_wallet_util/src/utils/bech32/bech32.dart' show convertBits;
import 'package:crypto_wallet_util/src/utils/schnorr.dart';
import 'package:pointycastle/digests/blake2b.dart';

/// V1 native v0, single sender, one payment and optional change. Amounts are in sompi.
final class KasTransfer {
  final String chain;
  final String sender;
  final BigInt amount;
  final BigInt fee;
  final String _senderScript;
  final String _recipientScript;
  final Map<(String, int), int> _amounts = {};

  /// Match the original UTXOs by outpoint, never by position or by a transaction ID alone.
  KasTransfer({
    required this.chain,
    required this.sender,
    required String recipient,
    required this.amount,
    required this.fee,
    required List inputs,
  })  : _senderScript = addressScript(sender, chain),
        _recipientScript = addressScript(recipient, chain) {
    if (inputs.isEmpty || amount <= BigInt.zero || fee < BigInt.zero) throw const FormatException('Invalid KAS/KLS transfer');
    for (final input in inputs) {
      if (input is! Map || input['address'] != sender || input['txId'] is! String || input['vOut'] is! int) {
        throw const FormatException('Invalid KAS/KLS UTXO');
      }
      final key = _outpoint(input['txId'], input['vOut']);
      if (_amounts.containsKey(key)) throw const FormatException('Duplicate KAS/KLS UTXO');
      _amounts[key] = kasRawAmount(input['amount']);
    }
  }

  /// Version-zero Schnorr P2PK addresses only. Reject wrong network, padding or checksum.
  static String addressScript(String address, String chain) {
    final normalized = address.toLowerCase();
    if ((chain != KAS_PREFIX && chain != KLS_PREFIX) || (address != normalized && address != address.toUpperCase()) ||
        !normalized.startsWith('$chain:') || normalized.length != chain.length + 62 || !AddressUtils.checkKasAddress(normalized, chain)) {
      throw const FormatException('Invalid KAS/KLS address');
    }
    final encoded = Base32.decode(normalized.substring(chain.length + 1, normalized.length - 8));
    final bytes = convertBits(encoded, 5, 8, strictMode: true);
    if (bytes.length != 33 || bytes.first != 0 || encoded.last.isOdd) throw const FormatException('Unsupported KAS/KLS address type');
    return hex.encode([0x20, ...bytes.skip(1), 0xac]);
  }

  static (String, int) _outpoint(String id, int index) {
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(id) || index < 0 || index > 0xffffffff) {
      throw const FormatException('Invalid KAS/KLS outpoint');
    }
    return (id.toLowerCase(), index);
  }

  /// Compute each SIGHASH_ALL message from approved facts and the actual transaction.
  /// Common commitments are built once for the entire input set.
  List<String> signingHashes(KasTxData tx) {
    if (tx.version != 0 || tx.lockTime != '0' || tx.subnetworkId != '00' * 20 || tx.allowOrphan ||
        tx.inputs.length != _amounts.length || tx.outputs.isEmpty || tx.outputs.length > 2) {
      throw const FormatException('Unsupported KAS/KLS transaction shape');
    }
    final remaining = Map.of(_amounts);
    final outpoints = BytesBuilder();
    final sequences = BytesBuilder();
    final sigOps = BytesBuilder();
    final amounts = <int>[];
    var balance = BigInt.zero;
    for (final input in tx.inputs) {
      final point = input.previousOutpoint;
      final value = remaining.remove(_outpoint(point.transactionId, point.index));
      if (value == null || input.sequence != '0' || input.sigOpCount != 1) throw const FormatException('Invalid KAS/KLS input');
      balance += BigInt.from(value);
      amounts.add(value);
      outpoints.add(_encodePoint(point));
      sequences.add(_u64(0));
      sigOps.addByte(1);
    }

    final outputs = BytesBuilder();
    for (final (i, output) in tx.outputs.indexed) {
      final script = output.scriptPublicKey;
      // Both V1 builders append change after the recipient, including self-transfers.
      if (script.version != 0 || script.scriptPublicKey.toLowerCase() != (i == 0 ? _recipientScript : _senderScript) ||
          output.amount <= 0 || (i == 0 && BigInt.from(output.amount) != amount)) {
        throw const FormatException('KAS/KLS output mismatch');
      }
      balance -= BigInt.from(output.amount);
      outputs.add(_u64(output.amount));
      outputs.add(_script(script.scriptPublicKey));
    }
    if (balance != fee) throw const FormatException('KAS/KLS fee mismatch');

    final common = [0, 0, ..._hash(outpoints.takeBytes()), ..._hash(sequences.takeBytes()), ..._hash(sigOps.takeBytes())];
    // Native transaction: zero lock time, subnetwork, gas and payload hash, followed by SIGHASH_ALL.
    final suffix = [..._hash(outputs.takeBytes()), ...Uint8List(8 + 20 + 8 + 32), 1];
    final previousScript = _script(_senderScript);
    return [
      for (final (i, input) in tx.inputs.indexed)
        hex.encode(_hash([
          ...common, ..._encodePoint(input.previousOutpoint), ...previousScript,
          ..._u64(amounts[i]), ..._u64(0), 1, ...suffix,
        ])),
    ];
  }

  /// Reject a stale or substituted server digest before signing any input.
  List<String> check(KasTxData tx) {
    final hashes = signingHashes(tx);
    for (final (index, input) in tx.inputs.indexed) {
      if (input.signatureScript.toLowerCase() != hashes[index]) throw const FormatException('KAS/KLS signing hash mismatch');
    }
    return hashes;
  }

  /// Validate legacy GSPL replies against the sender key and every checked digest.
  /// Only return canonical scripts after all inputs have passed.
  static List<String> verifiedScripts({
    required String chain,
    required String sender,
    required List<String> messages,
    required List<String> signatures,
  }) {
    if (messages.isEmpty || messages.length != signatures.length) throw const FormatException('KAS/KLS signature count mismatch');
    final publicKey = Uint8List.fromList(hex.decode(addressScript(sender, chain).substring(2, 66)));
    final scripts = <String>[];
    for (final (i, reply) in signatures.indexed) {
      final raw = reply.length == 132 && reply.startsWith('41') && reply.endsWith('01') ? reply.substring(2, 130) : reply;
      if (!RegExp(r'^[0-9a-fA-F]{128}$').hasMatch(raw) || !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(messages[i]) ||
          !Schnorr.verify(publicKey, raw, messages[i])) {
        throw const FormatException('Invalid KAS/KLS signature');
      }
      scripts.add('41${raw}01');
    }
    return scripts;
  }

  static Uint8List _u64(int value) => (ByteData(8)..setUint64(0, value, Endian.little)).buffer.asUint8List();

  static List<int> _encodePoint(PreviousOutpoint point) => [
    ...hex.decode(point.transactionId),
    ...(ByteData(4)..setUint32(0, point.index, Endian.little)).buffer.asUint8List(),
  ];

  static List<int> _script(String script) => [0, 0, ..._u64(script.length ~/ 2), ...hex.decode(script)];

  static final _key = ascii.encode('TransactionSigningHash');
  static Uint8List _hash(List<int> bytes) => Blake2bDigest(digestSize: 32, key: _key).process(Uint8List.fromList(bytes));
}
