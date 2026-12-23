import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/transaction/sol/v2/crypto/shortvec.dart' as shortvec;
import 'package:crypto_wallet_util/src/transaction/sol/v2/messages/message_address_table_lookup.dart';
import 'package:crypto_wallet_util/transaction.dart';
import 'package:crypto_wallet_util/wallets.dart' show SolCoin;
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
          expect(SolTxSignerV2(payer, data).sign, throwsFormatException);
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
        final signer = SolTxSignerV2(other, SolTxDataV2(restored))..sign();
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
        expect(SolTxSignerV2(_account(3), data).sign, throwsA(isA<Exception>()));
        expect(data.isSigned, isFalse);
        expect(data.signature, isEmpty);
        expect(tx.serialize().asUint8List(), before);
      });

      test('rejects a damaged existing signature before signing', () {
        final tx = build();
        tx.signatures[1][0] = 1;
        final data = SolTxDataV2(tx);
        expect(SolTxSignerV2(payer, data).sign, throwsFormatException);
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

    test('allows the same wallet to be a v0 payer and a legacy co-signer', () {
      final joint = withOtherPayer(coSigner: true);
      final data = build(valid, joint);
      final signer = SolTxSigner(payer, data)..sign();
      expect(data.signature, payer.sign(valid));
      expect(data.initTokenAddressSignature, payer.sign(joint));
      expect(signer.verify(), isTrue);
    });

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

    test('rejects a leftover signature after the initialization message is removed', () {
      final data = build(valid, legacy);
      final signer = SolTxSigner(payer, data)..sign();
      expect(signer.verify(), isTrue);

      data.initTokenAddress = null;
      expect(signer.verify(), isFalse);
      expect(signer.safeVerify(), isFalse);

      data.initTokenAddressSignature = null;
      expect(signer.verify(), isTrue);
    });

    for (final init in [false, true]) {
      final field = init ? 'initTokenAddress' : 'transaction';
      SolTxData invalid() => init ? build(valid, emptyLookup) : build(emptyLookup);

      test('checks the signer position in $field before either signing call', () {
        final unsigned = withOtherPayer(coSigner: false);
        final data = init ? build(valid, unsigned) : build(unsigned, legacy);
        final wallet = _SigningWallet(payer, payer.sign);
        expect(SolTxSigner(wallet, data).sign, throwsFormatException);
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
        expect(SolTxSigner(payer, data).sign, throwsFormatException);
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
