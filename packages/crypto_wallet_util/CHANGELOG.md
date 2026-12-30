# Changelog

## [Unreleased]
### Added

- Nano (XNO) chain configuration (`NANOChain`) with address validation in
  `AddressUtils.checkNanoAddress`: `nano_` addresses and the legacy `xrb_`
  prefix, the Nano base32 alphabet and the 5-byte BLAKE2b public-key checksum.
- Nano (XNO) wallet (`NanoCoin`, `Wallet.NANO`): BIP39 + SLIP-10 keys on
  `m/44'/165'/0'`, Ed25519-Blake2b public keys and signatures, `nano_` addresses.

### Changed

- Included the PSBT and Sia third-party notices in [LICENSE](LICENSE).
  Rebuilt the SC WASM asset and native test library under the FxWallet Go
  module path with Go 1.24.4. The signing APIs and wire formats are unchanged.
- Cosmos and XRP now share transaction preparation and verified signature attachment between local and external signing. See [signing requests](test/issue_132_signing.md) for examples and stricter amount checks. SC and SCP retain their existing signing APIs and wire formats.
- Chain settings and address checks now import their dependencies directly. Removed a redundant XRPL RPC self-export. The seven public entry points are unchanged.
- Local SOL signing and verification with `SolTxSigner` and `SolTxSignerV2` now require a `SolCoin`. Use `SolanaTransaction.addSignature()` for externally produced signatures. Both entry points validate the message before asking the wallet to sign, including the optional initialization message in the legacy flow.
- Use `AlphTxSigner.forTransfer` and `KasTxSigner.forTransfer` with independently confirmed payment details for ALPH, KAS and KLS. The original constructors remain available. Without payment context, ALPH checks the transaction ID and KAS/KLS rely on supplied input digests. Both KAS/KLS paths reject changes to the transaction during signing.
- `AccountTransfer.assetKind` is available through the `AccountTransferAsset` extension. An unresolved SUI coin reports `AccountAssetKind.unknown`. Existing `asset` values and the `AccountTransfer` interface are unchanged.

### Fixed

