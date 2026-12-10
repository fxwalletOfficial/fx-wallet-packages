import 'dart:convert';

/// 将原生授权按请求顺序交给证明服务。每次调用以独立的 transition
/// commitment（tcm）配对，即使同一交易多次调用同一函数也只消费一项。
String orderAuthorization(String authorizationJson) {
  final Object? authorization;
  try {
    authorization = jsonDecode(authorizationJson);
  } on FormatException {
    // JSON 解析器的原始异常可能包含输入片段，授权内容不得进入错误日志。
    throw const FormatException('Invalid authorization JSON');
  }
  if (authorization is! Map<String, dynamic>) {
    throw const FormatException('Expected an authorization object');
  }
  final requests = authorization['requests'];
  final transitions = authorization['transitions'];
  if (requests is! List || transitions is! List || requests.isEmpty ||
      requests.length != transitions.length) {
    throw const FormatException('Expected equally sized, non-empty requests and transitions');
  }

  final byCommitment = <String, Map<String, dynamic>>{};
  for (final transition in transitions) {
    final commitment = _commitment(transition);
    if (byCommitment.containsKey(commitment)) {
      throw const FormatException('Duplicate transition commitment');
    }
    byCommitment[commitment] = transition as Map<String, dynamic>;
  }

  final ordered = <Map<String, dynamic>>[];
  for (final request in requests) {
    final transition = byCommitment.remove(_commitment(request));
    if (transition == null ||
        transition['program'] != request['program'] ||
        transition['function'] != request['function']) {
      throw const FormatException('No matching transition for authorization request');
    }
    ordered.add(transition);
  }
  return jsonEncode({'requests': requests, 'transitions': ordered});
}

/// 只检查配对所需字段，原样保留签名和原生 SDK 的其他字段。
String _commitment(Object? entry) {
  if (entry is! Map<String, dynamic>) {
    throw const FormatException('Expected an authorization entry object');
  }
  final commitment = entry['tcm'];
  final program = entry['program'];
  final function = entry['function'];
  if (commitment is! String || commitment.isEmpty ||
      program is! String || program.isEmpty || function is! String || function.isEmpty) {
    throw const FormatException('Expected tcm, program and function in authorization entry');
  }
  return commitment;
}
