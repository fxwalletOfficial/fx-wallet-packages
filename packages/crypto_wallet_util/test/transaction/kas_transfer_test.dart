import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

// Synthetic v0 P2PK vectors. Independent Python hashlib.blake2b (digest_size=32,
// key=b'TransactionSigningHash') over native little-endian SIGHASH_ALL commitments.
// Both inputs spend different outputs of one transaction, in reverse UTXO order.
const kasVectors = [
  (
    chain: 'kaspa', sender: 'kaspa:qpumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqtes4ypce9sf',
    recipient: 'kaspa:qrrqglu5g8kh6mfsg4qxa9wq0nv9cauwfwxw70984wkqnw2uwz0w23n3jj3wt', fee: 203600,
    senderScript: '2079be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798ac',
    recipientScript: '20c6047f9441ed7d6d3045406e95c07cd85c778e4b8cef3ca7abac09b95c709ee5ac',
    txId: '3131313131313131313131313131313131313131313131313131313131313131',
    hashes: [
      'e03f2624c1ee6b9f898d7152234e53c3405c76fc2fc85ba5b4199c0f3b229f22',
      'cddcefb1f96568680f5c8691d1d9165527f00f0edf08fcf5626a8dd0e2839192',
    ],
  ),
  (
    chain: 'karlsen', sender: 'karlsen:qrrqglu5g8kh6mfsg4qxa9wq0nv9cauwfwxw70984wkqnw2uwz0w2myc9uuwq',
    recipient: 'karlsen:qpumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqteslng0hgsz', fee: 1000000,
    senderScript: '20c6047f9441ed7d6d3045406e95c07cd85c778e4b8cef3ca7abac09b95c709ee5ac',
    recipientScript: '2079be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798ac',
    txId: '3232323232323232323232323232323232323232323232323232323232323232',
    hashes: [
      '4aa501619a950960dfb9cc5c175e0a74742846498904198af8f430025751f797',
      '13cfd0831b7adc38af55cf720da665a64dc32cb12b39cfe664167255347db8ca',
    ],
  ),
];

class _DuringKasSign extends KasCoin {
  _DuringKasSign(KasCoin account, this.onSign) : super(setting: account.setting) {
    initFromPrivateKey(account.privateKey);
  }

  final void Function() onSign;

  @override
  String sign(String message) {
    onSign();
    return super.sign(message);
  }
}

