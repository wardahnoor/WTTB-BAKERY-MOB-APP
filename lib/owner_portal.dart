import 'package:material_ui/material_ui.dart';

import 'bakery_api.dart';
import 'design.dart';
import 'owner.dart';
import 'store.dart';

void main() {
  final address = Uri.base;
  final local = ['localhost', '127.0.0.1', '::1'].contains(address.host);
  final supported =
      address.scheme == 'https' || (local && address.scheme == 'http');
  final shop = supported
      ? (ShopStore.memory()..api = BakeryApi(Uri.parse(address.origin)))
      : null;

  runApp(
    MaterialApp(
      title: 'WTTB Owner',
      debugShowCheckedModeBanner: false,
      theme: bakeryTheme(),
      darkTheme: bakeryTheme(brightness: Brightness.dark),
      home: shop == null
          ? const Scaffold(
              body: EmptyPanel(
                Icons.lock_outline,
                'Open the secure owner website',
                'Use the HTTPS bakery address or open the owner page on the bakery PC.',
              ),
            )
          : const OwnerGate(),
      builder: shop == null
          ? null
          : (_, child) => ShopScope(shop: shop, child: child!),
    ),
  );
}
