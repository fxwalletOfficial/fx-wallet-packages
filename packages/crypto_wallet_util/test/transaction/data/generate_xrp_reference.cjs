// Offline fixture generator only. See test/issue_107_baseline.md for pinned dependencies.
const assert = require('node:assert/strict')
const { createECDH, createHash } = require('node:crypto')
const { writeFileSync } = require('node:fs')
const { join } = require('node:path')
const { encode, encodeForSigning, decode } = require('ripple-binary-codec')
const { deriveKeypair, deriveAddress, sign, verify } = require('ripple-keypairs')
const inputs = require('./xrp.json')

// Public secp256k1 test case from XRPLF/xrpl.js, packages/ripple-keypairs/test/fixtures/api.json.
const example = deriveKeypair('sp5fghtJtpUorTwvof1NpDXAzNwf5')
assert.equal(example.publicKey, '030D58EB48B4420B1F7B9DF55087E0E29FEF0E8468F9A6825B01CA2C361042D435')
assert.equal(deriveAddress(example.publicKey), 'rU6K7V3Po4snVhBBaU29sesqs2qTQJWDw1')

function vectors(name, rawKey) {
  const curve = createECDH('secp256k1')
  curve.setPrivateKey(Buffer.from(rawKey, 'hex'))
  const publicKey = curve.getPublicKey('hex', 'compressed').toUpperCase()
  const address = deriveAddress(publicKey)
  const transactions = []
  for (const [fixture, tags] of [
    ['payment_xrp', [null, 0, 12345, 4294967295]],
    ['payment_token', [null, 0, 12345, 4294967295]],
    ['trust_set', [null]],
  ]) {
    for (const tag of tags) {
      const tx = { ...inputs[fixture], Account: address, SigningPubKey: publicKey }
      delete tx.txSignature
      if (tag !== null) tx.DestinationTag = tag
      const message = encodeForSigning(tx)
      const signature = sign(message, '00' + rawKey)
      assert.equal(sign(message, rawKey), signature)
      assert.ok(verify(message, signature, publicKey))
      const signedBlob = encode({ ...tx, TxnSignature: signature })
      assert.equal(decode(signedBlob).DestinationTag, tag ?? undefined)
      const txHash = createHash('sha512').update('54584E00' + signedBlob, 'hex').digest('hex').slice(0, 64).toUpperCase()
      transactions.push({ fixture, tag, message, signature, signedBlob, txHash })
    }
  }
  return { name, rawKey, publicKey, address, transactions }
}

const reference = [
  vectors('XRPLF secp256k1', example.privateKey.slice(2)),
  vectors('leading zero', '1'.padStart(64, '0')),
]
assert.equal(reference[0].publicKey, example.publicKey)
writeFileSync(join(__dirname, 'xrp_reference.json'), JSON.stringify(reference, null, 2) + '\n')
