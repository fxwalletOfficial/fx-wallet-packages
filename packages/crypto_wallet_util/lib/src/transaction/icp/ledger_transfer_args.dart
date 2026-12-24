part of 'transfer.dart';

/// Candid DIDL subset for one ICP Ledger transfer. Only field IDs need multi-byte
/// LEB128 here. All supported type codes, indices and lengths fit in one byte.
class _LedgerArgsReader {
  final LayoutByteReader _bytes;
  int _offset = 0;

  _LedgerArgsReader(List<int> arg) : _bytes = LayoutByteReader(arg);

  int _byte() => _bytes.at(_offset++);

  List<int> _take(int size) {
    final result = _bytes.sublist(_offset, _offset + size);
    _offset += size;
    return result;
  }

  // Candid field names in TransferArgs, Tokens and TimeStamp are all ASCII.
  static int _id(String name) => name.codeUnits.fold(0, (hash, byte) => (hash * 223 + byte).toUnsigned(32));

  int _readId() {
    final id = LayoutConst.lebU32().decode(_bytes, offset: _offset);
    _offset += id.consumed;
    _require(id.consumed <= 5 && id.value <= 0xffffffff);
    _require(id.consumed == 1 || _bytes.at(_offset - 1) != 0);
    return id.value;
  }

  void _readSchema() {
    const nat8 = 0x7b;
    const nat64 = 0x78;
    const typeCount = 6;
    _require(ascii.decode(_take(4)) == 'DIDL' && _byte() == typeCount);

    // Resolve references only after reading all six definitions. A type may precede its dependencies.
    final blobs = <int>{};
    final options = <int, int>{};
    final records = <int, Map<int, int>>{};
    for (var index = 0; index < typeCount; index++) {
      switch (_byte()) {
        case 0x6d: // vec
          _require(_byte() == nat8);
          blobs.add(index);
        case 0x6e: // opt
          options[index] = _byte();
        case 0x6c: // record
          final count = _byte();
          _require(count == 1 || count == 6);
          final fields = <int, int>{};
          var lastId = -1;
          for (var i = 0; i < count; i++) {
            final id = _readId();
            _require(id > lastId);
            fields[id] = _byte();
            lastId = id;
          }
          records[index] = fields;
        default:
          throw const FormatException('Unsupported ICP Ledger argument type');
      }
    }

    _require(_byte() == 1);
    final args = records[_byte()];
    if (args == null || args.length != 6) throw const FormatException('Expected ICP Ledger TransferArgs');
    int? field(String name) => args[_id(name)];
    bool nat64Record(int? index, String name) {
      final fields = records[index];
      return fields != null && fields.length == 1 && fields[_id(name)] == nat64;
    }

    _require(blobs.contains(field('to')) && nat64Record(field('fee'), 'e8s') && field('memo') == nat64);
    _require(blobs.contains(options[field('from_subaccount')]));
    _require(nat64Record(options[field('created_at_time')], 'timestamp_nanos'));
    _require(nat64Record(field('amount'), 'e8s'));
  }

  ({Uint8List recipient, BigInt fee, BigInt amount}) read() {
    _readSchema();
    // Values follow ascending field IDs, regardless of the ordering of type definitions.
    _require(_byte() == 32);
    final recipient = Uint8List.fromList(_take(32));
    final fee = decodeBigInt(_take(8));
    _require(decodeBigInt(_take(8)) == BigInt.zero); // memo
    _require(_byte() == 0 && _byte() == 0); // absent from_subaccount and created_at_time
    final amount = decodeBigInt(_take(8));
    _require(_offset == _bytes.length);
    return (recipient: recipient, fee: fee, amount: amount);
  }
}
