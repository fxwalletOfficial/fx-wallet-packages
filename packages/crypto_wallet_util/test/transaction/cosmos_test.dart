import 'dart:math';
import 'dart:typed_data';

import 'package:test/test.dart';

import 'package:crypto_wallet_util/cosmos_dart.dart';
import 'package:crypto_wallet_util/crypto_utils.dart' hide Input, Output;
import 'package:crypto_wallet_util/utils.dart' show dynamicToString, dynamicToUint8List, getSHA256Digest;

void main() {
  const String TEST_MNEMONIC =
      'few tag video grain jealous light tired vapor shed festival shine tag';
  final account = SignerData(chainId: 'cosmos', accountNumber: 1.toInt64(), sequence: 2.toInt64());
  final wallet = Cosmos.fromPrivateKey(Uint8List.fromList(List.filled(32, 5)));
  CosmosTxData transfer(String amount, {String denom = 'uatom', Fee? fee}) => CosmosTxData(
    msgs: [MsgSend(fromAddress: wallet.address, toAddress: wallet.address, amount: [CosmosCoin(denom: denom, amount: amount)])],
    data: account,
    fee: fee,
    memo: 'memo',
  );

  test('external Cosmos signing binds the original messages, fee and public key', () {
    const amount = '900719925474099312345678901234567890';
    final denom = 'ibc/${'AB' * 32}';
    final fee = Fee(gasLimit: 30.toInt64(), amount: [CosmosCoin(denom: 'uatom', amount: '1')], payer: 'payer', granter: 'granter');
    final data = transfer(amount, denom: denom, fee: fee);
    final key = wallet.publicKey;
    final request = CosmosSigningRequest(data, key);
    final signed = CosmosTxSigner(wallet, data).sign();
    expect(request.message, data.message);
    expect(request.signMode, SignMode.SIGN_MODE_DIRECT);
    key.fillRange(0, key.length, 0);
    (data.msgs.single as MsgSend).amount.single.amount = '2';
    fee.amount.single.amount = '3';
    final encoded = request.applySignature(data.signature);
    expect(encoded, signed);
    expect(() => request.applySignature(data.signature), throwsStateError);
    final tx = TxRaw.fromBuffer(dynamicToUint8List(encoded));
    final body = TxBody.fromBuffer(tx.bodyBytes);
    final coin = MsgSend.fromBuffer(body.messages.single.value).amount.single;
    expect((coin.denom, coin.amount, body.memo), (denom, amount, 'memo'));
    final signedFee = AuthInfo.fromBuffer(tx.authInfoBytes).fee;
    expect((signedFee.amount.single.amount, signedFee.payer, signedFee.granter), ('1', 'payer', 'granter'));
    expect(tx.signatures.single, dynamicToUint8List(data.signature));
  });

  test('Cosmos uses the default fee and rejects wrong or malformed signatures before attachment', () {
    final data = transfer('1');
    final request = CosmosSigningRequest(data, wallet.publicKey);
    expect(data.fee!.gasLimit.toInt(), 250000);
    final valid = wallet.sign(request.message);
    final wrong = wallet.sign(CosmosSigningRequest(transfer('2'), wallet.publicKey).message);
    for (final signature in [wrong, valid.substring(2), '${valid}00', 'zz' * 64]) {
      expect(() => request.applySignature(signature), throwsFormatException);
    }
    expect(data.isSigned, isFalse);
    expect(request.applySignature(valid), CosmosTxSigner(wallet, data).sign());
  });

  test('Cosmos coin helpers retain their numeric parsing outside signing', () {
    for (final amount in ['1.5', '1e3']) {
      final coin = CosmosCoin(denom: 'uatom', amount: amount);
      expect(coin.isPositive, isTrue);
      expect(coin.isValid, isTrue);
    }
    expect(() => CosmosCoin(denom: 'uatom', amount: 'bad').isValid, throwsFormatException);
  });

  test('Cosmos checks bank amounts and fees in integer base units before signing', () {
    for (final amount in ['0', '-1', '0.1', '1.000001', '1e6', 'Infinity', 'not a number', '']) {
      final data = transfer(amount);
      expect(() => CosmosSigningRequest(data, wallet.publicKey), throwsFormatException, reason: amount);
      expect(CosmosTxSigner(wallet, data).sign, throwsFormatException);
      expect(data.isSigned, isFalse);
    }
    expect(() => CosmosSigningRequest(transfer('1', denom: ''), wallet.publicKey), throwsFormatException);
    expect(() => CosmosSigningRequest(transfer('1', denom: 'u atom'), wallet.publicKey), throwsFormatException);
    expect(() => CosmosSigningRequest(transfer('1', fee: Fee()), wallet.publicKey), throwsException);
    expect(() => CosmosSigningRequest(transfer('1', fee: Fee(gasLimit: 0.toInt64())), wallet.publicKey), throwsException);
    expect(() => CosmosSigningRequest(CosmosTxData(msgs: [], data: account), wallet.publicKey), throwsFormatException);
    final fee = Fee(gasLimit: 30.toInt64(), amount: [CosmosCoin(denom: 'uatom', amount: '0')]);
    expect(() => CosmosSigningRequest(transfer('1', fee: fee), wallet.publicKey), returnsNormally);
    for (final amount in ['-1', '0.1', '1e3']) {
      fee.amount.single.amount = amount;
      expect(() => CosmosSigningRequest(transfer('1', fee: fee), wallet.publicKey), throwsFormatException, reason: amount);
    }
    final multi = MsgMultiSend(
      inputs: [Input(coins: [CosmosCoin(denom: 'uatom', amount: '1')])],
      outputs: [Output(coins: [CosmosCoin(denom: 'uatom', amount: '0.1')])],
    );
    expect(() => CosmosSigningRequest(CosmosTxData(msgs: [multi], data: account), wallet.publicKey), throwsFormatException);
  });

  test('atom', () async {
    final wallet = await Cosmos.fromMnemonic(TEST_MNEMONIC);
    expect(wallet.address, 'cosmos1qdr230h75w6clmqvzwagsu3s5e6mlsynhh200x');
  });
  test('sei', () async {
    final setting = WalletSetting(bip44Path: ATOM_PATH, prefix: 'sei');
    final wallet = await Cosmos.fromMnemonic(TEST_MNEMONIC, setting);
    expect(wallet.address, 'sei1qdr230h75w6clmqvzwagsu3s5e6mlsyn6mmef8');
  });

  test('kava', () async {
    final setting = WalletSetting(bip44Path: KAVA_PATH, prefix: 'kava');
    final wallet = await Cosmos.fromMnemonic(TEST_MNEMONIC, setting);
    expect(wallet.address, 'kava16cmj4yxnqllcx2e480j2tgw43tvd753x7l9tfk');
  });
  test('cosmos transaction', () async {
    final message = MsgSend.create()
      ..fromAddress = 'kava1qu252p5jwrafawgmns47wzgqfrjg3qp5ugg8rs'
      ..toAddress = 'kava1qu252p5jwrafawgmns47wzgqfrjg3qp5ugg8rs';
    message.amount.add(
      CosmosCoin.create()
        ..denom = 'ukava'
        ..amount = (1 * pow(10, 6)).toInt().toString(),
    );
    final signerData = SignerData(
        accountNumber: 2292857.toInt64(),
        chainId: 'kava_2222-10',
        sequence: 37.toInt64());
    Fee fee = Fee();
    fee.gasLimit = 109963.toInt64();
    fee.amount.add(
      CosmosCoin.create()
        ..amount = '2750'
        ..denom = 'ukava',
    );

    final mnemonic =
        'number vapor draft title message quarter hour other hotel leave shrug donor';
    final wallet = await getMnemonicWallet('kava', mnemonic);
    final CosmosTxData txData =
        CosmosTxData(msgs: [message], data: signerData, fee: fee);

    final jsonData = txData.toJson();
    expect(jsonData, isEmpty);
    final broadcastData = txData.toBroadcast();
    expect(broadcastData, isEmpty);

    final CosmosTxSigner signer = CosmosTxSigner(wallet, txData);
    final signed = signer.sign();
    final request = CosmosSigningRequest(CosmosTxData(msgs: [message], data: signerData, fee: fee), wallet.publicKey);
    expect(request.message, txData.message);
    expect(request.applySignature(txData.signature), signed);
    // SHA-256 of the independently encoded SignDoc for the Kava vector below.
    expect(dynamicToString(getSHA256Digest(dynamicToUint8List(txData.message))), '4cef22bd295e42fe0dcb9ad2fec06365700cb6dd96d3f366657ad08c5c634d2f');
    expect(signer.sign(), signed);
    expect(signed,
        '0a8f010a8c010a1c2f636f736d6f732e62616e6b2e763162657461312e4d736753656e64126c0a2b6b61766131717532353270356a777261666177676d6e733437777a677166726a6733717035756767387273122b6b61766131717532353270356a777261666177676d6e733437777a677166726a67337170357567673872731a100a05756b61766112073130303030303012670a500a460a1f2f636f736d6f732e63727970746f2e736563703235366b312e5075624b657912230a21027957eb8ee7710fdd7db15ba71651c6e8598d1bff74da348726b85fb349511d7012040a020801182512130a0d0a05756b617661120432373530108bdb061a40a53cb6135b922c535b26ead8e4a963017058ea2200510914e1090138976c67041fca8a343b68439fbd41ee1677d75e86ce0ec62ee700abe6a38ac4a3b869bda1');
    expect(signer.verify(), isTrue);
  });
}