- One-shot and streaming BLAKE2b return the requested digest length. HNS uses the same unkeyed implementation in wallet and HD address derivation.
- Cosmos bank transfers reject fractional base units. XRP signing rejects fractional drops and issued amounts that would change during serialization.
- XRPL transaction round trips now preserve `LPTokenIn` for AMM withdrawals, `MinAccountCreateAmount` for bridge creation, and distinct signer and reward accounts for both cross-chain attestations.
- Wallet selection, private key imports and address validation now recognize mixed-case Kaspa and Karlsen names. Historical mnemonic recovery still uses the original spelling.
- Wallet imports now isolate built-in defaults, including nested network parameters. Explicit settings remain live references.
- SOL now checks the blockhash of each message and exports signatures only while the signed request is unchanged. Use `SolTxSigner.sign()` from `package:crypto_wallet_util/transaction.dart` instead of setting signature fields manually. Encoded keys must decode to 32 bytes. Instruction bytes must be in 0–255, with strings accepted only as decimal integers.
- For SC, build with `ScTxData.fromUnsigned` or sign the result of `await restored.rebuild(builder)` after restoring unsigned JSON. SCP rechecks restored digests against the transaction. Both reject unsigned or modified exports with an empty map. `ScpTxData.toBroadcast()` returns an independent copy on each successful call.
- **Migration for APT, ALGO, SUI, NEAR, FIL and ICP**. `toBroadcast()` throws `StateError` for unsigned or modified transactions. Check `signer.checkTxData()` before signing and `signer.verify()` before export. If the transaction changes, confirm and sign it again. Restoring JSON alone does not restore the verified signature state. See [APT, ALGO and SUI](test/issue_110_account_transfers.md) and [NEAR and FIL](test/issue_110_near_fil.md).
- ICP Ledger transfers verify the original request, wallet type and signature. Equivalent orderings of the six Candid type definitions are accepted. The signing message must match the original argument bytes. `IcpTxData.toBroadcast()` returns the raw public key and `isStoic`. See [ICP transfer checks](test/issue_110_icp.md).
- ALPH signing checks the transaction ID against the unsigned bytes. KAS and KLS recompute input digests when given a `KasTransfer` and commit signatures only after all inputs pass verification. See [transfer checks and limits](test/issue_110_transfers.md).
- EIP-712 V4 rejects non-boolean elements in `bool` arrays and values wider than the declared `bytesN` array element size before signing.
- CKB accepts short, legacy full and Bech32m full addresses on the selected network. LTC Taproot uses the configured network prefix.
- CKB recovery preserves the recorded address format and checks the complete lock. CKB, LTC and FIL configuration lookups isolate each wallet's network settings.
- Filecoin checks ID bounds and validates actor and BLS recipients on their original network.
- Default recovery accepts valid non-English BIP39 input verbatim and preserves Sia's recovery format. Ambiguous legacy spellings and Unicode changes require an explicit choice. See the [recovery guide](test/issue_107_recovery.md) before upgrading.
- CKB serialization preserves the existing `data1` hash type and rejects unsupported types such as `data2`.
- XRP accepts raw private keys with leading zeros. ETH derives addresses from the supplied public key.
- Wallets copy key buffers on import and export. Random bytes cover all 256 values. BIP39 validates entropy size in release builds.
- Address validation checks the decoded length of SOL addresses and the checksums of TRX, XRP and FIL addresses.
- Private key imports and address checks honor FIL and Bitcoin-family network settings and resolve KAS and KLS aliases.
- BTC PSBT parsing accepts unpadded Base64 and a single legacy trailing zero. Serialization omits the extra zero.
- BTC signing checks supplied prevouts and returned PSBT signatures. Transaction and witness lengths use CompactSize within byte view bounds.
- PSBT reports the first non-change recipient. GSPL excludes change by script and amount at any output position when a change address is supplied.
- Legacy infers the EIP-155 chain ID from the signing payload or signature and rejects conflicting caller IDs. Decoded signed EVM transactions can be verified against the expected sender.
- EIP-1559 and EIP-7702 reject non-empty access lists, malformed fields and unsupported integer widths. EIP-7702 requires one authorization and encodes its signature as minimal RLP integers.
- EIP-7702 authorization signing requires a matching signer address. Pass the current authority nonce with a payer, or the effective nonce when omitting the payer. Unsigned authorization placeholders are preview-only.
- EthDataDecoder decodes arrays, nested tuples, fixed bytes and UTF-8 strings. Unknown, unsupported or malformed calls return an error and the complete original calldata in rawData.
- ABI encoding and EIP-712 V4 hashing reject fixed arrays with missing or extra elements. Callers can catch AbiArrayLengthError before signing.
- V1 typed data arrays require boolean values for bool, exactly N bytes for bytesN, and signed integers within the declared range.

## [2.2.0] - 2026-10-21
### Changed

- BTCB2 now honours custom derivation paths like BTC: `Btcb2Coin` derives on
  `WalletSetting.bip44Path` instead of rejecting anything other than
  `m/44'/0'/0'/0/0`, and BTCB2 assembly payloads accept any sender
  `derivationPath`. The default path is still `m/44'/0'/0'/0/0`; every input
  must still match the sender's address and `derivationPath`, and inputs stay
  P2PKH-only.
- Callers signing for a sub-account must derive the signing key from their own
  stored sub-account path, not from the `derivationPath` returned by the
  assembly service. The assembler still rejects a payload whose sender address
  does not match the local public key.

## [2.1.2] - 2026-10-09
### Added

- XRP Payment signing now supports the XRPL `DestinationTag` field for native
  XRP and token payments, and rejects values outside `0` to `4294967295`.

### Fixed

