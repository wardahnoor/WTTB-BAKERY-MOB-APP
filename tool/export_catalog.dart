import 'dart:convert';
import 'dart:io';

import 'package:wttbapp/catalog.dart';

void main() {
  final json = const JsonEncoder.withIndent('  ')
      .convert(starterCatalog.map((product) => product.toJson()).toList());
  File('server/catalog.json').writeAsStringSync('$json\n');
}
