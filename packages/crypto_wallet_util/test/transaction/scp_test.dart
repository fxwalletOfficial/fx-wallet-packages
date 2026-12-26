import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'package:crypto_wallet_util/src/wallets/sc.dart';
import 'package:crypto_wallet_util/transaction.dart';

void main() async {
  const String mnemonic =
      'elite proof vital episode image acoustic panda ridge welcome clump clerk riot';

  /// Known values from the JS reference script output.
  const expectedAddress =
      '328c18b6cbdb538185aaf58a3e5e71fa17d66e93ae39c1426864ba3b7903b9d56050b56937f8';
  const expectedDigestHex =
      'ad4eddb6bded2b7925fce75d17936f299d455b91b09b49b40f96d8b53c99aefe';
  const expectedSignatureBase64 =
      '+do9LFX2kmjeLEjeq1718QFaCGklqRu1eYBPspb1eNvNuVctZegxGvz56psdHo8DnDiHEeAkFXTmCzxYl9hoAg==';

  final wallet = await SiaCoin.fromMnemonic(mnemonic);

  /// Load the unsigned transaction fixture matching the JS
  /// `HARDCODED_UNSIGNED_TX` in scp-v2-api-local-test.mjs.
  final unsignedJson = json.decode(
      File('./test/transaction/data/scp_unsigned.json')
          .readAsStringSync(encoding: utf8));
  final unsignedTx = ScpUnsignedTransaction.fromJson(unsignedJson);

  group('scp account derivation', () {
    test('derives the expected address from mnemonic', () {
      expect(wallet.address, expectedAddress);
    });
  });

  group('scp digest computation', () {
    test('matches independent Python BLAKE2b vectors in signature slot order', () {
      final raw = unsignedTx.toJson();
      final id = '01' * 32;
      final inputs = raw['siacoinInputs'] as List;
      final slots = raw['transactionSignatures'] as List;
      inputs.add(<String, dynamic>{...inputs.first, 'parentID': id});
      slots.insert(0, ScpTransactionSignature(parentID: id).toJson());
      final data = ScpTxData.fromUnsigned(raw, publicKey: wallet.publicKey);
      expect(data.toSign, [
        '3fe17334437ee56517b93598cd543fb975bc04ea1d8fb49ab55e2e64f0790065',
        '4b35110f59280287ac6b3697ad3d654d898d3de27f2c13fa0c0488e194ec4785',
      ]);
    });

    test('rejects negative and fractional base units for outputs and fees', () {
      for (final value in ['-1', '1.5']) {
        final output = ScpUnsignedTransaction.fromJson(unsignedJson);
        output.siacoinOutputs[0] = ScpSiacoinOutput(value: value, unlockHash: output.siacoinOutputs.first.unlockHash);
        final fee = ScpUnsignedTransaction.fromJson(unsignedJson)..minerFees[0] = value;
        final error = value == '-1' ? throwsArgumentError : throwsFormatException;
        expect(() => ScpSigHash.computeDigests(output), error);
        expect(() => ScpSigHash.computeDigests(fee), error);
      }
    });

    final invalidChange = expectedAddress.replaceRange(75, 76, '9');

    test('rejects an invalid change checksum during output normalization', () {
      final raw = unsignedTx.toJson();
      expect(raw['siacoinOutputs'][1]['unlockHash'], expectedAddress);
      raw['siacoinOutputs'][1]['unlockHash'] = invalidChange;
      expect(() => ScpUnsignedTransaction.normalizeFields(raw), throwsFormatException);
    });

    test('rejects an invalid change checksum on a directly supplied output before hashing', () {
      final tx = ScpUnsignedTransaction.fromJson(unsignedJson);
      tx.siacoinOutputs[1] = ScpSiacoinOutput(value: tx.siacoinOutputs[1].value, unlockHash: invalidChange);
      expect(() => ScpSigHash.computeDigests(tx), throwsFormatException);
    });

    test('preserves the reference digest for uppercase recipient and change addresses', () {
      final raw = unsignedTx.toJson();
      for (final output in raw['siacoinOutputs'] as List) {
        output['unlockHash'] = (output['unlockHash'] as String).toUpperCase();
      }
      expect(ScpSigHash.computeDigests(ScpUnsignedTransaction.fromJson(raw)), [expectedDigestHex]);
    });

    test('produces the expected digest from HARDCODED_UNSIGNED_TX', () {
      final digests = ScpSigHash.computeDigests(unsignedTx);
      expect(digests.length, 1);
      expect(digests.first, expectedDigestHex);
    });

    test('digest is deterministic', () {
      final d1 = ScpSigHash.computeDigests(unsignedTx);
      final d2 = ScpSigHash.computeDigests(unsignedTx);
      expect(d1, d2);
    });

    test('digest changes when input changes', () {
      final d1 = ScpSigHash.computeDigests(unsignedTx);

      final modified = ScpUnsignedTransaction.fromJson(
          Map<String, dynamic>.from(unsignedJson));
      modified.minerFees[0] = '999999999999999999999999';
      final d2 = ScpSigHash.computeDigests(modified);

      expect(d1, isNot(d2));
    });
  });

  group('scp sign & verify', () {
    test('local and external signing preserve the reference amounts and reject a second write', () {
      final local = ScpTxData.fromUnsigned(unsignedJson, publicKey: wallet.publicKey);
      final external = ScpTxData.fromJson(jsonDecode(jsonEncode(local.toJson())));
      final signer = ScpTxSigner(wallet, local);
      signer.sign();
      final signatures = [base64.decode(expectedSignatureBase64)];
      external.applySignatures(wallet.publicKey, signatures);
      expect(external.toSign, [expectedDigestHex]);
      expect(external.toBroadcast(), local.toBroadcast());
      expect(external.transaction['siacoinOutputs'], unsignedJson['siacoinOutputs']);
      expect(external.transaction['minerFees'], unsignedJson['minerFees']);
      expect(() => external.applySignatures(wallet.publicKey, signatures), throwsStateError);
      expect(signer.sign, throwsStateError);
      expect(external.toBroadcast(), local.toBroadcast());
    });

    test('signs the digests and verifies with expected signature', () {
      final watch = Stopwatch()..start();
      final digests = ScpSigHash.computeDigests(unsignedTx);

      // Build the mutable transaction map for signing
      final txMap = Map<String, dynamic>.from(unsignedJson);
      final sigEntries = unsignedTx.transactionSignatures
          .map((e) => ScpTransactionSignature(
                parentID: e.parentID,
                publicKeyIndex: e.publicKeyIndex,
                coveredFields: e.coveredFields,
              ))
          .toList();

      final txData = ScpTxData(
        transaction: txMap,
        toSign: digests,
        transactionSignatures: sigEntries,
      );

      final signer = ScpTxSigner(wallet, txData);
      signer.sign();

      expect(signer.verify(), isTrue);
      expect(txData.isSigned, isTrue);

      // Verify exact signature matches JS output
      final txSigs =
          txData.transaction['transactionSignatures'] as List<dynamic>;
      expect(txSigs.first['signature'], expectedSignatureBase64);

      watch.stop();
      print(
          '[scp_test] signs the digests and verifies: ${watch.elapsedMilliseconds} ms');
    });

    test('broadcast format is { data: signedTx }', () {
      final digests = ScpSigHash.computeDigests(unsignedTx);
      final txMap = Map<String, dynamic>.from(unsignedJson);
      final sigEntries = unsignedTx.transactionSignatures
          .map((e) => ScpTransactionSignature(
                parentID: e.parentID,
                publicKeyIndex: e.publicKeyIndex,
                coveredFields: e.coveredFields,
              ))
          .toList();

      final txData = ScpTxData(
        transaction: txMap,
        toSign: digests,
        transactionSignatures: sigEntries,
      );

      ScpTxSigner(wallet, txData).sign();

      final broadcast = txData.toBroadcast();
      expect(broadcast.containsKey('data'), isTrue);

      final data = broadcast['data'] as Map;
      expect(data['siacoinInputs'], isNotEmpty);
      expect(data['transactionSignatures'], isNotEmpty);
      expect(
          data['transactionSignatures'][0]['signature'],
          expectedSignatureBase64);
    });

    test('throws when transactionSignatures count != toSign count', () {
      final digests = ScpSigHash.computeDigests(unsignedTx);
      final txMap = Map<String, dynamic>.from(unsignedJson);
      final sigEntries = unsignedTx.transactionSignatures
          .map((e) => ScpTransactionSignature(
                parentID: e.parentID,
                publicKeyIndex: e.publicKeyIndex,
                coveredFields: e.coveredFields,
              ))
          .toList();

      final txData = ScpTxData(
        transaction: txMap,
        toSign: [...digests, 'deadbeef'], // extra digest
        transactionSignatures: sigEntries,
      );

      expect(() => ScpTxSigner(wallet, txData).sign(), throwsStateError);
    });
  });
}
