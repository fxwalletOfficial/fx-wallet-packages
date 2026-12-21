import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:test/test.dart';

import 'package:crypto_wallet_util/utils.dart';
import 'package:crypto_wallet_util/crypto_utils.dart';

void main() {
  const privateKey =
      '4af1bceebf7f3634ec3cff8a2c38e51178d5d4ce585c52d6043e5e2cc3418bb0';
  const json =
      r'''{"types":{"EIP712Domain":[{"type":"string","name":"name"},{"type":"string","name":"version"},{"type":"uint256","name":"chainId"},{"type":"address","name":"verifyingContract"}],"Part":[{"name":"account","type":"address"},{"name":"value","type":"uint96"}],"Mint721":[{"name":"tokenId","type":"uint256"},{"name":"tokenURI","type":"string"},{"name":"creators","type":"Part[]"},{"name":"royalties","type":"Part[]"}]},"domain":{"name":"Mint721","version":"1","chainId":4,"verifyingContract":"0x2547760120aed692eb19d22a5d9ccfe0f7872fce"},"primaryType":"Mint721","message":{"@type":"ERC721","contract":"0x2547760120aed692eb19d22a5d9ccfe0f7872fce","tokenId":"1","uri":"ipfs://ipfs/hash","creators":[{"account":"0xc5eac3488524d577a1495492599e8013b1f91efa","value":10000}],"royalties":[],"tokenURI":"ipfs://ipfs/hash"}}''';
  test('should sign data with custom type which has an array', () {
    final signature = signTypedData(
        privateKey: Uint8List.fromList(hex.decode(privateKey)),
        jsonData: json,
        version: TypedDataVersion.V4);
    expect(signature,
        '0x2ce14898e255b8d1e5f296a293548607720951e507a5416a0515baef0420984f2e28df8824206db9dbab0e7f5b14eeb834d48ada4444e5f15e7bfd777d2069481c');
  });

  group('typed data util', () {
    test('hash message V1', () {
      final version = TypedDataVersion.V1;
      const json = r'''{"type":"string","name":"name","value":"value"}''';
      final result =
          TypedDataUtil.hashMessage(jsonData: json, version: version);
      expect(result.length, 32);
      const jsonList =
          r'''[{"type":"string","name":"name","value":"value"},{"type":"string","name":"name","value":"value"}]''';
      final resultList =
          TypedDataUtil.hashMessage(jsonData: jsonList, version: version);
      expect(resultList.length, 32);
    });
  });

  group('V1 packed arrays', () {
    String sign(String request) => signTypedData(
      privateKey: encodeBigIntBe(BigInt.one, length: 32),
      jsonData: request,
      version: TypedDataVersion.V1,
    );

    test('rejects a string instead of signing it as true', () {
      const request = '[{"name":"enabled","type":"bool[1]","value":["false"]}]';
      expect(() => sign(request), throwsArgumentError);
    });

    test('rejects bytes beyond the declared width before signing', () {
      const request = '[{"name":"tag","type":"bytes3[1]","value":["0x11223344"]}]';
      expect(() => sign(request), throwsArgumentError);
    });

    test('requires the declared number of complete bytes', () {
      expect(() => sign('[{"name":"tag","type":"bytes3[1]","value":["0x1122"]}]'), throwsArgumentError);
      expect(() => sign('[{"name":"tag","type":"bytes3[1]","value":["0x11223"]}]'), throwsArgumentError);
      expect(() => AbiUtil.solidityPack(['bytes3[1]'], [[[1, 2, 256]]]), throwsArgumentError);
      expect(hex.encode(AbiUtil.solidityPack(['bytes3[1]'], [[[1, 2, 3]]])), '010203'.padRight(64, '0'));
    });

    test('reserves a sign bit for each signed integer', () {
      expect(() => sign('[{"name":"limits","type":"int8[1]","value":[128]}]'), throwsArgumentError);
      expect(() => sign('[{"name":"limits","type":"int8[1]","value":[-129]}]'), throwsArgumentError);
      expect(hex.encode(AbiUtil.solidityPack(['int8[2]'], [[-128, 127]])), '80'.padLeft(64, 'f') + '7f'.padLeft(64, '0'));
    });

    test('checks the element type inside nested and dynamic arrays', () {
      expect(() => sign('[{"name":"enabled","type":"bool[1][]","value":[[false],["false"]]}]'), throwsArgumentError);
      expect(() => sign('[{"name":"tag","type":"bytes3[]","value":["0x112233","0x11223344"]}]'), throwsArgumentError);
    });

    test('rejects missing items in a V1 request', () {
      const request = '[{"name":"indexes","type":"uint256[3]","value":[1,2]}]';
      expect(() => sign(request), throwsA(isA<AbiArrayLengthError>()));
    });

    test('keeps boolean and fixed bytes words and V1 hashes intact', () {
      // Generated with ethers 6.15.0 using keccak256(keccak256(schema) || keccak256(solidityPacked(types, values))).
      const enabled = '[{"name":"enabled","type":"bool[1]","value":[false]}]';
      const tag = '[{"name":"tag","type":"bytes3[1]","value":["0x112233"]}]';
      String digest(String request) => hex.encode(TypedDataUtil.hashMessage(jsonData: request, version: TypedDataVersion.V1));

      expect(AbiUtil.solidityPack(['bool[1]'], [[false]]), Uint8List(32));
      expect(hex.encode(AbiUtil.solidityPack(['bool[1]'], [[true]])), '1'.padLeft(64, '0'));
      expect(hex.encode(AbiUtil.solidityPack(['bytes3[1]'], [['0x112233']])), '112233'.padRight(64, '0'));
      expect(digest(enabled), 'acbf40b76b5db60308c4838775f3003e48aa530ec2679068b98b8528c184a2c8');
      expect(digest(tag), 'f8c9a55e1f910d9c722f0ee9c902380ebcb24d78bd478b1487eb64c32572c846');
      expect(sign(enabled), hasLength(132));
      expect(sign(tag), hasLength(132));
    });
  });

  group('typed data signature', () {
    var privateKey =
        encodeBigIntBe(BigInt.from(9223372036854775807), length: 32);
    var message = Uint8List(32);
    var ECDSASig;
    final sig =
        '0x99e71a99cb2270b8cac5254f9e99b6210c6c10224a1579cf389ef88b20a1abe9129ff05af364204442bdb53ab6f18a99ab48acc9326fa689f228040429e3ca661b';

    test('signToCompact', () {
      final result = signToCompact(message: message, privateKey: privateKey);
      expect(result.startsWith('0x'), isTrue);
    });

    test('fromRpcSig', () {
      ECDSASig = EcdaSignature.fromRpcSig(sig);
      expect(ECDSASig.runtimeType, EcdaSignature);
    });
  });

  group('typed data', () {
    test('concatSig', () {
      final sig =
          '0x99e71a99cb2270b8cac5254f9e99b6210c6c10224a1579cf389ef88b20a1abe9129ff05af364204442bdb53ab6f18a99ab48acc9326fa689f228040429e3ca661b';
      final ECDSASig = EcdaSignature.fromRpcSig(sig);
      Uint8List r = ECDSASig.r;
      Uint8List s = ECDSASig.s;
      Uint8List v = encodeBigIntBe(BigInt.from(ECDSASig.v));
      final result = concatSig(r, s, v);
      expect(result.length, 132);
    });

    test('signTypedDataCompact', () {
      const json = r'''{"type":"string","name":"name","value":"value"}''';
      var privateKey =
          encodeBigIntBe(BigInt.from(9223372036854775807), length: 32);
      final version = TypedDataVersion.V1;
      final result = signTypedDataCompact(
          privateKey: privateKey, jsonData: json, version: version);
      expect(result.length, 130);
    });
  });

  group('typed data model', () {
    test('EIP712TypedData toJson', () {
      EIP712TypedData data =
          EIP712TypedData(name: 'name', type: 'string', value: 'string');
      data.toJson();
    });

    test('TypedDataField toJson', () {
      TypedDataField(name: "test", type: "test").toJson();
    });
  });
}
