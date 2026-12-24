import 'dart:convert' show base64;
import 'dart:typed_data';

import 'package:bs58check/bs58check.dart' show base58;
import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/transaction/sol/v2/crypto/shortvec.dart' as shortvec;
import 'package:crypto_wallet_util/src/transaction/sol/v2/messages/message_address_table_lookup.dart';
import 'package:crypto_wallet_util/src/transaction/sol/v2/transactions/constants.dart' show packetDataSize;
import 'package:crypto_wallet_util/transaction.dart';
import 'package:crypto_wallet_util/wallets.dart' show AlgoCoin, SolCoin;
import 'package:test/test.dart';

SolCoin _account(int value) => SolCoin.fromPrivateKey(Uint8List.fromList(List.filled(32, value)));
Pubkey _key(SolCoin account) => Pubkey.fromUint8List(account.publicKey);

class _SigningWallet extends SolCoin {
  _SigningWallet(this.account, this.onSign);

  final SolCoin account;
  final String Function(String) onSign;
  int calls = 0;

  @override
  Uint8List get publicKey => account.publicKey;

  @override
  String sign(String message) {
    calls++;
    return onSign(message);
  }
}

void main() {
  final accounts = [_account(1), _account(2)]..sort((a, b) => a.address.toLowerCase().compareTo(b.address.toLowerCase()));
  final payer = accounts.last;
  final other = accounts.first;

  for (final v0 in [false, true]) {
    group(v0 ? 'v0' : 'legacy', () {
      SolanaTransaction build({bool writable = false, String? recentBlockhash}) {
        final create = v0 ? SolanaTransaction.v0 : SolanaTransaction.legacy;
        return create(
          payer: _key(payer),
          recentBlockhash: recentBlockhash ?? Pubkey.zero().toBase58(),
          instructions: [
            TransactionInstruction(
              keys: [AccountMeta(_key(other), isSigner: true, isWritable: writable)],
              programId: Pubkey.zero(),
              data: Uint8List.fromList([1, 2, 3]),
            ),
          ],
        );
      }

      test('rejects a non-SOL wallet with the same key without mutating signature slots', () {
        final algo = AlgoCoin.fromPrivateKey(payer.privateKey);
        expect(algo.publicKey, payer.publicKey);
        final tx = build();
        final data = SolTxDataV2(tx);
        final wrong = SolTxSignerV2(algo, data);
        final original = tx.serialize().asUint8List();
        expect(wrong.checkTxData(), isFalse);
        expect(wrong.sign, throwsArgumentError);
        expect(tx.serialize().asUint8List(), original);
        expect(data.isSigned, isFalse);
        final signer = SolTxSignerV2(payer, data)..sign();
        expect(signer.verify(), isTrue);
        expect(wrong.verify(), isFalse);
      });

      test('keeps payer first when another writable signer sorts before it', () {
        final message = build(writable: true).message;
        expect(message.accountKeys.take(2), [_key(payer), _key(other)]);
        expect(message.instructions.single.accounts, [1]);
      });

      for (final length in [0, 31, 33]) {
        test('rejects a $length-byte recentBlockhash before signing', () {
          // Each leading Base58 '1' represents one zero byte.
          final tx = build(recentBlockhash: '1' * length);
          final data = SolTxDataV2(tx);
          expect(tx.serialize, throwsFormatException);
          final signer = SolTxSignerV2(payer, data);
          expect(signer.checkTxData(), isFalse);
          expect(signer.sign, throwsFormatException);
          expect(data.isSigned, isFalse);
          expect(data.signature, isEmpty);
          expect(tx.signatures, [Uint8List(64), Uint8List(64)]);
        });
      }

      test('preserves a 32-byte recentBlockhash and instruction accounts after signing', () {
        const hash = 'EETubP5AKHgjPAhzPAFcb8BAY1hMH639CWCFTqi3hq1k';
        final tx = build(recentBlockhash: hash);
        final signer = SolTxSignerV2(payer, SolTxDataV2(tx))..sign();
        final restored = SolanaTransaction.deserialize(tx.serialize().asUint8List());
        expect(restored.blockhash, hash);
        expect(restored.message.instructions.single.accounts, [1]);
        expect(restored.checkedMessage(), hex.decode(signer.txData.message));
      });

      test('co-signer preserves the payer signature and verifies only its own position', () {
        final tx = build();
        final message = hex.encode(tx.serializeMessage().asUint8List());
        final paid = hex.decode(payer.sign(message));
        tx.addSignature(_key(payer), Uint8List.fromList(paid));
        final restored = SolanaTransaction.deserialize(tx.serialize().asUint8List());
        final signer = SolTxSignerV2(other, SolTxDataV2(restored));
        expect(signer.checkTxData(), isTrue);
        expect(restored.signatures, [paid, Uint8List(64)]);
        signer.sign();
        expect(restored.signatures.first, paid);
        expect(restored.signatures[1], hex.decode(other.sign(message)));
        expect(signer.verify(), isTrue);
        restored.signatures[1][0] ^= 1;
        expect(signer.verify(), isFalse);
      });

      test('normalizes signature hex casing without changing the signed bytes', () {
        final message = hex.encode(build().checkedMessage());
        final expected = other.sign(message);
        final mixed = expected.substring(0, 64).toUpperCase() + expected.substring(64);
        for (final reply in [expected, expected.toUpperCase(), mixed, '0x$expected', '0x${expected.toUpperCase()}', '0x$mixed']) {
          final tx = build();
          final wallet = _SigningWallet(other, (_) => reply);
          final signer = SolTxSignerV2(wallet, SolTxDataV2(tx))..sign();
          expect(tx.signatures[1], hex.decode(expected));
          expect(signer.verify(), isTrue);
          expect(signer.txData.signature, expected);
        }
      });

      test('rejects invalid 0x-prefixed signatures without changing state', () {
        final message = hex.encode(build().checkedMessage());
        final expected = other.sign(message);
        for (final reply in ['0x0x$expected', '0x${expected.substring(1)}', '0x${expected}00', '0x${payer.sign(message)}']) {
          final tx = build();
          final data = SolTxDataV2(tx);
          final wallet = _SigningWallet(other, (_) => reply);
          expect(SolTxSignerV2(wallet, data).sign, throwsFormatException);
          expect(data.isSigned, isFalse);
          expect(data.signature, isEmpty);
          expect(tx.signatures, [Uint8List(64), Uint8List(64)]);
        }
      });

      test('rejects unknown signer without changing state', () {
        final tx = build();
        final data = SolTxDataV2(tx);
        final before = tx.serialize().asUint8List();
        final signer = SolTxSignerV2(_account(3), data);
        expect(signer.checkTxData(), isFalse);
        expect(signer.sign, throwsA(isA<Exception>()));
        expect(data.isSigned, isFalse);
        expect(data.signature, isEmpty);
        expect(tx.serialize().asUint8List(), before);
      });

      test('rejects a damaged existing signature before signing', () {
        final tx = build();
        tx.signatures[1][0] = 1;
        final data = SolTxDataV2(tx);
        final signer = SolTxSignerV2(payer, data);
        expect(signer.checkTxData(), isFalse);
        expect(signer.sign, throwsFormatException);
        expect(data.isSigned, isFalse);
        expect(tx.signatures.first, Uint8List(64));
      });

      test('verify binds the actual message, slot and exact signature length', () {
        final tx = build();
        final signer = SolTxSignerV2(payer, SolTxDataV2(tx))..sign();
        expect(signer.verify(), isTrue);
        final signature = signer.txData.signature;
        signer.txData.signature = '${signature}00';
        expect(signer.verify(), isFalse);
        signer.txData.signature = signature;
        tx.signatures[0][0] ^= 1;
        expect(signer.verify(), isFalse);
        tx.signatures[0][0] ^= 1;
        tx.message.accountKeys[1] = _key(_account(4));
        expect(signer.verify(), isFalse);
      });

      List<int> messageWithData(List<int> data) => [
        if (v0) 0x80,
        1, 0, 1, 2, ...payer.publicKey, ...Uint8List(32), // Payer and program.
        ...Uint8List(32), // Recent blockhash.
        1, 1, 0, data.length, ...data, // One instruction without accounts.
        if (v0) 0, // No address lookups.
      ];

      for (final byte in [-1, 256]) {
        test('Message.fromList rejects instruction byte $byte before truncation', () {
          expect(() => Message.fromList(messageWithData([byte])), throwsFormatException);
        });

        test('SolanaTransaction.deserialize rejects instruction byte $byte before truncation', () {
          final bytes = [1, ...Uint8List(64)].followedBy(messageWithData([byte]));
          expect(() => SolanaTransaction.deserialize(bytes), throwsFormatException);
        });
      }

      test('preserves boundary bytes when decoding a message or a complete transaction', () {
        final message = messageWithData([0, 255]);
        expect(Message.fromList(message).serialize().asUint8List(), message);
        final tx = SolanaTransaction.deserialize([1, ...Uint8List(64), ...message]);
        final data = SolTxDataV2(tx);
        final signer = SolTxSignerV2(payer, data)..sign();
        expect(hex.decode(data.message), message);
        expect(signer.verify(), isTrue);
      });

      test('rejects zero signature count, trailing data and invalid header', () {
        final tx = build();
        final bytes = tx.serialize().asUint8List();
        final message = tx.serializeMessage().asUint8List();
        expect(() => SolanaTransaction.deserialize([0, ...message]), throwsFormatException);
        expect(() => SolanaTransaction.deserialize([...bytes, 0]), throwsFormatException);
        message[v0 ? 2 : 1] = 2; // All signers read-only, including the payer.
        expect(() => Message.fromList(message), throwsFormatException);
      });
    });
  }

  test('v0 wire uses only static signers even with loaded addresses and empty instruction data', () {
    final bytes = [
      0x80, 1, 0, 1, 2,
      ...payer.publicKey, ...Uint8List(32),
      ...List.filled(32, 7),
      1, 1, 2, 0, 2, 0, // One instruction with an account from the lookup table.
      1, ...other.publicKey, 1, 7, 0, // One writable lookup, no readonly lookups.
    ];
    final tx = SolanaTransaction.deserialize([1, ...Uint8List(64), ...bytes]);
    expect(tx.checkedMessage(), bytes);
    expect(tx.message.numAccountKeysFromLookups, 1);
    expect(() => tx.signerIndex(_key(other)), throwsFormatException);
    final signer = SolTxSignerV2(payer, SolTxDataV2(tx))..sign();
    expect(signer.verify(), isTrue);
  });

  test('rejects invalid external signatures without replacing a valid slot', () {
    final tx = SolanaTransaction.legacy(payer: _key(payer), recentBlockhash: Pubkey.zero().toBase58(), instructions: []);
    final message = hex.encode(tx.checkedMessage());
    final correct = Uint8List.fromList(hex.decode(payer.sign(message)));
    final wrong = Uint8List.fromList(hex.decode(other.sign(message)));
    tx.addSignature(_key(payer), correct);
    expect(() => tx.addSignature(_key(payer), wrong), throwsFormatException);
    expect(() => tx.addSignature(_key(payer), Uint8List(64)), throwsFormatException);
    expect(tx.signature, correct);
    correct[0] ^= 1;
    expect(tx.checkedMessage(), hex.decode(message));
  });

  test('a mismatched second keypair cannot leave a partially signed transaction', () {
    final first = Keypair.generateSync();
    final second = Keypair.generateSync();
    final wrong = Keypair(Ed25519Keypair(pubkey: second.pubkey.toBytes(), seckey: first.seckey));
    final tx = SolanaTransaction.v0(
      payer: first.pubkey,
      instructions: [
        TransactionInstruction(keys: [AccountMeta.signerAndWritable(second.pubkey)], programId: Pubkey.zero(), data: Uint8List(0)),
      ],
      recentBlockhash: Pubkey.zero().toBase58(),
    );
    expect(() => tx.sign([first, wrong]), throwsFormatException);
    expect(tx.signatures, [Uint8List(64), Uint8List(64)]);
    tx.sign([second, first]);
    expect(tx.checkedMessage(), tx.serializeMessage().asUint8List());
  });

  test('rejects unsupported versions instead of interpreting them as v0', () {
    final msg = Message.v0(payer: _key(payer), recentBlockhash: Pubkey.zero().toBase58(), instructions: []);
    final bytes = msg.serialize().asUint8List()..[0] = 0x81;
    expect(() => Message.fromList(bytes), throwsFormatException);
  });

  group('SolTxSigner', () {
    final message = [
      0x80, 1, 0, 1, 2,
      ...payer.publicKey, ...Uint8List(32), ...Uint8List(32),
      1, 1, 1, 0, 0, // One instruction using only static accounts.
    ];
    final valid = hex.encode([...message, 0]);
    final emptyLookup = hex.encode([...message, 1, ...other.publicKey, 0, 0]);

    SolTxData build(String transaction, [String? initTokenAddress]) => SolTxData(
      transaction: transaction,
      initTokenAddress: initTokenAddress,
      blockhash: Pubkey.zero().toBase58(),
      lastValidBlockHeight: '1',
      fee: 0,
    );

    final legacy = hex.encode(message.skip(1).toList());
    String withOtherPayer({required bool coSigner}) => hex.encode([
      coSigner ? 2 : 1, 0, 1, 3,
      ...other.publicKey, ...payer.publicKey, ...Uint8List(32), ...Uint8List(32),
      1, 2, 2, 0, 1, 0,
    ]);

    test('rejects a non-SOL wallet with the same key before signing either message', () {
      final algo = AlgoCoin.fromPrivateKey(payer.privateKey);
      expect(algo.publicKey, payer.publicKey);
      final data = build(valid, legacy);
      final wrong = SolTxSigner(algo, data);
      expect(wrong.checkTxData(), isFalse);
      expect(wrong.sign, throwsArgumentError);
      expect(data.isSigned, isFalse);
      expect(data.signature, isEmpty);
      expect(data.initTokenAddressSignature, isNull);
      final signer = SolTxSigner(payer, data)..sign();
      expect(signer.verify(), isTrue);
      expect(wrong.verify(), isFalse);
    });

    test('allows the same wallet to be a v0 payer and a legacy co-signer', () {
      final joint = withOtherPayer(coSigner: true);
      final data = build(valid, joint);
      final wallet = _SigningWallet(payer, payer.sign);
      final signer = SolTxSigner(wallet, data);
      expect(signer.checkTxData(), isTrue);
      expect(wallet.calls, 0);
      signer.sign();
      expect(data.signature, payer.sign(valid));
      expect(data.initTokenAddressSignature, payer.sign(joint));
      expect(signer.verify(), isTrue);
    });

    test('checks the outer blockhash against each message before asking for either signature', () {
      final otherMessage = Message.legacy(payer: _key(payer), instructions: [], recentBlockhash: other.address);
      final different = hex.encode(otherMessage.serialize().asUint8List());
      for (final data in [
        build(valid)..blockhash = other.address,
        build(different, legacy),
        build(valid, different),
      ]) {
        final wallet = _SigningWallet(payer, payer.sign);
        final signer = SolTxSigner(wallet, data);
        expect(signer.checkTxData(), isFalse);
        expect(signer.sign, throwsFormatException);
        expect(wallet.calls, 0);
        expect(data.isSigned, isFalse);
        expect(data.toBroadcast(), isEmpty);
      }
    });

    final changes = <String, void Function(SolTxData)>{
      'blockhash': (data) => data.blockhash = other.address,
      'lastValidBlockHeight': (data) => data.lastValidBlockHeight = '2',
      'fee': (data) => data.fee = 0.000005,
    };
    for (final change in changes.entries) {
      test('rejects a change to ${change.key} during signing without committing either signature', () {
        final data = build(valid, legacy);
        final wallet = _SigningWallet(payer, (input) {
          if (input == legacy) change.value(data);
          return payer.sign(input);
        });
        expect(SolTxSigner(wallet, data).sign, throwsStateError);
        expect(data.signature, isEmpty);
        expect(data.initTokenAddressSignature, isNull);
        expect(data.isSigned, isFalse);
        expect(data.toBroadcast(), isEmpty);
      });

      test('binds exported ${change.key} to the original request with and without initialization', () {
        for (final init in [null, legacy]) {
          final data = build(valid, init);
          final signer = SolTxSigner(payer, data)..sign();
          expect(signer.verify(), isTrue);
          final payload = data.toBroadcast();
          expect(payload['messageToSign']['blockhash'], Pubkey.zero().toBase58());
          expect(payload['messageToSign']['lastValidBlockHeight'], '1');
          expect(payload['fee'], 0);
          change.value(data);
          expect(signer.verify(), isFalse);
          expect(data.toBroadcast(), isEmpty);
        }
      });
    }

    test('rejects a wallet absent from the message', () {
      final data = build(valid);
      final signer = SolTxSigner(other, data);
      expect(signer.sign, throwsFormatException);
      expect(data.isSigned, isFalse);
      data.signature = other.sign(valid);
      data.isSigned = true;
      expect(signer.verify(), isFalse);
    });

    test('leaves both signatures unchanged when the second signing call fails', () {
      final wallet = _SigningWallet(payer, (input) {
        if (input == legacy) throw StateError('Signing cancelled');
        return payer.sign(input);
      });
      final data = build(valid, legacy);
      expect(SolTxSigner(wallet, data).sign, throwsStateError);
      expect(wallet.calls, 2);
      expect(data.signature, isEmpty);
      expect(data.initTokenAddressSignature, isNull);
      expect(data.isSigned, isFalse);
    });

    test('rejects a missing initialization signature without throwing', () {
      final data = build(valid, legacy);
      final signer = SolTxSigner(payer, data)..sign();
      data.initTokenAddressSignature = null;
      expect(signer.verify(), isFalse);
    });

    test('keeps the initialization message and its signature bound to the signed transfer', () {
      final data = build(valid, legacy);
      final signer = SolTxSigner(payer, data)..sign();
      expect(signer.verify(), isTrue);
      expect(data.toBroadcast()['messageToSign']['initTokenAddress'], payer.sign(legacy));

      data.initTokenAddress = null;
      expect(signer.verify(), isFalse);
      expect(signer.safeVerify(), isFalse);

      data.initTokenAddressSignature = null;
      expect(signer.verify(), isFalse);
      expect(data.toBroadcast(), isEmpty);

      // A different valid pair must not replace the one originally approved.
      data.initTokenAddress = valid;
      data.initTokenAddressSignature = payer.sign(valid);
      expect(signer.verify(), isFalse);
      expect(data.toBroadcast(), isEmpty);
    });

    test('exports only the signed pair and supports signing a new transfer without initialization', () {
      final data = build(valid);
      final signer = SolTxSigner(payer, data);
      expect(data.toBroadcast(), isEmpty);
      data.signature = payer.sign(valid);
      data.isSigned = true;
      expect(signer.verify(), isFalse);
      expect(data.toBroadcast(), isEmpty);

      signer.sign();
      expect(SolTxSigner(payer, data).verify(), isTrue);
      expect(data.toBroadcast()['messageToSign']['transaction'], payer.sign(valid));
      expect(data.toBroadcast()['messageToSign']['initTokenAddress'], isNull);
      data.transaction = legacy;
      data.signature = payer.sign(legacy);
      expect(signer.verify(), isFalse);
      expect(data.toBroadcast(), isEmpty);

      signer.sign();
      expect(signer.verify(), isTrue);
      expect(data.toBroadcast()['messageToSign']['transaction'], payer.sign(legacy));
      data.signature = other.sign(legacy);
      expect(data.toBroadcast(), isEmpty);
    });

    test('does not commit signatures if the original message pair changes during signing', () {
      final data = build(valid, legacy);
      final wallet = _SigningWallet(payer, (message) {
        if (message == legacy) data.initTokenAddress = null;
        return payer.sign(message);
      });
      expect(SolTxSigner(wallet, data).sign, throwsStateError);
      expect(data.isSigned, isFalse);
      expect(data.signature, isEmpty);
      expect(data.initTokenAddressSignature, isNull);
      expect(data.toBroadcast(), isEmpty);
    });

    for (final init in [false, true]) {
      final field = init ? 'initTokenAddress' : 'transaction';
      SolTxData invalid() => init ? build(valid, emptyLookup) : build(emptyLookup);

      for (final v0 in [false, true]) {
        test('rejects an oversized ${v0 ? 'v0' : 'legacy'} $field before either signing call', () {
          // Replace the empty data length with a payload that leaves no room for instruction metadata.
          final oversized = hex.encode([
            ...message.sublist(v0 ? 0 : 1, message.length - 1),
            ...shortvec.encodeLength(packetDataSize), ...Uint8List(packetDataSize),
            if (v0) 0, // No address table lookups.
          ]);
          final data = init ? build(valid, oversized) : build(oversized, legacy);
          final wallet = _SigningWallet(payer, payer.sign);
          final signer = SolTxSigner(wallet, data);
          expect(signer.checkTxData(), isFalse);
          expect(signer.sign, throwsRangeError);
          expect(wallet.calls, 0);
          expect(data.isSigned, isFalse);
          expect(data.signature, isEmpty);
          expect(data.initTokenAddressSignature, isNull);
          expect(data.toBroadcast(), isEmpty);
        });
      }

      test('checks the signer position in $field before either signing call', () {
        final unsigned = withOtherPayer(coSigner: false);
        final data = init ? build(valid, unsigned) : build(unsigned, legacy);
        final wallet = _SigningWallet(payer, payer.sign);
        final signer = SolTxSigner(wallet, data);
        expect(signer.checkTxData(), isFalse);
        expect(signer.sign, throwsFormatException);
        expect(wallet.calls, 0);
        data.signature = payer.sign(data.transaction);
        data.initTokenAddressSignature = payer.sign(data.initTokenAddress!);
        data.isSigned = true;
        expect(SolTxSigner(payer, data).verify(), isFalse);
      });

      test('rejects malformed or mismatched $field replies without partial writes', () {
        final input = init ? legacy : valid;
        final signature = payer.sign(input);
        for (final bad in ['${signature}00', signature.substring(2), other.sign(input), 'zz' * 64]) {
          final wallet = _SigningWallet(payer, (value) => value == input ? bad : payer.sign(value));
          final data = build(valid, legacy);
          expect(SolTxSigner(wallet, data).sign, throwsFormatException);
          expect(wallet.calls, init ? 2 : 1);
          expect(data.signature, isEmpty);
          expect(data.initTokenAddressSignature, isNull);
          expect(data.isSigned, isFalse);
        }
      });

      test('returns false for invalid $field signatures without throwing', () {
        final data = build(valid, legacy);
        final signer = SolTxSigner(payer, data)..sign();
        final signature = init ? data.initTokenAddressSignature! : data.signature;
        for (final bad in ['${signature}00', signature.substring(2), signature.substring(1), 'zz' * 64]) {
          if (init) {
            data.initTokenAddressSignature = bad;
          } else {
            data.signature = bad;
          }
          expect(signer.verify(), isFalse);
        }
      });

      test('rejects an empty v0 lookup in $field before writing either signature', () {
        final data = invalid();
        final signer = SolTxSigner(payer, data);
        expect(signer.checkTxData(), isFalse);
        expect(signer.sign, throwsFormatException);
        expect(data.isSigned, isFalse);
        expect(data.signature, isEmpty);
        expect(data.initTokenAddressSignature, isNull);
      });

      test('rejects an empty v0 lookup in $field even with matching signatures', () {
        final data = invalid();
        data.signature = payer.sign(data.transaction);
        if (init) data.initTokenAddressSignature = payer.sign(data.initTokenAddress!);
        data.isSigned = true;
        expect(SolTxSigner(payer, data).verify(), isFalse);
      });
    }

    test('preserves the original bytes for valid v0 messages with and without lookups', () {
      final init = hex.encode([...message, 1, ...other.publicKey, 0, 1, 0]);
      final data = build(valid, init);
      final signer = SolTxSigner(payer, data)..sign();
      expect(data.signature, payer.sign(valid));
      expect(data.initTokenAddressSignature, payer.sign(init));
      expect(signer.verify(), isTrue);
    });
  });

  group('SOL public key encoding', () {
    for (final value in [-BigInt.one, BigInt.one << 256]) {
      test('rejects out-of-range public key $value before serialization or signing', () {
        final invalid = Pubkey(value);
        final tx = SolanaTransaction.legacy(
          payer: _key(payer),
          recentBlockhash: Pubkey.zero().toBase58(),
          instructions: [TransactionInstruction(keys: [], programId: invalid, data: Uint8List(0))],
        );
        final wallet = _SigningWallet(payer, payer.sign);
        final data = SolTxDataV2(tx);
        expect(invalid.toBytes, throwsFormatException);
        expect(tx.serialize, throwsFormatException);
        expect(SolTxSignerV2(wallet, data).sign, throwsFormatException);
        expect(wallet.calls, 0);
        expect(data.isSigned, isFalse);
        expect(tx.signatures.single, Uint8List(64));
      });
    }

    test('Pubkey.fromUint8List rejects out-of-range integers in a full-width key', () {
      for (final byte in [-1, 256]) {
        expect(() => Pubkey.fromUint8List([...Uint8List(31), byte]), throwsFormatException);
      }
    });

    test('preserves the full unsigned 32-byte range', () {
      expect(Pubkey(BigInt.zero).toBytes(), Uint8List(32));
      final max = Pubkey((BigInt.one << 256) - BigInt.one);
      expect(max.toBytes(), List.filled(32, 255));
      expect(Pubkey.fromJson(max.toBase58()), max);
    });

    test('requires exactly 32 decoded bytes for Base64 public keys', () {
      for (final length in [0, 31, 33]) {
        final encoded = base64.encode(Uint8List(length));
        expect(() => Pubkey.fromBase64(encoded), throwsFormatException);
        expect(() => Pubkey.tryFromBase64(encoded), throwsFormatException);
      }
      expect(Pubkey.tryFromBase64(null), isNull);
      for (final bytes in [Uint8List(32), payer.publicKey]) {
        final encoded = base64.encode(bytes);
        expect(Pubkey.fromBase64(encoded).toBytes(), bytes);
        expect(Pubkey.tryFromBase64(encoded), Pubkey.fromUint8List(bytes));
      }
    });

    test('checks the encoded size of every public key in a transaction request', () {
      SolTxDataV2 parse({String? feePayer, String? program, String? account}) => SolTxDataV2.fromJson({
        'feePayer': feePayer ?? payer.address,
        'recentBlockhash': Pubkey.zero().toBase58(),
        'instructions': [
          {
            'programId': program ?? Pubkey.zero().toBase58(),
            'keys': [
              {'pubkey': account ?? other.address, 'isSigner': false, 'isWritable': true},
            ],
            'data': [1],
          },
        ],
      });

      for (final length in [0, 31, 33]) {
        final key = '1' * length;
        expect(() => parse(feePayer: key), throwsFormatException);
        expect(() => parse(program: key), throwsFormatException);
        expect(() => parse(account: key), throwsFormatException);
      }
      final data = parse();
      final signer = SolTxSignerV2(payer, data)..sign();
      expect(signer.verify(), isTrue);
    });
  });

  group('SOL V2 instruction data', () {
    SolTxDataV2 parse(Object? data) => SolTxDataV2.fromJson({
      'feePayer': payer.address,
      'recentBlockhash': Pubkey.zero().toBase58(),
      'instructions': [
        {'programId': Pubkey.zero().toBase58(), 'keys': [], 'data': []},
        {'programId': Pubkey.zero().toBase58(), 'keys': [], 'data': data},
      ],
    });

    test('preserves empty data and exact byte values in the signed message', () {
      final data = parse([0, '1', 2.0, '255', 255]);
      final signer = SolTxSignerV2(payer, data)..sign();
      final instructions = Message.fromList(hex.decode(data.message)).instructions;
      expect(instructions.first.data, isEmpty);
      expect(base58.decode(instructions.last.data), [0, 1, 2, 255, 255]);
      expect(signer.verify(), isTrue);
    });

    for (final value in [-1, 256, 1.9, double.nan, double.infinity, null, false, '-1', '256', '1.9', 'invalid']) {
      test('rejects invalid instruction byte $value of type ${value.runtimeType} during parsing', () {
        expect(() => parse([0, value, 255]), throwsFormatException);
      });
    }

    test('requires a byte list for every instruction', () {
      expect(() => parse(null), throwsFormatException);
      expect(() => parse('1'), throwsFormatException);
    });
  });

  group('SOL instruction bounds', () {
    Message build(int program, int account, {List<int> writable = const [], List<int> readonly = const []}) {
      return Message(
        version: 0,
        header: const MessageHeader(numRequiredSignatures: 1, numReadonlySignedAccounts: 0, numReadonlyUnsignedAccounts: 1),
        accountKeys: [_key(payer), Pubkey.zero()],
        recentBlockhash: Pubkey.zero().toBase58(),
        instructions: [MessageInstruction(programIdIndex: program, accounts: [account], data: '')],
        addressTableLookups: [
          if (writable.isNotEmpty || readonly.isNotEmpty)
            MessageAddressTableLookup(accountKey: _key(other), writableIndexes: writable, readonlyIndexes: readonly),
        ],
      );
    }

    test('rejects invalid in-memory indexes before byte conversion or signing', () {
      for (final message in [
        build(-1, 0), build(258, 0), build(0, 0), build(2, 0, writable: [3]),
        build(1, -1), build(1, 257), build(1, 3, readonly: [1]),
        build(1, 0, writable: [-1]), build(1, 0, readonly: [256]),
      ]) {
        final tx = SolanaTransaction(message: message);
        expect(tx.checkedMessage, throwsFormatException);
        expect(tx.signature, Uint8List(64));
      }
    });

    test('rejects a v0 wire message with an empty lookup entry', () {
      final bytes = [
        0x80, 1, 0, 1, 2,
        ...payer.publicKey, ...Uint8List(32),
        ...List.filled(32, 7),
        1, 1, 1, 0, 0, // One instruction using only static accounts.
        1, ...other.publicKey, 0, 0, // One table with no writable or readonly indexes.
      ];
      expect(() => Message.fromList(bytes), throwsFormatException);
      expect(() => SolanaTransaction.deserialize([1, ...Uint8List(64), ...bytes]), throwsFormatException);
    });

    test('rejects any empty v0 lookup entry before writing a signature', () {
      final empty = MessageAddressTableLookup(accountKey: _key(_account(3)), writableIndexes: [], readonlyIndexes: []);
      for (final message in [build(1, 0), build(1, 2, writable: [7])]) {
        message.addressTableLookups.add(empty);
        final tx = SolanaTransaction(message: message);
        final data = SolTxDataV2(tx);
        expect(SolTxSignerV2(payer, data).sign, throwsFormatException);
        expect(data.isSigned, isFalse);
        expect(data.signature, isEmpty);
        expect(tx.signature, Uint8List(64));
      }
    });

    test('signs v0 messages with no lookups, writable-only or readonly-only lookups', () {
      for (final message in [build(1, 0), build(1, 2, writable: [0]), build(1, 2, readonly: [0])]) {
        final bytes = message.serialize().asUint8List();
        final tx = SolanaTransaction(message: Message.fromList(bytes));
        final signer = SolTxSignerV2(payer, SolTxDataV2(tx))..sign();
        expect(signer.verify(), isTrue);
        expect(tx.checkedMessage(), bytes);
      }
    });

    test('limits programs to static keys and instruction accounts to declared v0 lookups', () {
      final bytes = build(1, 3, writable: [255], readonly: [0]).serialize().asUint8List();
      expect(Message.fromList(bytes).instructions.single.accounts, [3]);
      // v0 prefix, header, key count, two keys, blockhash and instruction count.
      const programOffset = 1 + 3 + 1 + 64 + 32 + 1;
      expect(() => Message.fromList([...bytes]..[programOffset] = 2), throwsFormatException);
      expect(() => Message.fromList([...bytes]..[programOffset + 2] = 4), throwsFormatException);
    });
  });

  test('accepts only canonical compact-u16 lengths', () {
    for (final bad in <List<int>>[[], [128], [128, 0], [255, 255, 4], [128, 128, 128, 0]]) {
      expect(() => shortvec.decodeLength(BufferReader.fromList(bad)), throwsFormatException);
    }
    final reader = BufferReader.fromList([255, 255, 3, 99]);
    expect(shortvec.decodeLength(reader), 65535);
    expect(reader.getUint8(), 99);
    expect(() => shortvec.encodeLength(65536), throwsRangeError);
    expect(() => shortvec.encodeLength(-1), throwsRangeError);
  });
}