- `GsplItem.toJson()` now emits `null` for a missing amount instead of the
  string `'null'`, which made downstream `bigIntToBytes` throw (#87).
- `GsplItem` can now hold amounts above int64 via the new `amountBigInt`
  constructor parameter / field (e.g. ALPH amounts in attoALPH), and
  `toJson()` serializes the exact decimal value. The existing `int? amount`
  parameter and getter keep working; reading `amount` for a value that does
  not fit in an int throws `StateError` instead of silently truncating (#87).

## [2.1.1] - 2026-09-21
### Added

- SC V2 semantic signing now extracts canonical `V2TransactionSemantics`
  bytes and strictly reconstructs their `InputSigHash` through the pinned Sia
  core implementation. The initial profile accepts only siacoin transfers and
  returns a key-free typed preview model with all outputs, change markers,
  miner fee, parent IDs, and input count. Existing full-transaction assembly
  and signing APIs remain available unchanged.
- Hot-side extraction and cold-side inspection are available through the
  default isolate-backed WASM builder, direct WASM bridge, and caller-supplied
  native FFI bridge. The parser rejects missing semantic fields, zero-value
  outputs, unsupported transaction categories, non-canonical bytes, invalid
  parent IDs, and payloads outside the documented profile bounds, including
  the SC V2 UR protocol's 32 KiB semantic payload limit.

## [2.1.0] - 2026-09-17
### Added

- Added BTCB2 wallet support with Bitcoin mainnet-compatible BIP44/P2PKH
  derivation. The wallet accepts both `btcb2` and `xbt` as chain names.
- Added offline BTCB2 transaction assembly and signing with UNIFIED sighash
  `0x21`, including strict assembly validation, external signature attachment,
  txid and vsize output.

## [2.0.6] - 2026-08-26
### Fixed

- GSPL offline-signing output parsing (`GsplTxData._extractAddress`) now
  decodes native SegWit P2WPKH (22-byte `OP_0 <20-byte-hash>`) and P2WSH
  (34-byte `OP_0 <32-byte-hash>`) output scripts to their bech32 address
  using the chain's configured HRP, instead of returning `null`. LTC `ltc1q...`
  payment outputs previously parsed to a `null`/empty address in the offline
  wallet's cold-signing QR flow; only legacy P2PKH and P2SH outputs were
  handled before.
- `GsplTxData` address parsing now uses the signing wallet's actual
  `NetworkType` (mainnet or testnet) instead of always assuming mainnet.
  LTC mainnet and testnet share the same BIP44 coin-type segment, so the
  previous path-derived lookup always resolved mainnet's version bytes/HRP
  even for testnet transactions, decoding `ltc1...`/legacy mainnet
  addresses instead of `tltc1...`. `GsplTxSigner` now passes the wallet's
  resolved `NetworkType` into `GsplTxData` before any output is decoded.

## [2.0.5] - 2026-08-25
### Changed

- The default SC WASM transaction builder now parses, instantiates and runs the
  WASM module in serialized short-lived background isolates, preventing the
  first SC transaction from blocking the UI isolate without requiring callers
  to manage a long-lived worker lifecycle.
- Flutter runtimes now load the declared package asset from the Flutter asset
  bundle automatically; package URI and file fallbacks remain for Dart
  runtimes and development environments where the Flutter asset bundle is
  unavailable.
- WASM load failures now retain the underlying asset or package-URI error in
  the final fail-closed diagnostic instead of hiding every fallback failure.
- Flutter callers can still provide a custom WASM loader when they need to
  override the package asset.

## [2.0.4] - 2026-08-02
### Fixed

- Raw ECDSA signatures now encode `r` and `s` to a fixed 32 bytes instead of
  copying the shortest big-endian encoding into a fixed-width buffer. A low-S
  value that fitted in 31 bytes previously threw `Bad state: Too few elements`
  and aborted signing. Low-S normalisation reduces `s` into `[1, n/2]`, so this
  affected roughly 1 in 128 signatures; since a transaction signs once per
  input, multi-input DOGE/BTC/LTC/BCH transactions failed far more often than
  single-input sends.
- PSBT and GSPL LTC Taproot signing use a real BIP341 TapSighash instead of
  reusing the BIP143 SegWit v0 digest, and write the Schnorr signature to the
  witness stack with an empty `scriptSig` instead of compiling it into
  `scriptSig`. Verified against the official BIP341 `wallet-test-vectors.json`.
- PSBT Taproot re-signing preserves each input's original sequence instead of
  resetting it to `0xffffffff`, which silently dropped RBF and relative
  timelock semantics and invalidated the signature it had just produced.
- Local BIP340 Schnorr signing encodes `t`, `P.x`, `R.x`, `s` and the taproot
  tweak to a fixed 32 bytes, so a leading zero byte no longer corrupts the
  nonce/challenge hashes or yields a short signature or private key.
- DOGE/LTC/BCH GSPL signing threads one explicit hashType through both the
  digest computation and the final signature encoding, so a non-default sighash
  no longer commits to one type while declaring another.
- Taproot sighash construction rejects unsupported hash types and
  `SIGHASH_SINGLE` inputs without a corresponding output instead of producing
  a signature for an invalid BIP341 signing state.
- `EthTxSigner.verify()` interprets `v` as a bare y-parity for typed
  (EIP-1559/EIP-7702) transactions and as EIP-155 only for legacy, and recovers
  the signer's address rather than checking structural bounds alone.
- `isValidEthSignature()` accepts scalars whose shortest encoding is under 32
  bytes and rejects `r`/`s` equal to the curve order, instead of the reverse.
- `BtcCoin`/`LtcCoin`/`DogeCoin`/`BchCoin.verify()`, `PsbtTxSigner.verify()`,
  `GsplTxSigner.verify()` and `KasTxSigner.verify()` perform real cryptographic
  verification over every input, replacing stubs that returned `true`
  unconditionally or only checked that a signature field was present. Taproot
  verification checks against the tweaked output key, and non-Taproot
  verification parses DER plus the trailing sighash byte.
- Legacy PSBT verification and finalization bind the serialized sighash suffix
  to the digest being verified. Finalization also validates inputs backed by a
  full previous transaction instead of skipping signature verification when
  `witnessUtxo` is absent.
- PSBT DER-to-raw signature conversion re-encodes `r` and `s` to a fixed 32
  bytes each, so a legitimately short `r` no longer shifts `s` off offset 32.
  DER parsing now rejects negative or excessively padded integers, values over
  256 bits, inconsistent lengths and extra trailing data.
- `DotCoin.verify()` applies the same `0x9c` prefix stripping as `sign()`, and
  `processMessage()` no longer throws on an empty message.
- Schnorr aux randomness uses `Random.secure()` over a full 32 bytes instead of
  `Random()` over 16 bytes zero-padded by the dependency.
- secp256k1 private keys are validated (32 bytes, in `[1, n-1]`) at the
  `EcdaSignature.privateKeyToPublicKey` boundary shared by every secp256k1
  wallet.

### Changed

- HNS transaction signing rejects inputs, outputs, address lengths and covenant
  fields that would require multi-byte varint encoding, instead of silently
  misparsing them. The full varint encoding is still unimplemented.
- The CKB single-lock-script-group assumption is now documented as a known
  limitation: `CellInput` carries no lock-script data, so this class cannot
  detect or sign transactions spanning multiple script groups.

## [2.0.3] - 2026-07-17
### Fixed

- BTC address generation and validation now consistently honor the selected
  network, including legacy, SegWit v0, BIP86 Taproot, custom HRPs, and
  fail-closed handling for explicitly configured networks without a valid HRP.
- Taproot key tweaking now follows BIP341 `lift_x` semantics and is pinned to the
  official BIP86 address and scriptPubKey vector.
- Bech32, Bech32m, and CashAddr decoding now verifies checksum, network prefix,
  witness version and length, and canonical bit padding.
- BCH testnet uses `bchtest` plus testnet version bytes, and BCH validation
  requires a full network-matching CashAddr to avoid BTC/BCH legacy ambiguity.
- PSBT change detection infers the CashAddr network prefix from the input
  address instead of hard-coding `bitcoincash`, so BCH testnet CashAddr change
  outputs no longer abort transaction construction.
- `PSBT.fromTransferPsbt` selects the mainnet or testnet chain config from the
  extended key's BIP32 version bytes, so a standard testnet `tpub`
  (`0x043587cf`) parses and builds instead of being rejected by the mainnet
  config and crashing on a null wallet. BTC/BCH testnet BIP32 public version
  bytes were corrected to `0x043587cf`.
- BTC PSBT construction remains backward-compatible with the non-standard
  testnet extended public-key version (`0x04358a68`, `tpw...`) emitted by 2.0.2,
  while malformed keys and genuinely unknown versions now fail closed.
- Taproot wallets keep the caller's `WalletSetting` by reference and derive the
  BIP86 path at sign time, so switching the setting's network stays consistent
  across existing and freshly derived wallets.

## [2.0.2] - 2026-07-02
### Fixed

- PSBT: parse LTC P2SH / Nested SegWit addresses correctly by plumbing chain-aware
  version bytes and bech32 HRP through address encoding instead of hard-coding BTC
  mainnet values.
- GSPL: support LTC P2SH payment address parsing by detecting the script type
  (P2PKH vs P2SH) and resolving the correct network version bytes from the bip44
  path coin-type segment.
- BTC / LTC chain configs: fill in distinct testnet NetworkType values (previously
  shared mainnet settings).

## [2.0.1] - 2026-06-12
### Added

- SC (Sia): native Go FFI transaction bridge (`ScGoFfiBridge`) as a faster,
  opt-in alternative to the WASM bridge. The default `create()` is unchanged
  and still uses the WASM bridge (`ScWasmRunBridge`), so existing callers are
  unaffected. The native library is **not** bundled: the caller builds it for
  their platform (see `lib/src/forked_lib/sia-wasi/build.sh`), loads it, and
  passes it via `ScTransactionBuilder.createWithFfi(DynamicLibrary)`.

### Changed

- Minimum Dart SDK raised to `>=3.11.0` (required by the `wasd` WASM
  interpreter that backs the default SC bridge). Consumers on Dart 3.7–3.10
  must upgrade.

### Removed

- Pruned dead code from the vendored `bitcoin_base_hd` fork that is never
  reached by this package (BTC/LTC/BCH only use `ECPrivate`):
  - the entire `provider/` subtree (Electrum/HTTP API providers and the
    `BitcoinTransactionBuilder` / BCH builder) and `utils/btc_utils.dart`
    (~2.2k lines).
  - `ECPublic.verifyTransactionSignature` and
    `ECPublic.verifySchnorrTransactionSignature` (unused; their post-upgrade
    bodies had latent argument-shape issues).

## [2.0.0] - 2026-06-09
### BREAKING

- Upgrade `blockchain_utils` from `^1.4.1` to `^6.0.0`. Resolves the dependency
  conflict reported in #20 (consumers using `bitcoin_base 7.x` / `xrpl_dart 7.x`,
  which require `blockchain_utils ^6.0.0`).
- Minimum Dart SDK raised to `>=3.7.0` (required by `blockchain_utils 6.0.0`).

### Changed

- Migrated the vendored `bitcoin_base_hd` and `xrpl_dart` forks to the
  `blockchain_utils` 6.x API: relocated utility imports to the package barrel,
  `Tuple`/`item1,item2` → Dart records (`$1`,`$2`), `mask*`/`writeUintXLE` →
  `BinaryOps.*`, `bytesEqual`/`iterableIsEqual` → `BytesUtils`/`CompareUtils`,
  `Secp256k1*KeyEcdsa` → `Secp256k1*Key`, `BitcoinSigner`/`BitcoinVerifier` →
  `BitcoinKeySigner`/`BitcoinSignatureVerifier`, `BigintUtils.orderLen` →
  `BigintUtils.bitlengthInBytes`.
- ECDSA / Taproot / message signing outputs verified byte-for-byte identical to
  the pre-upgrade implementation; XRP secp256k1 family-seed derivation and
  classic/X-address conversion pinned with characterization tests.
- `Bech32Validations` / `SegwitValidations` declared as `mixin` (Dart 3 language
  level no longer permits using a plain class as a mixin).

### Notes

- No public API changes beyond the SDK floor; all 782 unit tests pass.

## [1.0.0] - 2024-06-19

### Added

- Initial release version featuring fundamental functionalities:
  - support wallets: ALPH, APTOS, CKB, COSMOS, DOT, HNS, KAS, KLS, NEAR, SC, SOL,SUI, XRP.
  - support address check.


## [1.0.1] - 2024-07-11

### Update

- Update doc and optimize code.


## [1.0.2] - 2024-07-30

### Update

- Add wallets: FIL, SCP.
- Add function: F410 address conversion, evm address custom generate.

## [1.0.3] - 2024-08-01
### Doc

- Modify readme.


## [1.0.4] - 2024-08-12
### Refactor

- Modify filecoin export.

## [1.0.5] - 2024-09-05
### Update

- Add wallet: ETH.
- Support eth transaction type: EIP1559, LEGACY.
- Support eth signed typed data module.

## [1.0.6] - 2024-09-13
### Refactor

- Export eth transaction type: EIP1559, LEGACY.
- Modify EIP1559 and LEGACY transaction type.

## [1.0.7] - 2024-09-13
### Update

- Update eth transaction type: EIP1559, LEGACY.

## [1.0.8] - 2024-09-13
### Update

- Update eth EthTxData.

## [1.0.9] - 2024-09-25
### Update

- Update pinenacl to v0.6.0

## [1.0.10] - 2024-10-08
### Update

- Add wallet: icp.
- Modify eip1559 message.

## [1.0.11] - 2024-10-11
### Update

- Add transaction: icp.

## [1.0.12] - 2024-10-23
### Update

- Add wallet: icp stoic.

## [1.0.13] - 2024-11-26
### Update

- Add address check: aleo, ton, icp.

## [1.0.14] - 2024-11-26
### Update

- update btc type address check.

## [1.0.15] - 2024-11-27
### Update

- update bch type address check.

## [1.0.16] - 2024-11-27
### Update

- export scp dictionary.

## [1.0.17] - 2024-12-16
### Update

- Add wallet: algo.

## [1.0.18] - 2024-12-19
### Update

- Add psbt signer.

## [1.0.19] - 2024-12-20
### Update

- Add function: decompress public key.

## [1.0.20] - 2024-12-24
### Update

- Add wallet: trx.

## [1.0.21] - 2025-01-06
### Update

- Address utils update.

## [1.1.0] - 2025-01-14
### Update

- Forked library: bip32, bitcoin base, psbt.
- Refactor code.

## [1.1.1] - 2025-01-16
### Update

- Export package.

## [1.1.2] - 2025-02-08
### Update

- Export solana tx v2 package.

## [1.1.3] - 2025-02-21
### fix

- solana tx v2 message error.

## [1.1.4] - 2025-03-10
### Update

- Forked library: xrpl_dart.
- Fix xrp tx signer error.

## [1.1.5] - 2025-03-28
### Update

- Fix bells testnet config error.

## [1.1.6] - 2025-06-19
### Update

- Add btc wallet and psbt tx builder.

## [1.1.7] - 2025-06-23
### Update

- fix psbt signer error.

## [1.1.8] - 2025-07-28
### Update

- Add gspl signer.
- Add doge wallet
- Add ltc wallet
- Add bch wallet

## [1.1.9] - 2025-07-28
### Update

- Update gitignore file.

## [1.1.10] - 2025-08-06
### Update

- fix batch transfer error of psbt and gspl.

## [1.1.11] - 2025-08-14
### Update

- Update tweetnacl-dart.

## [1.1.12] - 2025-08-14
### Update

- Update cosmos_dart export.

## [1.1.13] - 2025-08-28
### Update

- add ethereum message sign.

## [1.1.14] - 2025-09-08
### Update

- Support EIP7702 transaction data.
- add authorization in eth data.

## [1.1.15] - 2025-09-26
### Update

- Add COW swap transaction ABI data parse.

## [1.1.16] - 2025-10-28
## Fix

- Fix address check method.

## [1.1.17] - 2025-11-04
## Update

- Update packages version.

## [1.2.0] - 2025-11-05
## Update

- Update BIP32 & BIP39.

## [1.2.1] - 2025-12-12
## Update

- Update GSPL Signer.

## [1.2.2] - 2025-12-30
## Update

- Add bridge tx parse.

## [1.2.3] - 2026-02-24
## Update

- Update: Update export.

## [1.2.4] - 2026-02-24
## Fix

- Add chain id in eth legacy tx unsigned serialized message.

## [1.2.5] - 2026-04-29
## Fix

- Fix xrpl transaction export.
- Fix fromTransferPsbt fingerPrint.


## [1.2.6] - 2026-05-27
## Update

- SC transaction assembly with WASM integration (`package:wasm_run`).
- SC transaction signer (Ed25519) and builder.
- SC send example.
