// Offline reference for issue #109. Only the generated JSON is needed by Dart.
const { Psbt, Transaction, payments, script, initEccLib } = require('bitcoinjs-lib');
const ecc = require('tiny-secp256k1');
const assert = require('node:assert/strict');

// Check both historical device replies against the canonical unsigned transaction.
initEccLib(ecc);
for (const row of require('./data.json')) {
  const request = Psbt.fromHex(row.psbt);
  const reply = Psbt.fromHex(row.hd_signature);
  const raw = Transaction.fromHex(row.fl_signature);
  assert(request.data.globalMap.unsignedTx.toBuffer().equals(reply.data.globalMap.unsignedTx.toBuffer()));
  if (row.data.txType === 'TxType.TAPROOT') {
    const scripts = request.data.inputs.map(i => i.witnessUtxo.script);
    const values = request.data.inputs.map(i => i.witnessUtxo.value);
    reply.data.inputs.forEach(({ tapKeySig }, i) => {
      const digest = raw.hashForWitnessV1(i, scripts, values, tapKeySig[64] ?? 0);
      assert(ecc.verifySchnorr(digest, scripts[i].subarray(2), tapKeySig.subarray(0, 64)));
    });
  } else {
    assert(reply.validateSignaturesOfAllInputs((pub, hash, sig) => ecc.verify(hash, pub, sig)));
  }
  assert.equal(reply.finalizeAllInputs().extractTransaction().toHex(), row.fl_signature);
}

// Synthetic signing key, used only for these vectors.
const key = Buffer.alloc(32, 0x29);
const pubkey = Buffer.from(ecc.pointFromScalar(key));
const legacy = payments.p2pkh({ pubkey });
const native = payments.p2wpkh({ pubkey });
const nested = payments.p2sh({ redeem: native });
const recipient = payments.p2pkh({ hash: Buffer.alloc(20, 0x37) });
const vectors = {};

for (const [name, payment] of Object.entries({ legacy, native, nested })) {
  const psbt = new Psbt().setVersion(2).setLocktime(401);
  const parents = [];
  for (const i of [0, 1]) {
    const parent = new Transaction();
    parent.addInput(Buffer.alloc(32, 13 + i), 3);
    parent.addOutput(recipient.output, 9000);
    parent.addOutput(payment.output, 60000 + i);
    parents.push(parent.toHex());
    psbt.addInput({
      hash: parent.getId(), index: 1, sequence: 0xfffffffd - i,
      ...(name === 'legacy'
        ? { nonWitnessUtxo: parent.toBuffer() }
        : { witnessUtxo: parent.outs[1] }),
      ...(name === 'nested' ? { redeemScript: native.output } : {}),
    });
  }
  psbt.addOutput({ address: recipient.address, value: 80001 });
  psbt.addOutput({ address: payment.address, value: 39000 });

  const unsigned = psbt.toHex();
  const digests = [];
  psbt.signAllInputs({
    publicKey: pubkey,
    sign(hash) {
      digests.push(hash.toString('hex'));
      return Buffer.from(ecc.sign(hash, key));
    },
  });
  assert(psbt.validateSignaturesOfAllInputs((pub, hash, sig) => ecc.verify(hash, pub, sig)));
  const response = psbt.toHex();
  const signed = psbt.finalizeAllInputs().extractTransaction().toHex();
  vectors[name] = { address: payment.address, parents, unsigned, digests, response, signed };

  if (name !== 'nested') {
    // Valid signature over the correct second digest, but from a different account.
    const foreign = Psbt.fromHex(response);
    const otherKey = Buffer.alloc(32, 0x31);
    const partial = foreign.data.inputs[1].partialSig[0];
    partial.pubkey = Buffer.from(ecc.pointFromScalar(otherKey));
    const digest = Buffer.from(digests[1], 'hex');
    const signature = Buffer.from(ecc.sign(digest, otherKey));
    assert(ecc.verify(digest, partial.pubkey, signature));
    partial.signature = script.signature.encode(signature, 1);
    assert.throws(() => foreign.validateSignaturesOfAllInputs((pub, hash, sig) => ecc.verify(hash, pub, sig)), /Can not verify/);
    vectors[name].foreignSignature = partial.signature.toString('hex');
  }
}

// Input 1 signs the supplied witness output correctly, but that output disagrees with its parent.
vectors.native.conflicts = {};
for (const change of ['amount', 'owner']) {
  const packet = Psbt.fromHex(vectors.native.response);
  const input = packet.data.inputs[1];
  const signingKey = change === 'owner' ? Buffer.alloc(32, 0x31) : key;
  const publicKey = Buffer.from(ecc.pointFromScalar(signingKey));
  if (change === 'amount') input.witnessUtxo.value++;
  else input.witnessUtxo.script = payments.p2wpkh({ pubkey: publicKey }).output;
  delete input.partialSig;
  packet.signInput(1, { publicKey, sign: hash => Buffer.from(ecc.sign(hash, signingKey)) });
  const verify = (pub, hash, sig) => ecc.verify(hash, pub, sig);
  assert(packet.validateSignaturesOfAllInputs(verify));
  input.nonWitnessUtxo = Buffer.from(vectors.native.parents[1], 'hex');
  const response = packet.toHex();
  const withParent = Psbt.fromHex(response);
  if (change === 'amount') assert.equal(withParent.validateSignaturesOfAllInputs(verify), false);
  else assert.throws(() => withParent.validateSignaturesOfAllInputs(verify), /Can not verify/);
  vectors.native.conflicts[change] = response;
}

// Spending output 0 commits to the exact bytes of the entire parent (excluding witness).
vectors.legacy.parentScripts = {};
for (const [name, output] of Object.entries({
  pushdata1: '6a4c03010203', empty: '', op0: '00', witnessParent: '6a03010203',
  shortPushData4Length: '6a4e', shortPushData4Body: '6a4e030000000102',
})) {
  const parent = new Transaction();
  parent.addInput(Buffer.alloc(32, 0x11), 0);
  if (name === 'witnessParent') {
    parent.setInputScript(0, Buffer.from('4c03010203', 'hex'));
    parent.setWitness(0, [Buffer.from([1])]);
  }
  parent.addOutput(legacy.output, 60000);
  parent.addOutput(Buffer.from(output, 'hex'), 0);
  const psbt = new Psbt().setVersion(2);
  psbt.addInput({ hash: parent.getId(), index: 0, nonWitnessUtxo: parent.toBuffer() });
  psbt.addOutput({ address: recipient.address, value: 59000 });
  const unsigned = psbt.toHex();
  psbt.signAllInputs({ publicKey: pubkey, sign: hash => Buffer.from(ecc.sign(hash, key)) });
  assert(psbt.validateSignaturesOfAllInputs((pub, hash, sig) => ecc.verify(hash, pub, sig)));
  const response = psbt.toHex();
  const signed = psbt.finalizeAllInputs().extractTransaction().toHex();
  vectors.legacy.parentScripts[name] = { unsigned, response, signed };
}

console.log(JSON.stringify(vectors, null, 2));
