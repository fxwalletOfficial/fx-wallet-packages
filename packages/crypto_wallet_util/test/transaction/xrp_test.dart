import 'dart:convert';
import 'dart:io';

import 'package:convert/convert.dart' show hex;
import 'package:test/test.dart';

import 'package:crypto_wallet_util/src/wallets/xrp.dart';
import 'package:crypto_wallet_util/transaction.dart';

void main() async {
  const String mnemonic =
      'cost leave absorb violin blur crack attack pig rice glide orient employ';
  final xrp = await XrpCoin.fromMnemonic(mnemonic);

  group('test xrp signature', () {
    final transactionJson = json.decode(
      File('./test/transaction/data/xrp.json').readAsStringSync(encoding: utf8),
    );
    // Generated independently with ripple-keypairs and ripple-binary-codec, never with the Dart signer.
    final reference = File('test/transaction/data/xrp_reference.json').readAsStringSync();
    final vectors = (jsonDecode(reference) as List).cast<Map<String, dynamic>>();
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
            });
          }
        });
      }
    }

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
