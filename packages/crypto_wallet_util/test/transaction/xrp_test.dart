import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:test/test.dart';

import 'package:crypto_wallet_util/src/forked_lib/xrpl_dart/xrpl_dart.dart' show XRPHelper;
import 'package:crypto_wallet_util/src/wallets/xrp.dart';
import 'package:crypto_wallet_util/transaction.dart';

void main() async {
  const String mnemonic =
      'cost leave absorb violin blur crack attack pig rice glide orient employ';
  final xrp = await XrpCoin.fromMnemonic(mnemonic);

  test('XRP converts whole drops exactly, including amounts beyond double precision', () {
    expect(XRPHelper.xrpDecimalToDrop('0.000001'), BigInt.one);
    expect(XRPHelper.xrpDecimalToDrop('1.0000000'), BigInt.from(1000000));
    expect(XRPHelper.xrpDecimalToDrop('9007199254.740993'), BigInt.parse('9007199254740993'));
  });

  test('XRP decimal conversion retains legacy truncation and signed values outside signing', () {
    expect(XRPHelper.xrpDecimalToDrop('0.0000001'), BigInt.zero);
    expect(XRPHelper.xrpDecimalToDrop('1.0000001'), BigInt.from(1000000));
    expect(XRPHelper.xrpDecimalToDrop('-0.000001'), -BigInt.one);
    expect(XRPHelper.xrpDecimalToDrop('-1'), BigInt.from(-1000000));
  });

  group('test xrp signature', () {
    final transactionJson = json.decode(
      File('./test/transaction/data/xrp.json').readAsStringSync(encoding: utf8),
    );
    // Generated independently with ripple-keypairs and ripple-binary-codec, never with the Dart signer.
    final reference = File('test/transaction/data/xrp_reference.json').readAsStringSync();
    final vectors = (jsonDecode(reference) as List).cast<Map<String, dynamic>>();

    test('XRP signing rejects negative and fractional drops without exporting a result', () {
      for (final field in ['Amount', 'Fee']) {
        for (final value in ['-1', '0.5']) {
          final data = XrpTxData.fromJson({...transactionJson['payment_xrp'], field: value});
          expect(() => XrpSigningRequest(data, xrp.publicKey), throwsFormatException, reason: '$field=$value');
          expect(XrpTxSigner(xrp, data).sign, throwsFormatException, reason: '$field=$value');
          expect(data.isSigned, isFalse);
          expect(data.toBroadcast(), isEmpty);
        }
      }
    });

    test('XRP issued amounts must retain their value in both Payment and TrustSet', () {
      for (final (fixture, field) in [('payment_token', 'Amount'), ('trust_set', 'LimitAmount')]) {
        final input = transactionJson[fixture];
        for (final value in ['-1', '10000000000000001', '1.0000000000000001', '1e-82']) {
          final data = XrpTxData.fromJson({...input, field: {...input[field], 'value': value}});
          expect(() => XrpSigningRequest(data, xrp.publicKey), throwsFormatException, reason: '$field=$value');
          expect(data.isSigned, isFalse);
        }
      }
      final trust = transactionJson['trust_set'];
      final clear = XrpTxData.fromJson({...trust, 'LimitAmount': {...trust['LimitAmount'], 'value': '0'}});
      expect(XrpTxSigner(xrp, clear).sign().isSigned, isTrue);
    });
    test('reference covers both key shapes and all transaction cases', () {
      expect(vectors.map((v) => v['rawKey'].startsWith('00')), unorderedEquals([false, true]));
      for (final vector in vectors) {
        expect(vector['rawKey'], hasLength(64));
        final cases = [for (final tx in vector['transactions']) (tx['fixture'], tx['tag'])];
        expect(cases, unorderedEquals([
          for (final fixture in ['payment_xrp', 'payment_token'])
            for (final tag in [null, 0, 12345, 4294967295]) (fixture, tag),
          ('trust_set', null),
        ]));
      }
    });

    for (final vector in vectors) {
      final String rawKey = vector['rawKey'];
      final publicKey = Uint8List.fromList(hex.decode(vector['publicKey']));
      for (final tx in vector['transactions']) {
        final input = Map<String, dynamic>.from(transactionJson[tx['fixture']])
          ..remove('txSignature')
          ..['Account'] = vector['address'];
        if (tx['tag'] != null) input['DestinationTag'] = tx['tag'];
        test("${vector['name']} ${tx['fixture']} tag=${tx['tag']} attaches external DER and blob identically", () {
          for (final fullBlob in [false, true]) {
            final data = XrpTxData.fromJson(input);
            final request = XrpSigningRequest(data, publicKey);
            expect(request.message, tx['message']);
            final signed = fullBlob ? request.applySignedBlob(tx['signedBlob']) : request.applySignature(tx['signature']);
            expect(signed.signature.toUpperCase(), tx['signature']);
            expect(signed.signedBlob, tx['signedBlob']);
            expect(signed.txHash, tx['txHash']);
            expect(signed.isSigned, isTrue);
            expect(() => request.applySignature(tx['signature']), throwsStateError);
            expect(() => request.applySignedBlob(tx['signedBlob']), throwsStateError);
          }
        });
      }

      for (final prefix in ['', '00']) {
        final format = prefix.isEmpty ? 'raw' : 'prefixed';
        group('${vector['name']} $format', () {
          final wallet = XrpCoin.fromPrivateKey('$prefix$rawKey');
          test('matches the reference public key and address', () {
            expect(hex.encode(wallet.publicKey).toUpperCase(), vector['publicKey']);
            expect(wallet.address, vector['address']);
          });

          for (final tx in vector['transactions']) {
            final String fixture = tx['fixture'];
            final int? tag = tx['tag'];
            test('$fixture tag=$tag matches the reference bytes', () {
              final input = Map<String, dynamic>.from(transactionJson[fixture])
                ..remove('txSignature')
                ..['Account'] = vector['address'];
              if (tag != null) input['DestinationTag'] = tag;
              final signer = XrpTxSigner(wallet, XrpTxData.fromJson(input));
              final signed = signer.sign();
              expect(signed.message, tx['message']);
              expect(signed.signature.toUpperCase(), tx['signature']);
              expect(signed.signedBlob, tx['signedBlob']);
              expect(signed.txHash, tx['txHash']);
              expect(signer.verify(), isTrue);
              expect(signer.sign().signedBlob, tx['signedBlob']);
            });
          }
        });
      }
    }

    test('external XRP results must match the original transaction and exact DER length', () {
      final vector = vectors.first;
      final tx = vector['transactions'][0];
      final input = Map<String, dynamic>.from(transactionJson[tx['fixture']])..['Account'] = vector['address'];
      final data = XrpTxData.fromJson(input);
      final request = XrpSigningRequest(data, Uint8List.fromList(hex.decode(vector['publicKey'])));
      final String signature = tx['signature'];
      final other = vector['transactions'][1];
      for (final invalid in [other['signature'], '${signature}00', signature.substring(2)]) {
        expect(() => request.applySignature(invalid), throwsFormatException);
      }
      expect(() => request.applySignedBlob(other['signedBlob']), throwsFormatException);
      final changed = XRPTransaction.fromBlob(tx['signedBlob'])..setSequence(data.sequence + 1);
      expect(() => request.applySignedBlob(changed.toBlob(forSigning: false)), throwsFormatException);
      expect(data.isSigned, isFalse);
      expect(data.signedBlob, isNull);
      expect(data.txHash, isNull);
      final key = data.signingPubKey;
      data.signingPubKey = vectors.last['publicKey'];
      expect(() => request.applySignature(signature), throwsStateError);
      data.signingPubKey = key;
      expect(request.applySignature(signature).signedBlob, tx['signedBlob']);
      expect(() => XrpSigningRequest(data, Uint8List.fromList(hex.decode(vectors.last['publicKey']))), throwsStateError);
      expect(data.signingPubKey, key);
    });

    test('transaction', () async {
      final txJson = transactionJson['payment_xrp'];
      final txResult = txJson['txSignature'];
      final txData = XrpTxData.fromJson(txJson);
      expect(txData.destinationTag, isNull);
      expect(txData.toJson().containsKey('DestinationTag'), isFalse);
      final signer = XrpTxSigner(xrp, txData);
      final XrpTxData tx = signer.sign();
      expect(tx.signedBlob, txResult);
      expect(signer.verify(), isTrue);

      final broadcastData = tx.toBroadcast();
      expect(broadcastData, isNotEmpty);
    });

    test('token transaction', () async {
      final txJson = transactionJson['payment_token'];
      final txResult = txJson['txSignature'];
      final txData = XrpTxData.fromJson(txJson);
      expect(txData.destinationTag, isNull);
      expect(txData.toJson().containsKey('DestinationTag'), isFalse);
      final signer = XrpTxSigner(xrp, txData);
      final XrpTxData tx = signer.sign();
      expect(tx.signedBlob, txResult);
      expect(signer.verify(), isTrue);
    });

    void addDestinationTagTests(String label, String fixtureKey) {
      for (final destinationTag in [12345, 0, 4294967295]) {
        test('$label signs DestinationTag $destinationTag', () async {
          final txJson = Map<String, dynamic>.from(transactionJson[fixtureKey])
            ..['DestinationTag'] = destinationTag;
          final txData = XrpTxData.fromJson(txJson);
          final paymentJson = txData.toJson();

          expect(txData.destinationTag, destinationTag);
          expect(paymentJson, containsPair('DestinationTag', destinationTag));
          expect(
            XrpTxData.fromJson(paymentJson).toJson(),
            containsPair('DestinationTag', destinationTag),
          );

          final signer = XrpTxSigner(xrp, txData);
          final XrpTxData signedTx = signer.sign();
          expect(signer.verify(), isTrue);

          final decodedTx = XRPTransaction.fromBlob(signedTx.signedBlob!);
          expect(
            decodedTx.toXrpl(),
            containsPair('DestinationTag', destinationTag),
          );
        });
      }
    }

    addDestinationTagTests('native XRP payment', 'payment_xrp');
    addDestinationTagTests('token payment', 'payment_token');

    Matcher destinationTagRangeError() => throwsA(
      isA<RangeError>().having(
        (error) => error.toString(),
        'message',
        contains('DestinationTag'),
      ),
    );

    void addOutOfRangeDestinationTagTests(String label, String fixtureKey) {
      for (final destinationTag in [4294967296, -1]) {
        test('$label fromJson rejects DestinationTag $destinationTag', () {
          final txJson = Map<String, dynamic>.from(transactionJson[fixtureKey])
            ..['DestinationTag'] = destinationTag;

          expect(() => XrpTxData.fromJson(txJson), destinationTagRangeError());
        });

        test('$label constructor rejects DestinationTag $destinationTag', () {
          final txJson = transactionJson[fixtureKey];
          final XrpAmountType amount;
          if (txJson['Amount'] is String) {
            amount = XrpAmount(amount: txJson['Amount']);
          } else {
            amount = XrpTokenAmount(
              currency: txJson['Amount']['currency'],
              issuer: txJson['Amount']['issuer'],
              value: txJson['Amount']['value'],
            );
          }

          expect(
            () => XrpTxData(
              account: txJson['Account'],
              transactionType: txJson['TransactionType'],
              destination: txJson['Destination'],
              destinationTag: destinationTag,
              amount: amount,
              flags: txJson['Flags'],
              sequence: txJson['Sequence'],
              fee: txJson['Fee'],
              lastLedgerSequence: txJson['LastLedgerSequence'],
            ),
            destinationTagRangeError(),
          );
        });
      }
    }

    addOutOfRangeDestinationTagTests('native XRP payment', 'payment_xrp');
    addOutOfRangeDestinationTagTests('token payment', 'payment_token');

    test('trust set transaction', () async {
      final txJson = transactionJson['trust_set'];
      final txResult = txJson['txSignature'];
      final txData = XrpTxData.fromJson(txJson);
      final signer = XrpTxSigner(xrp, txData);
      final XrpTxData tx = signer.sign();
      expect(tx.signedBlob, txResult);
      expect(signer.verify(), isTrue);
    });

    test('test XrpTxData class', () {
      final txJson = transactionJson['payment_xrp'];
      final errorAmountType = ErrorAmount();
      ErrorAmount().toJson();
      final XrpTxData errorAmount = XrpTxData(
        account: txJson['Account'],
        transactionType: txJson['TransactionType'],
        sequence: txJson['Sequence'],
        fee: txJson['Fee'],
        lastLedgerSequence: txJson['LastLedgerSequence'],
        destination: txJson['Destination'],
        amount: errorAmountType,
      );
      try {
        errorAmount.toJson();
      } catch (error) {
        expect(error.toString(), contains('unsupported amount format'));
      }
      final XrpTxData errorType = XrpTxData(
        account: txJson['Account'],
        transactionType: 'error_type',
        sequence: txJson['Sequence'],
        fee: txJson['Fee'],
        lastLedgerSequence: txJson['LastLedgerSequence'],
        destination: txJson['Destination'],
        amount: XrpAmount(amount: txJson['Amount']),
      );
      try {
        errorType.toJson();
      } catch (error) {
        expect(error.toString(), contains('unsupported transaction type'));
      }
    });
  });
}

class ErrorAmount extends XrpAmountType {}
