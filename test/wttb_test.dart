import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wttbapp/bakery_api.dart';
import 'package:wttbapp/catalog.dart';
import 'package:wttbapp/checkout.dart';
import 'package:wttbapp/design.dart';
import 'package:wttbapp/main.dart';
import 'package:wttbapp/store.dart';
import 'package:wttbapp/support.dart';
import 'package:wttbapp/support_page.dart';

void main() {
  test('a customer session restores after restart, renews once, and clears on sign-out', () async {
    FlutterSecureStorage.setMockInitialValues({});
    const storage = FlutterSecureStorage();
    const user = {
      'id': 'demo-customer',
      'role': 'customer',
      'name': 'Demo Customer',
    };
    var refreshes = 0;
    var revoked = false;
    var offline = false;
    var expired = false;

    ShopStore openStore() => ShopStore.memory(sessionStorage: storage)
      ..api = BakeryApi(
        Uri.parse('https://bakery.example'),
        client: MockClient((request) async {
          http.Response json(Object value, [int status = 200]) =>
              http.Response(jsonEncode(value), status);
          switch (request.url.path) {
            case '/api/auth/login':
              expect(jsonDecode(request.body)['rememberSession'], true);
              return json({
                'user': user,
                'token': 'access-login',
                'refreshToken': 'test-persistent-token',
              });
            case '/api/auth/refresh':
              expect(
                jsonDecode(request.body)['refreshToken'],
                'test-persistent-token',
              );
              expect(request.headers['authorization'], isNull);
              if (offline) return json({'error': 'Server unavailable'}, 503);
              refreshes++;
              return json({'user': user, 'token': 'access-$refreshes'});
            case '/api/auth/logout':
              expect(
                jsonDecode(request.body)['refreshToken'],
                'test-persistent-token',
              );
              revoked = true;
              return http.Response('', 204);
            case '/api/shop':
              return json({'supportEmail': 'bakery@example.test'});
            case '/api/session':
              if (expired &&
                  request.headers['authorization'] == 'Bearer access-1') {
                return json({'error': 'Expired'}, 401);
              }
              return json({'user': user});
            default:
              throw StateError('Unexpected ${request.url.path}');
          }
        }),
      );

    final first = openStore();
    await first.signIn('demo@example.test', 'TestPassword1', owner: false);
    first.dispose();
    final reopened = openStore();
    addTearDown(reopened.dispose);
    offline = true;
    await reopened.restoreSession();
    expect(reopened.account, isNull);
    offline = false;
    await reopened.restoreSession();
    expect(reopened.account?['id'], 'demo-customer');
    expect(refreshes, 1);

    expired = true;
    await Future.wait([
      reopened.api!.request('GET', 'session'),
      reopened.api!.request('GET', 'session'),
    ]);
    expect(refreshes, 2);
    await reopened.signOut(reload: false);
    expect(revoked, true);
    expect(await storage.readAll(), isEmpty);
    final signedOut = openStore();
    addTearDown(signedOut.dispose);
    await signedOut.restoreSession();
    expect(signedOut.account, isNull);
  });

  testWidgets(
    'assistant refusal offers a bakery contact form with the question',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final shop = ShopStore.memory();
      addTearDown(shop.dispose);
      shop.api = BakeryApi(
        Uri.parse('https://bakery.example'),
        client: MockClient((request) async {
          expect(request.url.path, '/api/ai/chat');
          return http.Response(
            jsonEncode({
              'text': "I'm sorry, but I can't assist with that.\n\nCookies are delivered Monday through Thursday.",
              'sources': ['Delivery schedule'],
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ShopScope(
            shop: shop,
            child: const Scaffold(body: SupportView()),
          ),
          builder: (context, child) => ShopScope(shop: shop, child: child!),
        ),
      );
      const question = 'Can I change the pickup to delivery?';
      await tester.enterText(find.byType(TextField), question);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      final contact = find.text('Contact bakery');
      expect(contact, findsOneWidget);
      expect(find.textContaining('Monday through Thursday'), findsNothing);
      await tester.ensureVisible(contact);
      await tester.tap(contact);
      await tester.pumpAndSettle();
      expect(find.byType(SupportRequestPage), findsOneWidget);
      expect(find.text(question), findsOneWidget);
    },
  );

  testWidgets('product cards add directly or ask for a size before adding', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    SharedPreferences.setMockInitialValues({});
    final shop = ShopStore.memory();
    addTearDown(shop.dispose);
    await tester.pumpWidget(
      WttbApp(initialOpening: Future.value(shop), initialShop: shop),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Shop'));
    await tester.pumpAndSettle();

    Future<void> quickAdd(String product) async {
      final search = find.byType(TextField);
      await tester.ensureVisible(search);
      await tester.enterText(search, product);
      await tester.pumpAndSettle();
      final button = find.byTooltip('Quick add $product to cart');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await quickAdd('Bento Gift Box');
    expect(shop.cart.single.option, 'Gift box');
    expect(find.byType(ProductPage), findsNothing);

    await quickAdd('Chocolate Ganache Cake');
    expect(shop.cartCount, 1);
    await tester.tap(find.textContaining('2 lb ·'));
    await tester.pumpAndSettle();
    expect(shop.cartCount, 2);
    expect(shop.cart.last.option, '2 lb');
    expect(find.byType(ProductPage), findsNothing);

    await tester.tap(find.byType(BakeryHomeLogo));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the custom cake form copies its Instagram DM draft', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 1050));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final messenger = tester.binding.defaultBinaryMessenger;
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    String? copied;
    String? opened;
    var canOpen = true;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(launcher, (call) async {
      expect(copied, isNotNull);
      opened = (call.arguments as Map)['url'] as String;
      return canOpen;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(launcher, null);
    });
    final shop = ShopStore.memory();
    addTearDown(shop.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ShopScope(
          shop: shop,
          child: const CustomCakePage(notes: 'Please write Happy Birthday.'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Send request'), findsNothing);
    for (final (label, value) in const [
      ('Occasion', 'Birthday'),
      ('Size or number of servings', '10 servings'),
      ('Flavour', 'Chocolate'),
      ('Colours, design and cake message', 'Green icing'),
    ]) {
      await tester.enterText(find.widgetWithText(TextFormField, label), value);
    }
    await tester.tap(find.text('Choose the date you need the cake'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final openButton = find.text('Copy request & open Instagram');
    await tester.ensureVisible(openButton);
    await tester.tap(openButton);
    await tester.pumpAndSettle();
    expect(opened, 'https://ig.me/m/wardatriestobake');
    expect(copied, contains('Occasion: Birthday'));
    expect(copied, contains('Needed on: '));
    expect(copied, contains('Size or servings: 10 servings'));
    expect(copied, contains('Flavour: Chocolate'));
    expect(copied, contains('Green icing'));
    expect(copied, contains('Notes: Please write Happy Birthday.'));

    canOpen = false;
    await tester.tap(openButton);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Request copied. Open Instagram and message @wardatriestobake.',
      ),
      findsOneWidget,
    );
    expect(find.text(copied!), findsOneWidget);
  });

  testWidgets(
    'customer account and order tracking show profile and order details',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 980));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      SharedPreferences.setMockInitialValues({});
      final shop = ShopStore.memory();
      addTearDown(shop.dispose);
      expect(
        shop.add(
          const CartLine(
            'birthday-cake',
            'Custom design',
            1,
            'Write Happy Birthday',
            false,
          ),
        ),
        isNull,
      );
      expect(shop.cartProblem, isNull);
      final order = await shop.placeOrder(
        'Redmi Tester',
        '03000000000',
        'Demo address',
        DateTime(2026, 12, 15),
      );
      await shop.updateStage(order, OrderStage.confirmed);
      final savedOrder = Order.fromJson(shop.orders.single.toJson());
      expect(savedOrder.lineProductIds, ['birthday-cake']);
      expect(savedOrder.dateForStage(OrderStage.confirmed), isNotNull);
      expect(savedOrder.dateForStage(OrderStage.delivered), isNull);

      shop.api = BakeryApi(Uri.parse('https://bakery.example'));
      shop.account = {
        'id': 'test-customer',
        'name': 'Redmi Tester',
        'role': 'customer',
        'email': 'redmi@example.test',
        'phone': '03000000000',
        'addresses': ['Demo address'],
        'hasPassword': false,
      };
      await tester.pumpWidget(
        WttbApp(initialOpening: Future.value(shop), initialShop: shop),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      expect(find.text('R'), findsWidgets);
      expect(find.text('redmi@example.test'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      await tester.tap(find.text('Edit profile'));
      await tester.pumpAndSettle();
      expect(find.text('Save profile'), findsOneWidget);
      await tester.tap(find.text('Track order'));
      await tester.pumpAndSettle();
      expect(find.text('Birthday Cake'), findsOneWidget);
      await tester.tap(find.text('Order #${order.id}'));
      await tester.pumpAndSettle();
      expect(find.text('Received'), findsOneWidget);
      expect(find.textContaining('Write Happy Birthday'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is AssetPhoto && widget.photo == 'birthday-cake.jpg',
        ),
        findsOneWidget,
      );

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => OrderPage(order.id, justPlaced: true),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BakeryHomeLogo));
      await tester.pumpAndSettle();
      expect(find.text('Baked for sweet occasions'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('appearance follows the phone and remembers a manual choice', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final shop = ShopStore.memory();
    addTearDown(shop.dispose);
    shop.add(const CartLine('brownies', 'Pack of 3', 1, '', false));
    final opening = Future.value(shop);

    Future<void> openApp() async {
      await tester.pumpWidget(
        WttbApp(initialOpening: opening, initialShop: shop),
      );
      await tester.pumpAndSettle();
    }

    Brightness appearance() =>
        Theme.of(tester.element(find.byType(Storefront))).brightness;

    Future<void> select(String label) async {
      await tester.tap(find.byTooltip('Appearance'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.text(label),
          matching: find.byType(CheckedPopupMenuItem<ThemeMode>),
        ),
      );
      await tester.pumpAndSettle();
    }

    await openApp();
    expect(appearance(), Brightness.dark);
    expect(find.byTooltip('Owner dashboard'), findsNothing);
    await select('Light');
    expect(appearance(), Brightness.light);

    SharedPreferences.resetStatic();
    await tester.pumpWidget(const SizedBox.shrink());
    await openApp();
    expect(appearance(), Brightness.light);
    await select('Follow phone setting');
    expect(appearance(), Brightness.dark);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(appearance(), Brightness.light);
    await select('Dark');
    expect(appearance(), Brightness.dark);

    await tester.tap(find.byTooltip('Shopping bag'));
    await tester.pumpAndSettle();
    expect(find.text('Your bag'), findsOneWidget);
    await tester.tap(find.text('Continue to checkout'));
    await tester.pumpAndSettle();
    final checkoutTitle = find.text('Checkout');
    expect(checkoutTitle, findsOneWidget);
    expect(Theme.of(tester.element(checkoutTitle)).brightness, Brightness.dark);
    await tester.tap(find.byType(BakeryHomeLogo));
    await tester.pumpAndSettle();
    final navigation = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(navigation.selectedIndex, 0);
    expect(
      tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
      false,
    );
    expect(shop.cartCount, 1);
    expect(tester.takeException(), isNull);
  });

  test(
    'customer and owner sign-in reject the other role before opening a session',
    () async {
      final shop = ShopStore.memory();
      addTearDown(shop.dispose);
      var role = 'owner';
      final api = BakeryApi(
        Uri.parse('https://bakery.example'),
        client: MockClient((request) async {
          expect(request.url.path, '/api/auth/login');
          return http.Response(
            jsonEncode({
              'token': 'unused',
              'user': {'role': role},
            }),
            200,
          );
        }),
      );
      shop.api = api;

      await expectLater(
        shop.signIn('bakery@example.test', 'DemoPassword1', owner: false),
        throwsA(isA<BakeryApiError>()),
      );
      role = 'customer';
      await expectLater(
        shop.signIn('customer@example.test', 'DemoPassword1', owner: true),
        throwsA(isA<BakeryApiError>()),
      );
      expect(shop.account, isNull);
      expect(api.token, isNull);
    },
  );

  test(
    'sundae minimum applies across flavours and checkout records the subtotal',
    () async {
      final shop = ShopStore.memory();
      expect(
        shop.add(
          const CartLine('vanilla-sundae', 'Single sundae', 1, '', false),
        ),
        isNull,
      );
      expect(shop.cartProblem, contains('minimum of two'));
      expect(
        shop.add(
          const CartLine('chocolate-sundae', 'Single sundae', 1, '', false),
        ),
        isNull,
      );
      expect(shop.cartProblem, isNull);
      final order = await shop.placeOrder(
        'Demo Customer',
        '03000000000',
        'Demo address',
        DateTime(2026, 12, 15),
      );
      expect(order.total, 550);
      expect(shop.cart, isEmpty);
      expect(shop.orders.single.stage, OrderStage.placed);
    },
  );

  test(
    'classic cake delivery and inventory rules are enforced on checkout',
    () async {
      final shop = ShopStore.memory();
      shop.editProduct(shop.product('chocolate-ganache')!.withStock(1));
      const cake = CartLine('chocolate-ganache', '2 lb', 1, '', false);
      expect(shop.add(cake), isNull);
      expect(shop.add(cake), contains('Only 1'));
      await expectLater(
        shop.placeOrder(
          'Demo',
          '03000000000',
          'Demo address',
          DateTime(2026, 12, 18),
        ),
        throwsA(isA<StateError>()),
      );
      final order = await shop.placeOrder(
        'Demo',
        '03000000000',
        'Demo address',
        DateTime(2026, 12, 15),
      );
      expect(order.total, 3000);
      expect(shop.product('chocolate-ganache')!.soldOut, isTrue);
    },
  );

  test(
    'assistant reads menu, owner policies and current order state',
    () async {
      final shop = ShopStore.memory();
      final assistant = BakerySupport(shop);
      expect(
        (await assistant.answer('Can you ship to Canada?')).needsHelp,
        isTrue,
      );
      expect(
        (await assistant.answer('What is the price of Chocolate Ganache Cake?'))
            .text,
        contains('3,000'),
      );
      expect(
        (await assistant.answer('What days do you deliver?')).text,
        contains('Monday through Thursday'),
      );
      expect(
        (await assistant.answer('How to order a customized cake?')).text,
        contains('for a quote'),
      );
      final damaged = await assistant.answer('I received a damaged cake');
      expect(damaged.text, contains('fix it'));
      expect(damaged.needsHelp, isTrue);
      shop.editSupport('bakery@example.com', {
        'Cancellation': 'Contact the bakery before preparation begins.',
      });
      expect(
        (await assistant.answer('Cancellation')).text,
        contains('before preparation'),
      );
      shop.add(const CartLine('brownies', 'Pack of 3', 1, '', true));
      final order = await shop.placeOrder(
        'Demo',
        '03000000000',
        'Demo address',
        DateTime(2026, 12, 15),
        time: '15:00',
      );
      expect(order.total, 600);
      final arrival = await assistant.answer('when will i recieve my order');
      expect(arrival.text, contains('Requested delivery: 2026-12-15 at 15:00'));
      expect(arrival.orderReference, order.id);
      expect(arrival.recommendations, isEmpty);
      shop.updateStage(order, OrderStage.delivery);
      final tracking = await assistant.answer('Where is my order?');
      expect(tracking.text, contains('Out for delivery'));
      expect(tracking.sources, ['Your order record']);
      final followUp = await assistant.answer(
        'When will it arrive?',
        orderReference: arrival.orderReference,
      );
      expect(followUp.orderReference, order.id);
      expect(followUp.text, contains('Out for delivery'));
      expect(
        (await assistant.answer('Can I talk to a human?')).text,
        contains('@wardatriestobake'),
      );
    },
  );

  testWidgets('home links to categories, tracking and the bakery assistant', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final shop = ShopStore.memory();
    expect(
      shop.inCategory(Category.classics).map((item) => item.name),
      containsAll([
        'Oreo Cake',
        'Caramel Cupcakes',
        'Classic Chocolate Cupcakes',
      ]),
    );
    expect(shop.inCategory(Category.brownies).single.name, 'Fudge Brownies');
    expect(shop.inCategory(Category.gifts).single.name, 'Bento Gift Box');
    expect(
      shop.inCategory(Category.specials).map((item) => item.name),
      unorderedEquals([
        'Chocolate Sundae',
        'Vanilla Sundae',
        'Choco Heaven Tub',
      ]),
    );
    expect(
      shop.inCategory(Category.favourites).map((item) => item.name),
      containsAll([
        'Cupcake Bouquet',
        'Pineapple Cake',
        'Pistachio Cake',
        'Classic Chocolate Chip',
      ]),
    );
    shop.add(const CartLine('brownies', 'Pack of 3', 1, '', false));
    final order = await shop.placeOrder(
      'Demo',
      '03000000000',
      'Demo address',
      DateTime(2026, 12, 15),
    );
    final reduceMotion = ValueNotifier(false);
    addTearDown(reduceMotion.dispose);
    await tester.pumpWidget(
      ShopScope(
        shop: shop,
        child: MaterialApp(
          theme: bakeryTheme(),
          builder: (context, child) => ValueListenableBuilder(
            valueListenable: reduceMotion,
            builder: (context, disabled, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(disableAnimations: disabled),
              child: child!,
            ),
            child: child,
          ),
          home: const Storefront(),
        ),
      ),
    );
    final welcomePhoto = find.byKey(
      const ValueKey('banner-chocolate-cake.jpg'),
    );
    final bannerSize = tester.getSize(welcomePhoto);
    expect(bannerSize.width, 390);
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Important notice'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 650));
    expect(find.byKey(const ValueKey('banner1.jpg')), findsOneWidget);
    expect(find.byKey(const ValueKey('wedding-cake.jpg')), findsNothing);
    expect(find.byKey(const ValueKey('banner3.jpg')), findsNothing);
    reduceMotion.value = true;
    await tester.pumpAndSettle();
    expect(find.byTooltip('Show photo 4 of 4'), findsNothing);
    await tester.fling(
      find.text('Baked for sweet occasions'),
      const Offset(-180, 0),
      400,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('banner4.jpg')), findsOneWidget);
    expect(find.byTooltip('Contact on Instagram'), findsOneWidget);
    await tester.tap(find.textContaining('Important notice'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Cookies & Classic Cakes deliver Mon–Thu.'),
      findsWidgets,
    );
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final classicCakes = find.text('Classic Cakes');
    final homeScroll = find
        .descendant(
          of: find.byKey(const PageStorageKey('home')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(classicCakes, 120, scrollable: homeScroll);
    await tester.pumpAndSettle();
    final categoryScroll = find
        .descendant(
          of: find.byKey(const PageStorageKey('category-row')),
          matching: find.byType(Scrollable),
        )
        .first;
    final scrollPosition = tester
        .state<ScrollableState>(categoryScroll)
        .position;
    expect(scrollPosition.axis, Axis.horizontal);
    expect(scrollPosition.maxScrollExtent, greaterThan(0));
    await tester.tap(classicCakes.first);
    await tester.pumpAndSettle();
    expect(find.text('Cakes by the pound'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Design a custom cake'), findsNothing);
    final customCakes = find.text('Custom Cakes').first;
    await tester.ensureVisible(customCakes);
    await tester.pumpAndSettle();
    await tester.tap(customCakes);
    await tester.pumpAndSettle();
    expect(find.text('Request a custom cake'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Why choose us?'),
      280,
      scrollable: homeScroll,
    );
    expect(find.text('wardatriestobake@gmail.com'), findsOneWidget);
    await tester.tap(find.text('Shop'));
    await tester.pumpAndSettle();
    expect(find.text('All products'), findsOneWidget);
    expect(find.text('${shop.catalog.length} products'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'cupcake bouquet');
    await tester.pumpAndSettle();
    expect(find.text('1 result'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('${shop.catalog.length} products'), findsOneWidget);
    await tester.tap(find.text('Track order'));
    await tester.pumpAndSettle();
    expect(find.text('Track your order'), findsOneWidget);
    expect(find.text(order.stage.title), findsOneWidget);
    final orderSearch = find.widgetWithText(TextField, 'Find by order number');
    await tester.enterText(orderSearch, 'nonexistent');
    await tester.pumpAndSettle();
    expect(find.text('No matching order'), findsOneWidget);
    await tester.enterText(orderSearch, order.id.toLowerCase());
    await tester.pumpAndSettle();
    expect(find.text('Order #${order.id}'), findsOneWidget);
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open bakery assistant'));
    await tester.pumpAndSettle();
    expect(find.text('Bakery help'), findsOneWidget);
    expect(find.text('Chat on Instagram'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
