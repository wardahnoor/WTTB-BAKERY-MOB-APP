import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show
        ChangeNotifier,
        kDebugMode,
        kIsWeb,
        defaultTargetPlatform,
        TargetPlatform;
import 'package:flutter/services.dart'
    show MethodChannel, PlatformException, MissingPluginException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'catalog.dart';
import 'bakery_api.dart';

class LocalDatabase {
  LocalDatabase._(this._database, this._preferences);
  final Database? _database;
  final SharedPreferencesAsync? _preferences;
  String? _memoryData;

  static Future<LocalDatabase> open() async {
    if (kIsWeb) return LocalDatabase._(null, SharedPreferencesAsync());
    final db = await openDatabase(
      '${await getDatabasesPath()}/wttb.db',
      version: 2,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE shop (id INTEGER PRIMARY KEY, data TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE knowledge (title TEXT PRIMARY KEY, body TEXT NOT NULL)',
        );
        await _createPhotos(db);
      },
      onUpgrade: (db, oldVersion, _) async {
        if (oldVersion < 2) await _createPhotos(db);
      },
    );
    return LocalDatabase._(db, null);
  }

  static Future<void> _createPhotos(Database db) async => db.execute(
    'CREATE TABLE photos (product_id TEXT PRIMARY KEY, data TEXT NOT NULL)',
  );

  Future<String?> load() async {
    final db = _database;
    if (db == null) {
      final preferences = _preferences;
      return preferences == null
          ? _memoryData
          : await preferences.getString('wttb.shop.v1');
    }
    final rows = await db.query('shop', where: 'id = ?', whereArgs: [1]);
    if (rows.isEmpty) return null;
    final document =
        jsonDecode(rows.single['data'] as String) as Map<String, dynamic>;
    final photos = <String, String>{};
    final ids = await db.query('photos', columns: ['product_id']);
    for (final row in ids) {
      final id = row['product_id'] as String;
      final result = await db.query(
        'photos',
        columns: ['data'],
        where: 'product_id = ?',
        whereArgs: [id],
      );
      photos[id] = result.single['data'] as String;
    }
    for (final item
        in (document['catalog'] as List).cast<Map<String, dynamic>>()) {
      item['uploadedPhoto'] ??= photos[item['id']];
    }
    return jsonEncode(document);
  }

  Future<void> save(String data, Map<String, String> knowledge) async {
    final db = _database;
    if (db == null) {
      final preferences = _preferences;
      if (preferences == null) {
        _memoryData = data;
      } else {
        await preferences.setString('wttb.shop.v1', data);
      }
      return;
    }
    final document = jsonDecode(data) as Map<String, dynamic>;
    final photos = <String, String>{};
    for (final item
        in (document['catalog'] as List).cast<Map<String, dynamic>>()) {
      final photo = item.remove('uploadedPhoto');
      if (photo is String) photos[item['id'] as String] = photo;
    }
    await db.transaction((transaction) async {
      await transaction.insert('shop', {
        'id': 1,
        'data': jsonEncode(document),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      final batch = transaction.batch();
      batch.delete('knowledge');
      batch.delete('photos');
      for (final photo in photos.entries) {
        batch.insert('photos', {'product_id': photo.key, 'data': photo.value});
      }
      for (final entry in knowledge.entries) {
        batch.insert('knowledge', {'title': entry.key, 'body': entry.value});
      }
      await batch.commit(noResult: true);
    });
  }

  Future<Map<String, String>> knowledge(Map<String, String> memory) async {
    final db = _database;
    if (db == null) return memory;
    final rows = await db.query('knowledge');
    return {
      for (final row in rows) row['title'] as String: row['body'] as String,
    };
  }
}

enum OrderStage {
  placed('Placed', 'Your order has been received.'),
  confirmed('Confirmed', 'The bakery has confirmed your order.'),
  preparing('Preparing', 'The bakery is preparing your order.'),
  delivery('Out for delivery', 'Your order is on its way.'),
  delivered('Delivered', 'Your order has been delivered.'),
  cancelled('Cancelled', 'This order was cancelled.');

  const OrderStage(this.title, this.message);
  final String title;
  final String message;
}

class Order {
  const Order(
    this.id,
    this.name,
    this.phone,
    this.address,
    this.items,
    this.total,
    this.createdAt,
    this.stage,
    this.needsQuote, {
    this.deliveryDate,
    this.deliveryTime,
    this.deliveryType = 'delivery',
    this.paymentType = 'cash',
    this.paymentStatus = 'unpaid',
    this.productIds = const [],
    this.lineProductIds = const [],
    this.stageTimes = const {},
  });
  final String id, name, phone, address;
  final List<String> items;
  final int total;
  final DateTime createdAt;
  final DateTime? deliveryDate;
  final String? deliveryTime;
  final String deliveryType, paymentType, paymentStatus;
  final List<String> productIds;
  final List<String> lineProductIds;
  final Map<String, String> stageTimes;
  final OrderStage stage;
  final bool needsQuote;

  DateTime? dateForStage(OrderStage step) =>
      DateTime.tryParse(stageTimes[step.name] ?? '') ??
      (step == OrderStage.placed ? createdAt : null);

  Order withStage(OrderStage next) => Order(
    id,
    name,
    phone,
    address,
    items,
    total,
    createdAt,
    next,
    needsQuote,
    deliveryDate: deliveryDate,
    deliveryTime: deliveryTime,
    deliveryType: deliveryType,
    paymentType: paymentType,
    paymentStatus: paymentStatus,
    productIds: productIds,
    lineProductIds: lineProductIds,
    stageTimes: {
      ...stageTimes,
      next.name: DateTime.now().toUtc().toIso8601String(),
    },
  );

  factory Order.fromJson(Map<String, dynamic> json) => Order(
    json['id'] as String,
    json['name'] as String,
    json['phone'] as String,
    json['address'] as String,
    (json['items'] as List).cast<String>(),
    json['total'] as int,
    DateTime.parse(json['createdAt'] as String),
    OrderStage.values.byName(json['stage'] as String),
    json['needsQuote'] == true,
    deliveryDate: DateTime.tryParse(json['deliveryDate'] as String? ?? ''),
    deliveryTime: json['deliveryTime'] as String?,
    deliveryType: json['deliveryType'] as String? ?? 'delivery',
    paymentType: json['paymentType'] as String? ?? 'cash',
    paymentStatus: json['paymentStatus'] as String? ?? 'unpaid',
    productIds: json['lines'] == null
        ? ((json['productIds'] as List?) ?? []).cast<String>()
        : records(json['lines'])
              .map((line) => line['productId'] as String)
              .toSet()
              .toList(),
    lineProductIds: json['lines'] == null
        ? ((json['lineProductIds'] as List?) ?? []).cast<String>()
        : records(json['lines'])
              .map((line) => line['productId'] as String)
              .toList(),
    stageTimes: ((json['stageTimes'] as Map?) ?? {}).cast<String, String>(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'phone': phone,
    'address': address,
    'items': items,
    'total': total,
    'createdAt': createdAt.toIso8601String(),
    'stage': stage.name,
    'needsQuote': needsQuote,
    'deliveryDate': deliveryDate?.toIso8601String(),
    'deliveryTime': deliveryTime,
    'deliveryType': deliveryType,
    'paymentType': paymentType,
    'paymentStatus': paymentStatus,
    'productIds': productIds,
    'lineProductIds': lineProductIds,
    'stageTimes': stageTimes,
  };
}

class CartLine {
  const CartLine(
    this.productId,
    this.option,
    this.count,
    this.notes,
    this.fondant,
  );
  final String productId, option, notes;
  final int count;
  final bool fondant;
  CartLine withCount(int quantity) =>
      CartLine(productId, option, quantity, notes, fondant);
  String get key => jsonEncode([productId, option, notes, fondant]);

  factory CartLine.fromJson(Map<String, dynamic> json) => CartLine(
    json['productId'] as String,
    json['option'] as String,
    json['count'] as int,
    json['notes'] as String,
    json['fondant'] == true,
  );

  Map<String, dynamic> toJson() => {
    'productId': productId,
    'option': option,
    'count': count,
    'notes': notes,
    'fondant': fondant,
  };
}

class ShopStore extends ChangeNotifier {
  ShopStore._(this._db, this._sessionStorage);
  ShopStore.memory({this._sessionStorage}) : _db = LocalDatabase._(null, null) {
    catalog.addAll(starterCatalog);
  }
  final LocalDatabase _db;
  final FlutterSecureStorage? _sessionStorage;
  static const _savedSessionKey = 'wttb.customer.session.v1';
  String? _refreshToken;
  Future<void> _sessionStorageWrite = Future.value();
  Future<void>? _restoringSession;
  final catalog = <Product>[];
  final cart = <CartLine>[];
  final orders = <Order>[];
  final requests = <Map<String, String>>[];
  final policies = <String, String>{};
  BakeryApi? api;
  Map<String, dynamic>? account;
  Map<String, dynamic> report = {};
  List<Map<String, dynamic>> complaints = [],
      expenses = [],
      notifications = [],
      reviews = [];
  String? connectionError;
  Timer? _poll;
  String? _checkoutKey;
  int _sessionRevision = 0;
  int _syncRevision = 0;
  bool get connected => api != null;
  bool get isOwner => account?['role'] == 'owner';
  bool get canChangeServer => connected && kDebugMode;
  bool _fullRefresh = false;
  bool alertsEnabled = false;
  final _seenAlerts = <String>{};
  static const _alerts = MethodChannel('wttb/notifications');
  bool get supportsPhoneAlerts =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static const _defaultSupportEmail = 'wardatriestobake@gmail.com';
  String supportEmail = _defaultSupportEmail;
  String? _pinHash;
  String? _pinSalt;
  Future<void> _pending = Future.value();
  Object? saveError;

  static Future<ShopStore> open() async {
    final store = ShopStore._(
      await LocalDatabase.open(),
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android
          ? const FlutterSecureStorage()
          : null,
    );
    final data = await store._db.load();
    if (data == null) {
      store.catalog.addAll(starterCatalog);
    } else {
      final json = jsonDecode(data) as Map<String, dynamic>;
      final savedMenuRevision = (json['menuRevision'] as int?) ?? 0;
      final savedPhotoRevision = (json['photoRevision'] as int?) ?? 0;
      final catalogDefaults = {
        for (final item in starterCatalog) item.id: item,
      };
      for (final entry in records(json['catalog'])) {
        final id = entry['id'] as String;
        if (savedMenuRevision < 1) {
          final category = reassignedMenuCategories[id];
          if (category != null) entry['category'] = category.name;
          if (addedBestSellers.contains(id)) entry['featured'] = true;
        }
        if (savedMenuRevision < 2 &&
            listedCakePrices.containsKey(id) &&
            entry['customQuote'] == true &&
            entry['description'] == quotedDesignDescription) {
          final options = records(entry['options']);
          if (options.length == 1 &&
              options.single['label'] == 'Custom design' &&
              options.single['price'] == listedCakePrices[id]) {
            entry['customQuote'] = false;
            entry['description'] = listedDesignDescription;
          }
        }
        final pricedDefault = catalogDefaults[id];
        if (savedMenuRevision < 3 &&
            entry['customQuote'] == true &&
            records(entry['options'])
                .every((option) => option['price'] == null) &&
            pricedDefault != null &&
            !pricedDefault.customQuote &&
            pricedDefault.options.every((option) => option.price != null)) {
          entry['customQuote'] = false;
          entry['options'] = pricedDefault.options
              .map((option) => option.toJson())
              .toList();
          entry['description'] = pricedDefault.description;
        }
        final photo = savedPhotoRevision < 1 ? suppliedProductPhotos[id] : null;
        if (photo != null) entry['photo'] = photo;
        if (savedPhotoRevision < 2 &&
            id == 'nutty-choc-chip' &&
            entry['photo'] == 'nutty-choc-chip.jpg') {
          entry['photo'] = '';
        }
        final refined = refinedProductPhotos[id];
        if (savedPhotoRevision < 3 &&
            refined != null &&
            (entry['photo'] ?? '') == refined.previous) {
          entry['photo'] = refined.current;
        }
        store.catalog.add(Product.fromJson(entry));
      }
      store.catalog.addAll(
        starterCatalog.where(
          (item) =>
              newMenuProducts.any((addition) => addition.id == item.id) &&
              store.product(item.id) == null,
        ),
      );
      store.cart.addAll(
        (json['cart'] as List).map(
          (x) => CartLine.fromJson(x as Map<String, dynamic>),
        ),
      );
      store.orders.addAll(
        (json['orders'] as List).map(
          (x) => Order.fromJson(x as Map<String, dynamic>),
        ),
      );
      store.requests.addAll(
        ((json['requests'] as List?) ?? []).map(
          (x) => (x as Map).cast<String, String>(),
        ),
      );
      store.policies.addAll((json['policies'] as Map).cast<String, String>());
      final email = json['supportEmail'] as String?;
      if (email != null && email != 'support@wardatobake.com') {
        store.supportEmail = email;
      }
      store._pinHash = json['pinHash'] as String?;
      store._pinSalt = json['pinSalt'] as String?;
    }
    await store._db.save(store._encode(), store._sources());
    final savedServer = kDebugMode && BakeryApi.configured.isNotEmpty
        ? await SharedPreferencesAsync().getString('wttb.server.v1')
        : null;
    store.api = BakeryApi.fromConfiguration(savedServer);
    if (store.connected) {
      store.orders.clear();
      store.cart.clear();
      unawaited(store.restoreSession());
    }
    return store;
  }

  Future<void> restoreSession() async {
    final pending = _restoringSession ??= _restoreSession();
    try {
      await pending;
    } finally {
      if (identical(pending, _restoringSession)) _restoringSession = null;
    }
  }

  Future<void> _restoreSession() async {
    final remote = api;
    final storage = _sessionStorage;
    final revision = _sessionRevision;
    if (remote == null || account != null) return;
    if (storage != null && remote.canRememberSession) {
      try {
        await _sessionStorageWrite;
        final raw = await storage.read(key: _savedSessionKey);
        if (!identical(api, remote) || revision != _sessionRevision) return;
        final saved = raw == null ? null : jsonDecode(raw);
        if (saved is Map &&
            saved['server'] == remote.base.toString() &&
            saved['refreshToken'] is String) {
          final refreshToken = saved['refreshToken'] as String;
          _refreshToken = refreshToken;
          final session = await remote.request(
            'POST',
            'auth/refresh',
            body: {'refreshToken': refreshToken},
          );
          if (!identical(api, remote) || revision != _sessionRevision) return;
          await _startSession(
            remote,
            session,
            refreshToken: refreshToken,
            save: false,
          );
          return;
        }
      } on BakeryApiError catch (error) {
        if (!identical(api, remote) || revision != _sessionRevision) return;
        if (error.status == 401) {
          _refreshToken = null;
          await _writeSession(remote, null);
        } else {
          connectionError = 'Couldn’t restore your sign-in. Retry when the bakery server is reachable.';
          notifyListeners();
          return;
        }
      } on FormatException {
        await _writeSession(remote, null);
      } on PlatformException {
        // A device may invalidate its encryption keys. A fresh sign-in still works.
      } on MissingPluginException {
        // Browsers and tests without secure storage use an in-memory session.
      }
    }
    if (identical(api, remote) && revision == _sessionRevision) {
      await refreshRemote();
    }
  }

  Future<void> _writeSession(BakeryApi remote, String? refreshToken) {
    final storage = _sessionStorage;
    if (storage == null) return Future.value();
    return _sessionStorageWrite = _sessionStorageWrite.then((_) async {
      try {
        if (refreshToken == null) {
          await storage.delete(key: _savedSessionKey);
        } else {
          await storage.write(
            key: _savedSessionKey,
            value: jsonEncode({
              'server': remote.base.toString(),
              'refreshToken': refreshToken,
            }),
          );
        }
      } on PlatformException {
        // Use the current session in memory if encrypted storage is unavailable.
      } on MissingPluginException {
        // Use the current session in memory when there is no storage plugin.
      }
    });
  }

  Future<void> refreshRemote({bool quiet = false}) async {
    final remote = api;
    if (remote == null || (quiet && _fullRefresh)) return;
    final revision = _sessionRevision;
    final sync = ++_syncRevision;
    if (!quiet) _fullRefresh = true;
    try {
      final results = await Future.wait([
        if (!quiet) remote.request('GET', 'shop'),
        if (account != null) remote.request('GET', 'session'),
      ]);
      if (_sessionRevision != revision || _syncRevision != sync) return;
      if (!quiet) {
        final shop = results.first;
        catalog
          ..clear()
          ..addAll(records(shop['products']).map(Product.fromJson));
        reviews = records(shop['reviews']);
        supportEmail = shop['supportEmail'] as String;
      }
      if (account != null) {
        final session = results.last;
        account = session['user'] as Map<String, dynamic>;
        orders
          ..clear()
          ..addAll(records(session['orders']).map(Order.fromJson));
        complaints = records(session['complaints']);
        expenses = records(session['expenses']);
        notifications = records(session['notifications']);
        unawaited(_displayAlerts());
        report = session['report'] as Map<String, dynamic>? ?? {};
        if (isOwner) {
          policies
            ..clear()
            ..addAll(
              ((session['policies'] as Map?) ?? {}).cast<String, String>(),
            );
        }
      }
      connectionError = null;
      notifyListeners();
    } on BakeryApiError catch (error) {
      if (_sessionRevision != revision || _syncRevision != sync) return;
      if (error.status == 401) {
        unawaited(signOut());
      }
      if (!quiet) {
        connectionError = error.message;
        notifyListeners();
      }
    } finally {
      if (!quiet && _syncRevision == sync) _fullRefresh = false;
    }
  }

  Future<void> changeServer(String address) async {
    if (!canChangeServer) return;
    final updated = BakeryApi.fromConfiguration(address.trim())!;
    final previous = api;
    await signOut(reload: false);
    previous?.close();
    api = updated;
    reviews = [];
    await SharedPreferencesAsync().setString('wttb.server.v1', address.trim());
    notifyListeners();
    await refreshRemote();
  }

  Future<void> signIn(
    String address,
    String password, {
    required bool owner,
    String? name,
    String? contact,
  }) async {
    final remote = api!;
    final revision = _sessionRevision;
    final response = await remote.request(
      'POST',
      name == null ? 'auth/login' : 'auth/signup',
      body: {
        'email': address,
        'password': password,
        'name': ?name,
        'phone': ?contact,
        if (!owner && _sessionStorage != null && remote.canRememberSession)
          'rememberSession': true,
      },
    );
    final user = response['user'] as Map<String, dynamic>;
    if ((user['role'] == 'owner') != owner) {
      throw BakeryApiError(
        owner
            ? 'Sign in with your bakery owner account.'
            : 'Use the WTTB owner website for this account.',
      );
    }
    if (revision != _sessionRevision || !identical(api, remote)) return;
    await _startSession(
      remote,
      response,
      refreshToken: response['refreshToken'] as String?,
    );
  }

  Future<void> signInGoogle(String idToken, {String? password}) async {
    final remote = api!;
    final revision = _sessionRevision;
    final response = await remote.request(
      'POST',
      'auth/google',
      body: {
        'idToken': idToken,
        'password': ?password,
        if (_sessionStorage != null && remote.canRememberSession)
          'rememberSession': true,
      },
    );
    if (revision != _sessionRevision || !identical(api, remote)) return;
    await _startSession(
      remote,
      response,
      refreshToken: response['refreshToken'] as String?,
    );
  }

  Future<void> _startSession(
    BakeryApi remote,
    Map<String, dynamic> response, {
    String? refreshToken,
    bool save = true,
  }) async {
    if (!identical(api, remote)) return;
    _sessionRevision++;
    remote.token = response['token'] as String;
    account = response['user'] as Map<String, dynamic>;
    _refreshToken = refreshToken;
    Future<String>? pendingRefresh;
    remote.refreshAccessToken = refreshToken == null
        ? null
        : () async {
            final pending = pendingRefresh ??= remote
                .request(
                  'POST',
                  'auth/refresh',
                  body: {'refreshToken': refreshToken},
                )
                .then((response) => response['token'] as String);
            try {
              return await pending;
            } finally {
              if (identical(pending, pendingRefresh)) pendingRefresh = null;
            }
          };
    _poll?.cancel();
    _poll = Timer.periodic(
      const Duration(seconds: 12),
      (_) => unawaited(refreshRemote(quiet: true)),
    );
    notifyListeners();
    if (save) await _writeSession(remote, refreshToken);
    await refreshRemote();
  }

  Future<void> signOut({bool reload = true}) async {
    final remote = api;
    final refreshToken = _refreshToken;
    _sessionRevision++;
    _syncRevision++;
    _fullRefresh = false;
    _refreshToken = null;
    remote?.token = null;
    remote?.refreshAccessToken = null;
    _poll?.cancel();
    account = null;
    cart.clear();
    _checkoutKey = null;
    orders.clear();
    complaints = [];
    expenses = [];
    notifications = [];
    _seenAlerts.clear();
    report = {};
    policies.clear();
    notifyListeners();
    if (remote != null) {
      final revision = _sessionRevision;
      await _writeSession(remote, null);
      if (refreshToken != null) {
        try {
          await remote.request(
            'POST',
            'auth/logout',
            body: {'refreshToken': refreshToken},
          );
        } on BakeryApiError {
          // Local sign-out still completes while the server is unreachable.
        }
      }
      if (reload && revision == _sessionRevision && identical(api, remote)) {
        unawaited(refreshRemote());
      }
    }
  }

  Future<Map<String, dynamic>> remoteAction(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool shop = false,
  }) async {
    final remote = api!;
    final revision = _sessionRevision;
    try {
      final result = await remote.request(method, path, body: body);
      await refreshRemote(quiet: !shop);
      return result;
    } on BakeryApiError catch (error) {
      if (error.status == 401 &&
          revision == _sessionRevision &&
          identical(api, remote)) {
        unawaited(signOut());
      }
      rethrow;
    }
  }

  Future<bool> enableAlerts() async {
    if (!supportsPhoneAlerts) return false;
    try {
      alertsEnabled = await _alerts.invokeMethod<bool>('enable') ?? false;
    } on PlatformException {
      alertsEnabled = false;
    } on MissingPluginException {
      alertsEnabled = false;
    }
    _seenAlerts.addAll(notifications.map((item) => item['id'] as String));
    notifyListeners();
    return alertsEnabled;
  }

  Future<void> _displayAlerts() async {
    final entries = notifications
        .where(
          (item) =>
              _seenAlerts.add(item['id'] as String) && item['seen'] != true,
        )
        .toList();
    if (!alertsEnabled || !supportsPhoneAlerts) return;
    for (final item in entries.reversed) {
      try {
        final event = item['event'];
        await _alerts.invokeMethod<bool>('show', {
          'id': item['id'],
          'title': event == null ? 'WTTB update' : item['title'],
          'message': event == null ? item['title'] : item['message'],
          'event': event,
        });
      } on PlatformException {
        return;
      } on MissingPluginException {
        return;
      }
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    api?.close();
    super.dispose();
  }

  Product? product(String id) =>
      catalog.where((item) => item.id == id).firstOrNull;
  ProductOption? option(CartLine line) =>
      product(line.productId)?.options
          .where((item) => item.label == line.option)
          .firstOrNull;

  Iterable<Product> inCategory(Category category) => catalog.where(
    (item) =>
        item.active &&
        (category == Category.favourites
            ? item.featured
            : item.category == category),
  );

  int get cartCount => cart.fold(0, (value, item) => value + item.count);
  int lineTotal(CartLine line) {
    final price = option(line)?.price;
    if (price == null || product(line.productId)?.customQuote == true) return 0;
    return (price + (line.fondant ? 150 : 0)) * line.count;
  }

  int get total => cart.fold(0, (value, line) => value + lineTotal(line));

  bool isQuote(CartLine line) =>
      option(line)?.price == null ||
      product(line.productId)?.customQuote == true;

  String? add(CartLine line) {
    final item = product(line.productId);
    if (item == null || !item.active || option(line) == null) {
      return 'This option is unavailable.';
    }
    final existingCount = cart
        .where((x) => x.productId == line.productId)
        .fold(0, (value, entry) => value + entry.count);
    if (item.stock != null && existingCount + line.count > item.stock!) {
      return 'Only ${item.stock} currently available.';
    }
    final index = cart.indexWhere((entry) => entry.key == line.key);
    if (index < 0) {
      cart.add(line);
    } else {
      cart[index] = line.withCount(cart[index].count + line.count);
    }
    _checkoutKey = null;
    _save();
    return null;
  }

  void decrease(CartLine line) {
    final index = cart.indexWhere((entry) => entry.key == line.key);
    if (index < 0) return;
    if (cart[index].count == 1) {
      cart.removeAt(index);
    } else {
      cart[index] = cart[index].withCount(cart[index].count - 1);
    }
    _checkoutKey = null;
    _save();
  }

  String? get cartProblem {
    if (cart.isEmpty) return 'Your bag is empty.';
    var sundaes = 0;
    final quantities = <String, int>{};
    for (final line in cart) {
      final item = product(line.productId);
      if (item == null || !item.active || option(line) == null) {
        return 'Remove the unavailable item before placing your order.';
      }
      if (item.sundae) sundaes += line.count;
      final count = quantities.update(
        item.id,
        (value) => value + line.count,
        ifAbsent: () => line.count,
      );
      if (item.stock != null && count > item.stock!) {
        return '${item.name} has only ${item.stock} available.';
      }
    }
    if (sundaes == 1) {
      return 'Sundaes have a minimum of two. You can mix flavours.';
    }
    return null;
  }

  bool get weekdayDelivery => cart.any((line) {
    final category = product(line.productId)?.category;
    return category == Category.classics || category == Category.cookies;
  });

  Future<Order> placeOrder(
    String name,
    String phone,
    String address,
    DateTime date, {
    String? time,
    String deliveryType = 'delivery',
    String paymentType = 'cash',
  }) async {
    final problem = cartProblem;
    if (problem != null) throw StateError(problem);
    if (deliveryType == 'delivery' &&
        weekdayDelivery &&
        date.weekday > DateTime.thursday) {
      throw StateError(
        'Choose Monday through Thursday for cookies and classic cakes.',
      );
    }
    if (connected) {
      if (account == null) throw StateError('Sign in to place your order.');
      final orderKey = _checkoutKey ??=
          '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
      final order = Order.fromJson(
        await api!.request(
          'POST',
          'orders',
          headers: {'Idempotency-Key': orderKey},
          body: {
            'name': name,
            'phone': phone,
            'address': address,
            'deliveryDate': dateKey(date),
            'deliveryTime': time,
            'deliveryType': deliveryType,
            'paymentType': paymentType,
            'lines': cart.map((line) => line.toJson()).toList(),
          },
        ),
      );
      cart.clear();
      _checkoutKey = null;
      orders.removeWhere((item) => item.id == order.id);
      orders.insert(0, order);
      notifyListeners();
      await refreshRemote();
      return order;
    }
    final now = DateTime.now();
    final order = Order(
      'WTTB-${now.microsecondsSinceEpoch.toRadixString(36).toUpperCase()}',
      name,
      phone,
      address,
      [
        for (final line in cart)
          '${line.count} × ${product(line.productId)!.name} · ${line.option}'
              '${line.fondant ? ' · Fondant lettering' : ''}'
              '${line.notes.isEmpty ? '' : ' · ${line.notes}'}',
      ],
      total,
      now,
      OrderStage.placed,
      cart.any(isQuote),
      deliveryDate: date,
      deliveryTime: time,
      deliveryType: deliveryType,
      paymentType: paymentType,
      productIds: cart.map((line) => line.productId).toSet().toList(),
      lineProductIds: cart.map((line) => line.productId).toList(),
    );
    final beforeCatalog = List<Product>.of(catalog);
    final beforeCart = List<CartLine>.of(cart);
    for (final line in cart) {
      final index = catalog.indexWhere((item) => item.id == line.productId);
      final item = catalog[index];
      if (item.stock != null && !isQuote(line)) {
        catalog[index] = item.withStock(item.stock! - line.count);
      }
    }
    orders.insert(0, order);
    cart.clear();
    try {
      await _save(critical: true);
    } catch (_) {
      catalog
        ..clear()
        ..addAll(beforeCatalog);
      cart
        ..clear()
        ..addAll(beforeCart);
      orders.remove(order);
      notifyListeners();
      rethrow;
    }
    return order;
  }

  Future<void> updateStage(Order order, OrderStage stage) async {
    if (connected) {
      await remoteAction(
        'PUT',
        'orders/${order.id}',
        body: {'stage': stage.name},
        shop: true,
      );
      return;
    }
    final index = orders.indexWhere((item) => item.id == order.id);
    if (index < 0 || orders[index].stage == stage) return;
    orders[index] = orders[index].withStage(stage);
    _save();
  }

  Future<void> editProduct(Product item) async {
    final index = catalog.indexWhere((entry) => entry.id == item.id);
    if (connected) {
      await remoteAction(
        index < 0 ? 'POST' : 'PUT',
        index < 0 ? 'products' : 'products/${item.id}',
        body: item.toJson(),
        shop: true,
      );
      return;
    }
    if (index < 0) {
      catalog.add(item);
    } else {
      catalog[index] = item;
    }
    _save();
  }

  Future<void> editSupport(
    String email,
    Map<String, String> updatedPolicies,
  ) async {
    if (connected) {
      await remoteAction(
        'PUT',
        'support',
        body: {'email': email, 'policies': updatedPolicies},
        shop: true,
      );
      return;
    }
    supportEmail = email;
    policies
      ..clear()
      ..addAll(updatedPolicies);
    _save();
  }

  Future<void> saveRequest(String subject, String body) async {
    final request = {
      'subject': subject,
      'body': body,
      'date': DateTime.now().toIso8601String(),
    };
    requests.insert(0, request);
    try {
      await _save(critical: true);
    } catch (_) {
      requests.remove(request);
      notifyListeners();
      rethrow;
    }
  }

  bool get hasPin => _pinHash != null;
  String _hash(String pin, String salt) =>
      sha256.convert(utf8.encode('$salt:$pin')).toString();

  void setPin(String pin) {
    final random = Random.secure();
    _pinSalt = List.generate(
      24,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    _pinHash = _hash(pin, _pinSalt!);
    _save();
  }

  bool checkPin(String pin) =>
      _pinSalt != null && _pinHash == _hash(pin, _pinSalt!);

  Future<Map<String, String>> knowledge() async {
    await _pending;
    return _db.knowledge(_sources());
  }

  Map<String, String> _sources() => {
    'Order stages':
        'Orders move from Placed to Preparing to Out for delivery to Delivered. '
        'Use Orders or ask for the latest update on an order.',
    'How to place an order':
        'Open Shop, choose a category and select a product. Pick a size or pack, '
        'add it to the bag, then enter your contact and delivery details at checkout.',
    'Custom cake requests':
        'Use the custom cake form for a new design. Share the occasion, date, '
        'size or servings, flavour, colours and cake message so the owner can reply with a quote.',
    'Policy · Delivery schedule':
        'Cookies and Classic Cakes are delivered Monday through '
        'Thursday. Customized cakes are available throughout the week.',
    'Policy · Damaged cakes':
        'Ask whether the cake arrived damaged or was damaged after '
        'delivery. Ask if the customer would like the bakery to fix it, then refer the '
        'request to the owner for review.',
    'Specials menu rules':
        'Sundaes have a minimum of two. You can mix vanilla and chocolate. '
        'Fondant lettering for brownies is Rs 150 per pack. The supplied menu lists no discounts.',
    'Bakery support': 'You can email the bakery at $supportEmail.',
    for (final item in catalog.where((item) => item.active))
      item.name:
          '${item.description} '
          '${item.options.map((option) => option.price == null ? option.label : '${option.label}: ${money(option.price!)}').join(' · ')}.'
          '${item.customQuote && item.startingPrice != null ? ' Prices shown are starting prices.' : ''}'
          '${item.stock == 0 ? ' Currently sold out.' : ''}',
    for (final entry in policies.entries) 'Policy · ${entry.key}': entry.value,
  };

  String _encode() => jsonEncode({
    'menuRevision': menuRevision,
    'photoRevision': photoRevision,
    'catalog': catalog.map((item) => item.toJson()).toList(),
    'cart': cart.map((item) => item.toJson()).toList(),
    'orders': orders.map((item) => item.toJson()).toList(),
    'requests': requests,
    'policies': policies,
    'supportEmail': supportEmail,
    'pinHash': _pinHash,
    'pinSalt': _pinSalt,
  });

  Future<void> _save({bool critical = false}) {
    if (connected) {
      notifyListeners();
      return Future.value();
    }
    final snapshot = _encode();
    final sources = _sources();
    final write = _pending.then((_) => _db.save(snapshot, sources));
    _pending = write.then<void>(
      (_) {
        if (saveError != null) {
          saveError = null;
          notifyListeners();
        }
      },
      onError: (Object error) {
        saveError = error;
        notifyListeners();
      },
    );
    notifyListeners();
    return critical ? write : _pending;
  }
}