void main() {
  for (final v in kasVectors) {
    final utxos = [
      {'address': v.sender, 'txId': v.txId, 'vOut': 0, 'amount': '20000000'},
      {'address': v.sender, 'txId': v.txId, 'vOut': 1, 'amount': 90100000},
    ];
    KasTransfer transfer({List? inputs, String? to, int? fee}) => KasTransfer(
      chain: v.chain, sender: v.sender, recipient: to ?? v.recipient, inputs: inputs ?? utxos,
      amount: BigInt.from(100000000), fee: BigInt.from(fee ?? v.fee),
    );
    KasTxData transaction() => KasTxData(
      version: 0, lockTime: '0', subnetworkId: '00' * 20, allowOrphan: false,
      inputs: [
        for (var i = 0; i < 2; i++)
          Input(previousOutpoint: PreviousOutpoint(transactionId: v.txId, index: 1 - i),
              sequence: '0', sigOpCount: 1, signatureScript: v.hashes[i]),
      ],
      outputs: [
        Output(scriptPublicKey: ScriptPublicKey(version: 0, scriptPublicKey: v.recipientScript), amount: 100000000),
        Output(scriptPublicKey: ScriptPublicKey(version: 0, scriptPublicKey: v.senderScript), amount: 10100000 - v.fee),
      ],
    );

    final owner = KasCoin.fromPrivateKey(
      [...List.filled(31, 0), v.chain == KAS_PREFIX ? 1 : 2], WalletSetting(bip44Path: '', prefix: v.chain),
    );

    test('${v.chain} forTransfer signs the approved hashes and remains verifiable by the old entry point', () {
      final signer = KasTxSigner.forTransfer(owner, transaction(), transfer: transfer());
      expect(signer.checkTxData(), isTrue);
      final signed = signer.sign();
      expect(signed.messages, v.hashes);
      expect(signed.toBroadcast()['transaction']['outputs'], transaction().toJson()['transaction_kaspa']['outputs']);
      expect(signer.verify(), isTrue);
      expect(KasTxSigner(owner, signed, transfer: transfer()).verify(), isTrue);
      expect(KasTxSigner.forTransfer(owner, signer.txData, transfer: transfer(fee: v.fee + 1)).verify(), isFalse);
    });

    test('${v.chain} forTransfer accepts a single output spending the selected inputs minus the fee', () {
      final amount = 110100000 - v.fee;
      final tx = transaction();
      tx.outputs.removeLast();
      tx.outputs.single.amount = amount;
      final context = KasTransfer(
        chain: v.chain, sender: v.sender, recipient: v.recipient, inputs: utxos, amount: BigInt.from(amount), fee: BigInt.from(v.fee),
      );
      final hashes = context.signingHashes(tx);
      for (final (index, input) in tx.inputs.indexed) {
        input.signatureScript = hashes[index];
      }
      final signer = KasTxSigner.forTransfer(owner, tx, transfer: context);
      expect(signer.checkTxData(), isTrue);
      signer.sign();
      expect(signer.verify(), isTrue);
      expect(tx.toBroadcast()['transaction']['outputs'].single['amount'], amount);
    });

    test('${v.chain} forTransfer rejects stale input digests and missing UTXOs before signing', () {
      for (final missingInput in [false, true]) {
        final context = transfer(inputs: missingInput ? utxos.take(1).toList() : utxos);
        final tx = transaction();
        if (!missingInput) tx.inputs.last.signatureScript = '00' * 32;
        final before = tx.toJson();
        final signer = KasTxSigner.forTransfer(owner, tx, transfer: context);
        expect(signer.checkTxData(), isFalse);
        expect(signer.sign, throwsFormatException);
        expect(tx.toJson(), before);
        expect(tx.isSigned, isFalse);
        expect(tx.toBroadcast(), isEmpty);
      }
    });

    test('${v.chain} digest-only preflight rejects malformed input hashes', () {
      final tx = transaction()..inputs.last.signatureScript = '00';
      final signer = KasTxSigner(owner, tx);
      expect(signer.checkTxData(), isFalse);
      expect(signer.sign, throwsFormatException);
      expect(tx.isSigned, isFalse);
    });

    test('${v.chain} checks the sender when verifying digest-only signatures with a transfer', () {
      final context = transfer();
      final other = KasCoin.fromPrivateKey([...List.filled(31, 0), 3], WalletSetting(bip44Path: '', prefix: v.chain));
      expect(other.address, isNot(v.sender));
      expect(KasTxSigner(other, transaction(), transfer: context).sign, throwsFormatException);

      final tx = transaction();
      expect(context.check(tx), v.hashes);
      final signer = KasTxSigner(other, tx)..sign();
      expect(signer.verify(), isTrue);
      expect(KasTxSigner(other, tx, transfer: context).verify(), isFalse);

      final key = [...List.filled(31, 0), v.chain == KAS_PREFIX ? 1 : 2];
      final sender = KasCoin.fromPrivateKey(key, WalletSetting(bip44Path: '', prefix: v.chain));
      final validTx = KasTxSigner(sender, transaction()).sign();
      expect(KasTxSigner(sender, validTx, transfer: context).verify(), isTrue);
    });

    if (v.chain == KLS_PREFIX) {
      test('KLS accepts the sender key with a legacy KAS prefix', () {
        final sender = KasCoin.fromPrivateKey([...List.filled(31, 0), 2], WalletSetting(bip44Path: '', prefix: KAS_PREFIX));
        expect(sender.address, startsWith('$KAS_PREFIX:'));
        final signer = KasTxSigner(sender, transaction(), transfer: transfer())..sign();
        expect(signer.verify(), isTrue);
      });
    }

    for (final withTransfer in [true, false]) {
      test('${v.chain} never commits scripts if outputs change while signing (transfer: $withTransfer)', () {
        final tx = transaction();
        final account = _DuringKasSign(owner, () => tx.outputs.first.amount++);
        final signer = withTransfer ? KasTxSigner.forTransfer(account, tx, transfer: transfer()) : KasTxSigner(account, tx);
        expect(signer.checkTxData(), isTrue);
        expect(signer.sign, throwsStateError);
        expect(tx.inputs.map((input) => input.signatureScript), v.hashes);
        expect(tx.messages, isEmpty);
        expect(tx.isSigned, isFalse);
        expect(signer.verify(), isFalse);
        expect(tx.toBroadcast(), isEmpty);
      });

      test('${v.chain} rejects leftover messages before signing (transfer: $withTransfer)', () {
        final tx = transaction()..messages = [v.hashes.first];
        final signer = KasTxSigner(owner, tx, transfer: withTransfer ? transfer() : null);
        expect(signer.checkTxData(), isFalse);
        expect(signer.sign, throwsStateError);
        expect(tx.messages, [v.hashes.first]);
        expect(tx.inputs.map((input) => input.signatureScript), v.hashes);
      });

      test('${v.chain} rejects an ALPH wallet with the same public key (transfer: $withTransfer)', () {
        final key = [...List.filled(31, 0), v.chain == KAS_PREFIX ? 1 : 2];
        final kas = KasCoin.fromPrivateKey(key, WalletSetting(bip44Path: '', prefix: v.chain));
        final alph = AlphCoin.fromPrivateKey(key);
        expect(kas.address, v.sender);
        expect(alph.publicKey.sublist(1), kas.publicKey.length == 33 ? kas.publicKey.sublist(1) : kas.publicKey);
        final tx = transaction();
        final before = tx.toJson();
        final context = withTransfer ? transfer() : null;
        final wrongSigner = KasTxSigner(alph, tx, transfer: context);
        expect(wrongSigner.checkTxData(), isFalse);
        expect(wrongSigner.sign, throwsArgumentError);
        expect(tx.toJson(), before);
        expect(tx.messages, isEmpty);
        expect(tx.isSigned, isFalse);
        expect(tx.toBroadcast(), isEmpty);

        final signer = KasTxSigner(kas, tx, transfer: context);
        expect(signer.checkTxData(), isTrue);
        signer.sign();
        expect(signer.checkTxData(), isTrue);
        expect(signer.verify(), isTrue);
        expect(wrongSigner.verify(), isFalse);
        expect(tx.toBroadcast(), isNotEmpty);
      });
    }

    test('${v.chain} cannot commit unverified scripts through the public model', () {
      final tx = transaction();
      final hashes = transfer().check(tx);
      final before = tx.toJson();
      final scripts = List.filled(hashes.length, '');
      // Dynamic dispatch exercises the former public API without requiring it at compile time.
      expect(() => (tx as dynamic).setSignatures(hashes, scripts), throwsA(isA<NoSuchMethodError>()));
      expect(tx.toJson(), before);
      expect(tx.messages, isEmpty);
      expect(tx.isSigned, isFalse);
      expect(tx.toBroadcast(), isEmpty);

      for (final input in tx.inputs) {
        input.signatureScript = '';
      }
      tx.messages = hashes;
      tx.isSigned = true;
      expect(tx.toBroadcast(), isEmpty);
    });

    test('${v.chain} independent hashes, signing and strict script verification', () {
      final tx = transaction();
      final context = transfer();
      expect(context.check(tx), v.hashes);
      final wallet = KasCoin.fromPrivateKey([...List.filled(31, 0), v.chain == 'kaspa' ? 1 : 2],
          WalletSetting(bip44Path: '', prefix: v.chain));
      expect(wallet.address, v.sender);
      final signer = KasTxSigner(wallet, tx, transfer: context);
      signer.sign();
      expect(signer.verify(), isTrue);
      expect(signer.sign, throwsStateError);
      final scripts = tx.inputs.map((input) => input.signatureScript).toList();
      List<String> check(List<String> replies) => KasTransfer.verifiedScripts(
        chain: v.chain, sender: v.sender, messages: v.hashes, signatures: replies,
      );
      expect(check([scripts.first.substring(2, 130), scripts.last]), scripts);
      expect(() => check(scripts.reversed.toList()), throwsFormatException);
      expect(() => check([scripts.first]), throwsFormatException);
      expect(() => check([scripts.first, '00']), throwsFormatException);
      final input = tx.inputs.last;
      final script = input.signatureScript;
      for (final invalid in ['', '00${script.substring(2)}', '${script.substring(0, 130)}02', script.substring(2), tx.inputs.first.signatureScript]) {
        input.signatureScript = invalid;
        expect(signer.verify(), isFalse);
      }
      input.signatureScript = script;
      expect(tx.toBroadcast(), isNotEmpty);
      tx.outputs.first.amount++;
      expect(signer.verify(), isFalse);
      expect(tx.toBroadcast(), isEmpty);
    });

    test('${v.chain} rejects mismatched data before signing', () {
      final context = transfer();
      expect(() => transfer(inputs: [utxos.first, utxos.first]), throwsFormatException);
      expect(() => transfer(inputs: [utxos.first]).check(transaction()), throwsFormatException);
      expect(() => transfer(to: v.sender).check(transaction()), throwsFormatException);
      expect(() => transfer(fee: v.fee + 1).check(transaction()), throwsFormatException);
      expect(() => transfer(inputs: [utxos.first, {...utxos.last, 'amount': 90100000.5}]), throwsFormatException);
      expect(() => transfer(inputs: [utxos.first, {...utxos.last, 'address': v.recipient}]), throwsFormatException);
      expect(() => transfer(to: kasVectors.firstWhere((other) => other.chain != v.chain).recipient), throwsFormatException);
      for (final change in <void Function(KasTxData)>[
        (tx) => tx.inputs.last.signatureScript = '00' * 32,
        (tx) => tx.inputs.last.previousOutpoint.index = 1,
        (tx) => tx.inputs.first.sequence = '1',
        (tx) => tx.inputs.first.sigOpCount = 2,
        (tx) => tx.outputs.first.amount--,
        (tx) => tx.outputs.last.scriptPublicKey.scriptPublicKey = v.recipientScript,
        (tx) => tx.outputs.first.scriptPublicKey.version = 1,
      ]) {
        final tx = transaction();
        change(tx);
        expect(() => context.check(tx), throwsFormatException);
        expect(tx.toBroadcast(), isEmpty);
      }
    });
  }
}
