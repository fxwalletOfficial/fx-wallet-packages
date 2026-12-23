import 'dart:convert';
import 'dart:typed_data';

import 'package:bs58check/bs58check.dart';

import '../crypto/buffer.dart';
import '../crypto/keypair.dart';
import '../crypto/nacl.dart' as nacl;
import '../crypto/pubkey.dart';
import '../crypto/shortvec.dart' as shortvec;
import '../messages/message.dart';
import '../programs/address_lookup_table/state.dart';
import 'transaction_instruction.dart';

/// Transaction
/// ------------------------------------------------------------------------------------------------

class SolanaTransaction {
  /// One or more signatures for the transaction. Typically created by invoking the [sign] method.
  final List<Uint8List> signatures;

  /// One or more signatures for the transaction. Typically created by invoking the [sign] method.
  final Message message;

  /// Transaction.
  SolanaTransaction({final List<Uint8List>? signatures, required this.message})
      : signatures = signatures ?? [] {
    if (this.signatures.isEmpty) {
      for (int i = 0; i < message.header.numRequiredSignatures; i++) {
        this.signatures.add(Uint8List(nacl.signatureLength));
      }
      return;
    }

    if (this.signatures.length != message.header.numRequiredSignatures)
      throw Exception(
          'Number of required signatures mismatch: ${message.header.numRequiredSignatures}.');
  }

  /// The first Transaction signature (fee payer).
  Uint8List? get signature => signatures.isNotEmpty ? signatures.first : null;

  /// The transaction/message version (`null` == legacy).
  int? get version => message.version;

  /// The transaction/message blockhash.
  String get blockhash => message.recentBlockhash;

  /// Creates a `legacy` transaction.
  factory SolanaTransaction.legacy({
    final List<Uint8List>? signatures,
    required final Pubkey payer,
    required final List<TransactionInstruction> instructions,
    required final String recentBlockhash,
  }) =>
      SolanaTransaction(
          signatures: signatures,
          message: Message.legacy(
              payer: payer,
              instructions: instructions,
              recentBlockhash: recentBlockhash));

  /// Creates a `v0` transaction.
  factory SolanaTransaction.v0({
    final List<Uint8List>? signatures,
    required final Pubkey payer,
    required final List<TransactionInstruction> instructions,
    required final String recentBlockhash,
    final List<AddressLookupTableAccount>? addressLookupTableAccounts,
  }) =>
      SolanaTransaction(
        signatures: signatures,
        message: Message.v0(
          payer: payer,
          instructions: instructions,
          recentBlockhash: recentBlockhash,
          addressLookupTableAccounts: addressLookupTableAccounts,
        ),
      );

  Buffer serialize() {
    // Create a writable buffer large enough to store the transaction data.
    final BufferWriter serializedTransaction = BufferWriter(2048);

    /// Serialize the transaction message.
    final Buffer serializedMessage = message.serialize();

    // Write the [signatures] encoded length.
    final List<int> signaturesEncodedLength =
        shortvec.encodeLength(signatures.length);
    serializedTransaction.setBuffer(signaturesEncodedLength);

    /// Write the [signatures].
    for (final Uint8List signature in signatures) {
      serializedTransaction.setBuffer(signature);
    }

    /// Write the [message].
    serializedTransaction.setBuffer(serializedMessage);

    /// Resize the buffer.
    return serializedTransaction.toBuffer(slice: true);
  }

  Buffer serializeMessage() => message.serialize();

  /// Decodes a `base-58` [encoded] transaction into a [Transaction] object.
  factory SolanaTransaction.fromBase58(final String encoded) =>
      SolanaTransaction.deserialize(base58.decode(encoded));

  /// Decodes a `base-64` [encoded] transaction into a [Transaction] object.
  factory SolanaTransaction.fromBase64(final String encoded) =>
      SolanaTransaction.deserialize(base64.decode(encoded));

  /// Decodes a serialized transaction into a [Transaction] object.
  factory SolanaTransaction.deserialize(
    final Iterable<int> bytes,
  ) {
    // Create a buffer reader over the serialized transaction data.
    final BufferReader reader = BufferReader.fromList(bytes);

    // Read the [signatures].
    final List<Uint8List> signatures = [];
    final int signaturesLength = shortvec.decodeLength(reader);
    if (signaturesLength == 0 || signaturesLength * nacl.signatureLength >= reader.length - reader.offset) {
      throw const FormatException('Invalid Solana signature count');
    }
    for (int i = 0; i < signaturesLength; ++i) {
      signatures.add(reader.getBuffer(nacl.signatureLength).asUint8List());
    }

    // Read the [message].
    final Message message = Message.fromBufferReader(reader);

    if (!reader.isEmpty || signaturesLength != message.header.numRequiredSignatures) {
      throw const FormatException('Trailing bytes or mismatched Solana signature count');
    }
    return SolanaTransaction(signatures: signatures, message: message);
  }

  /// Returns the required signature slot for [pubkey]. Lookup accounts cannot sign.
  int signerIndex(Pubkey pubkey) {
    final index = message.accountKeys.indexOf(pubkey);
    if (index < 0 || index >= message.header.numRequiredSignatures) {
      throw const FormatException('Unknown Solana transaction signer');
    }
    return index;
  }

  /// Validates populated slots against the current message. Zero slots await other signers.
  Uint8List checkedMessage() {
    final bytes = serializeMessage().asUint8List();
    if (signatures.length != message.header.numRequiredSignatures) {
      throw const FormatException('Mismatched Solana signature count');
    }
    for (final (index, signature) in signatures.indexed) {
      if (signature.length != nacl.signatureLength) throw const FormatException('Invalid Solana signature length');
      if (signature.any((byte) => byte != 0)) _checkSignature(bytes, index, signature);
    }
    return bytes;
  }

  void _checkSignature(Uint8List bytes, int index, Uint8List signature) {
    if (signature.length != nacl.signatureLength || !nacl.sign.detached.verifySync(bytes, signature, message.accountKeys[index].toBytes())) {
      throw const FormatException('Invalid Solana signature');
    }
  }

  /// Only commit signatures after the entire batch matches the corresponding accounts.
  void sign(final List<Signer> signers) {
    final bytes = checkedMessage();
    final pending = <int, Uint8List>{};
    for (final signer in signers) {
      final index = signerIndex(signer.pubkey);
      if (signer.seckey.length != nacl.seckeyLength) throw const FormatException('Invalid Solana signing key length');
      final signature = nacl.sign.detached.sync(bytes, signer.seckey);
      _checkSignature(bytes, index, signature);
      pending[index] = signature;
    }
    for (final entry in pending.entries) {
      signatures[entry.key] = entry.value;
    }
  }

  /// Add an externally created [signature] to a transaction. The [pubkey] must correspond to the
  /// fee payer or a signer account in the transaction instructions ([Message.accountKeys]).
  void addSignature(final Pubkey pubkey, final Uint8List signature) {
    final index = signerIndex(pubkey);
    _checkSignature(checkedMessage(), index, signature);
    signatures[index] = Uint8List.fromList(signature);
  }
}
