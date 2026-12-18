import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'catalog.dart';
import 'checkout.dart';
import 'connected_pages.dart';
import 'design.dart';
import 'home_banner.dart';
import 'home_sections.dart';
import 'splash.dart';
import 'store.dart';
import 'support_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Keep the animated splash up for a moment even when the store opens fast.
  final minimumSplash = Future<void>.delayed(
    const Duration(milliseconds: 2200),
  );
  final opening = () async {
    final shop = await ShopStore.open();
    await minimumSplash;
    return shop;
  }();
  runApp(WttbApp(initialOpening: opening));
}

class WttbApp extends StatefulWidget {
  const WttbApp({super.key, this.initialOpening, this.initialShop});
  final Future<ShopStore>? initialOpening;
  final ShopStore? initialShop;
  @override
  State<WttbApp> createState() => _WttbAppState();
}

class _WttbAppState extends State<WttbApp> {
  static const _themePreference = 'wttb.themeMode';
  static final _lightTheme = bakeryTheme();
  static final _darkTheme = bakeryTheme(brightness: Brightness.dark);
  late Future<ShopStore> opening = widget.initialOpening ?? ShopStore.open();
  late final _preferences = SharedPreferences.getInstance();
  ThemeMode? _themeMode;

  @override
  void initState() {
    super.initState();
    _loadThemeMode();
  }

  Future<void> _loadThemeMode() async {
    try {
      final value = (await _preferences).getString(_themePreference);
      if (!mounted || _themeMode != null) return;
      setState(() {
        _themeMode = switch (value) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        };
      });
    } catch (_) {
      // Keep following the device appearance if preferences cannot be read.
    }
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    setState(() => _themeMode = mode);
    final saved = await (await _preferences).setString(
      _themePreference,
      mode.name,
    );
    if (!saved) throw StateError('Unable to save appearance preference');
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: opening,
    initialData: widget.initialShop,
    builder: (context, snapshot) {
      final shop = snapshot.data;
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'WTTB',
        theme: _lightTheme,
        darkTheme: _darkTheme,
        themeMode: _themeMode ?? ThemeMode.system,
        home: shop != null
            ? Storefront(
                themeMode: _themeMode ?? ThemeMode.system,
                onThemeChanged: _setThemeMode,
              )
            : Scaffold(
                body: snapshot.hasError
                    ? EmptyPanel(
                        Icons.error_outline,
                        'Couldn’t open WTTB',
                        'Try opening the local bakery database again.',
                        action: FilledButton(
                          onPressed: () =>
                              setState(() => opening = ShopStore.open()),
                          child: const Text('Try again'),
                        ),
                      )
                    : const WttbSplash(),
              ),
        builder: shop == null
            ? null
            : (_, child) => StorefrontNavigation(
                child: ShopScope(shop: shop, child: child!),
              ),
      );
    },
  );
}

class Storefront extends StatefulWidget {
  const Storefront({
    super.key,
    this.themeMode = ThemeMode.system,
    this.onThemeChanged,
  });

  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode)? onThemeChanged;
  @override
  State<Storefront> createState() => _StorefrontState();
}

class _StorefrontState extends State<Storefront> {
  int selected = 0;

  Future<void> _contactOnInstagram() async {
    final profile = Uri.https('www.instagram.com', '/wardatriestobake/');
    try {
      if (await launchUrl(profile, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {
      // The device may have no app that can open web links.
    }
    if (mounted) notice(context, 'Couldn’t open Instagram. Try again.');
  }

  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    final colors = context.bakeryColors;
    final isHome = selected == 0;
    final header = AppBar(
      toolbarHeight: 74,
      titleSpacing: 12,
      title: Row(
        children: [
          BakeryHomeLogo(
            size: 49,
            onPressed: () => setState(() => selected = 0),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: FittedBox(
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'WTTB',
                    style: TextStyle(
                      color: colors.onSurface,
                      fontFamily: 'Bodoni Moda',
                      fontSize: 31,
                      height: 0.98,
                      letterSpacing: 1.6,
                      fontVariations: const [
                        FontVariation('wght', 480),
                        FontVariation('opsz', 26),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'WARDA TRIES TO BAKE',
                    style: TextStyle(
                      color: colors.tertiary,
                      fontFamily: 'Bodoni Moda',
                      fontSize: 8,
                      letterSpacing: 1.65,
                      fontVariations: const [
                        FontVariation('wght', 500),
                        FontVariation('opsz', 8),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: SizedBox(
          width: double.infinity,
          height: 3,
          child: ColoredBox(color: colors.outlineVariant),
        ),
      ),
      actions: [
        if (widget.onThemeChanged case final changeTheme?)
          PopupMenuButton<ThemeMode>(
            tooltip: 'Appearance',
            icon: const Icon(Icons.brightness_6_outlined),
            onSelected: (mode) async {
              try {
                await changeTheme(mode);
              } catch (_) {
                if (context.mounted) {
                  notice(context, 'Couldn’t save your appearance preference.');
                }
              }
            },
            itemBuilder: (context) => [
              for (final (mode, label) in const [
                (ThemeMode.system, 'Follow phone setting'),
                (ThemeMode.light, 'Light'),
                (ThemeMode.dark, 'Dark'),
              ])
                CheckedPopupMenuItem(
                  value: mode,
                  checked: widget.themeMode == mode,
                  child: Text(label),
                ),
            ],
          ),
        if (shop.connected)
          IconButton(
            tooltip: 'Account',
            onPressed: () => setState(() => selected = 4),
            icon: AccountAvatar(account: shop.account),
          ),
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: IconButton(
            tooltip: 'Shopping bag',
            onPressed: () => openPage(context, const BagPage()),
            icon: Badge(
              isLabelVisible: shop.cartCount > 0,
              backgroundColor: colors.primary,
              textColor: colors.onPrimary,
              label: Text('${shop.cartCount}'),
              child: const Icon(Icons.shopping_bag_outlined),
            ),
          ),
        ),
      ],
    );
    return Scaffold(
      appBar: header,
      body: Column(
        children: [
          if (isHome) const _BakeryScheduleBar(),
          if (shop.saveError != null)
            const MaterialBanner(
              content: Text('Changes could not be saved on this device.'),
              actions: [SizedBox()],
            ),
          if (shop.connectionError != null)
            MaterialBanner(
              content: Text(shop.connectionError!),
              actions: [
                if (shop.canChangeServer)
                  TextButton(
                    onPressed: () =>
                        openPage(context, const ServerConnectionPage()),
                    child: const Text('Change server'),
                  ),
                TextButton(
                  onPressed: shop.account == null
                      ? shop.restoreSession
                      : shop.refreshRemote,
                  child: const Text('Retry'),
                ),
              ],
            ),
          Expanded(
            child: IndexedStack(
              index: selected,
              children: [
                _Home(
                  active: isHome,
                  onShop: () => setState(() => selected = 1),
                  onTrack: () => setState(() => selected = 2),
                  onInstagram: _contactOnInstagram,
                ),
                _Shop(key: ValueKey(selected == 1)),
                const OrdersView(),
                SupportView(
                  key: ValueKey((shop.api?.base, shop.account?['id'])),
                ),
                if (shop.connected) const AccountPage(embedded: true),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: selected < 2
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton.small(
                  heroTag: null,
                  tooltip: 'Open bakery assistant',
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  onPressed: () => setState(() => selected = 3),
                  child: const Icon(Icons.support_agent_rounded, size: 24),
                ),
                const SizedBox(height: 9),
                FloatingActionButton.small(
                  heroTag: null,
                  tooltip: 'Contact on Instagram',
                  backgroundColor: colors.surfaceContainerHigh,
                  foregroundColor: colors.onSurface,
                  onPressed: _contactOnInstagram,
                  child: CustomPaint(
                    size: const Size.square(21),
                    painter: _InstagramIcon(colors.onSurface),
                  ),
                ),
              ],
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (index) => setState(() => selected = index),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          const NavigationDestination(
            icon: Icon(Icons.grid_view_outlined),
            label: 'Shop',
          ),
          const NavigationDestination(
            icon: Icon(Icons.local_shipping_outlined),
            label: 'Track order',
          ),
          const NavigationDestination(
            icon: Icon(Icons.support_agent_rounded),
            label: 'Help',
          ),
          if (shop.connected)
            NavigationDestination(
              icon: AccountAvatar(account: shop.account, radius: 12),
              label: 'Account',
            ),
        ],
      ),
    );
  }
}

class _InstagramIcon extends CustomPainter {
  const _InstagramIcon(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(1.5),
        const Radius.circular(5),
      ),
      ink,
    );
    canvas.drawCircle(size.center(Offset.zero), 4, ink);
    canvas.drawCircle(
      Offset(size.width - 5.5, 5.5),
      1.15,
      ink..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _InstagramIcon oldDelegate) =>
      color != oldDelegate.color;
}

class _BakeryScheduleBar extends StatelessWidget {
  const _BakeryScheduleBar();

  static const background = Color(0xFFB9CDAE);
  static const title = 'Important notice';
  static const standard = 'Cookies & Classic Cakes deliver Mon–Thu.';
  static const custom = 'Custom Cakes are available all week.';
  static const message = 'Important notice  •  $standard  •  $custom';
  static TextStyle style(BuildContext context) => TextStyle(
    color: context.bakeryColors.onSecondaryContainer,
    fontFamily: bakeryFont,
    fontSize: 13,
    fontWeight: FontWeight.w700,
  );

  static double heightFor(BuildContext context) {
    final textSize = MediaQuery.textScalerOf(context).scale(13);
    final lines = MediaQuery.disableAnimationsOf(context) ? 2.0 : 1.0;
    return (textSize * lines * 1.35 + 16).clamp(44.0, double.infinity);
  }

  @override
  Widget build(BuildContext context) => Material(
    color: context.bakeryColors.brightness == Brightness.dark
        ? context.bakeryColors.secondaryContainer
        : background,
    child: Semantics(
      label: '$title. $standard $custom',
      button: true,
      child: InkWell(
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text(title),
            content: const Text('$standard\n\n$custom'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Done'),
              ),
            ],
          ),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: heightFor(context)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Icon(
                  Icons.calendar_today_outlined,
                  size: 17,
                  color: context.bakeryColors.tertiary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ExcludeSemantics(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final noticeStyle = style(context);
                        final label = TextPainter(
                          text: TextSpan(text: message, style: noticeStyle),
                          textDirection: Directionality.of(context),
                          textScaler: MediaQuery.textScalerOf(context),
                        )..layout();
                        final textWidth = label.width.ceilToDouble();
                        final textHeight = label.height.ceilToDouble();
                        label.dispose();
                        if (MediaQuery.disableAnimationsOf(context) ||
                            textWidth <= constraints.maxWidth) {
                          return Text(
                            message,
                            style: noticeStyle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          );
                        }
                        return SizedBox(
                          height: textHeight,
                          child: _ScheduleTicker(textWidth: textWidth),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right,
                  color: context.bakeryColors.tertiary,
                  size: 19,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _ScheduleTicker extends StatefulWidget {
  const _ScheduleTicker({required this.textWidth});

  final double textWidth;

  @override
  State<_ScheduleTicker> createState() => _ScheduleTickerState();
}

class _ScheduleTickerState extends State<_ScheduleTicker>
    with SingleTickerProviderStateMixin {
  static const gap = 42.0;
  double get distance => widget.textWidth + gap;
  Duration get period => Duration(milliseconds: (distance / 36 * 1000).round());
  late final AnimationController controller;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(vsync: this)..repeat(period: period);
  }

  @override
  void didUpdateWidget(covariant _ScheduleTicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.textWidth != widget.textWidth) {
      controller.repeat(period: period);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: OverflowBox(
      alignment: Alignment.centerLeft,
      maxWidth: double.infinity,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, child) => Transform.translate(
          offset: Offset(-distance * controller.value, 0),
          child: child,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.ltr,
          children: [
            for (var copy = 0; copy < 2; copy++) ...[
              SizedBox(
                width: widget.textWidth,
                child: Text(
                  _BakeryScheduleBar.message,
                  style: _BakeryScheduleBar.style(context),
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
              const SizedBox(width: gap),
            ],
          ],
        ),
      ),
    ),
  );
}

class _Home extends StatelessWidget {
  const _Home({
    required this.active,
    required this.onShop,
    required this.onTrack,
    required this.onInstagram,
  });
  final bool active;
  final VoidCallback onShop;
  final VoidCallback onTrack;
  final VoidCallback onInstagram;

  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    final featured = shop.inCategory(Category.favourites).toList();
    final monthly = shop.inCategory(Category.monthly).firstOrNull;
    return ListView(
      key: const PageStorageKey('home'),
      padding: EdgeInsets.zero,
      children: [
        HomeBanner(active: active, onShop: onShop),
        Bounded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (monthly != null) ...[
                  const SizedBox(height: 24),
                  MonthlyDrop(
                    product: monthly,
                    onOpen: () => openPage(context, ProductPage(monthly.id)),
                  ),
                ],
                const SizedBox(height: 23),
                const TitleText('Shop by category'),
                const SizedBox(height: 12),
                const _CategoryTiles(),
                const SizedBox(height: 23),
                Row(
                  children: [
                    const Expanded(child: TitleText('Our Best Sellers')),
                    TextButton(
                      onPressed: () => openPage(
                        context,
                        const CategoryPage(Category.favourites),
                      ),
                      child: const Text('View all'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _ProductGrid(featured),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
        BakeryFooter(
          email: shop.supportEmail,
          onShop: onShop,
          onTrack: onTrack,
          onInstagram: onInstagram,
        ),
      ],
    );
  }
}

class _CategoryTiles extends StatelessWidget {
  const _CategoryTiles();

  static const categories = [
    Category.custom,
    Category.classics,
    Category.brownies,
    Category.specials,
    Category.gifts,
    Category.cookies,
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const spacing = 10.0;
      final width = (constraints.maxWidth / 3.4).clamp(92.0, 112.0);
      final diameter = (width - 14).clamp(0.0, 112.0);
      return SingleChildScrollView(
        key: const PageStorageKey('category-row'),
        scrollDirection: Axis.horizontal,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: spacing,
          children: [
            for (final category in categories)
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(15),
                  onTap: () => openPage(context, CategoryPage(category)),
                  child: SizedBox(
                    width: width,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 5,
                        horizontal: 2,
                      ),
                      child: Column(
                        children: [
                          SizedBox.square(
                            dimension: diameter,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color:
                                    context.bakeryColors.surfaceContainerHigh,
                                shape: BoxShape.circle,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: ClipOval(
                                  child: AssetPhoto(category.photo),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            category.title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _Shop extends StatefulWidget {
  const _Shop({super.key});
  @override
  State<_Shop> createState() => _ShopState();
}

class _ShopState extends State<_Shop> {
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    final query = search.text.trim().toLowerCase();
    final products = shop.catalog
        .where(
          (item) =>
              item.active &&
              '${item.name} ${item.category.title}'.toLowerCase().contains(
                query,
              ),
        )
        .toList();
    return Bounded(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 72),
        children: [
          const TitleText('All products', size: 33),
          const SizedBox(height: 10),
          TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Find cakes, cookies and more',
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      onPressed: () => setState(search.clear),
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            query.isEmpty
                ? '${products.length} products'
                : '${products.length} ${products.length == 1 ? 'result' : 'results'}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          if (products.isEmpty)
            const EmptyPanel(
              Icons.search_off,
              'No matches',
              'Try a different product name.',
            )
          else
            _ProductGrid(products),
        ],
      ),
    );
  }
}

class CategoryPage extends StatelessWidget {
  const CategoryPage(this.category, {super.key});
  final Category category;
  @override
  Widget build(BuildContext context) {
    final items = ShopScope.of(context).inCategory(category).toList();
    return Scaffold(
      appBar: BakeryPageBar(
        title: Text(category.title),
      ),
      body: Bounded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
          children: [
            if (category == Category.custom) ...[
              Panel(
                color: context.bakeryColors.secondaryContainer,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const TitleText('Design a custom cake', size: 29),
                    const SizedBox(height: 4),
                    Text(
                      'Choose a listed design or request a cake made to your specifications.',
                      style: TextStyle(
                        color: context.bakeryColors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 13),
                    FilledButton.icon(
                      onPressed: () =>
                          openPage(context, const CustomCakePage()),
                      icon: const Icon(Icons.cake_outlined),
                      label: const Text('Request a custom cake'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                height: 170,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AssetPhoto(category.photo),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xE9233F34), Color(0x22233F34)],
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.all(19),
                        child: TitleText(
                          category.subtitle,
                          color: Colors.white,
                          size: 27,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 13),
            const SizedBox(height: 5),
            if (items.isEmpty)
              const EmptyPanel(
                Icons.bakery_dining_outlined,
                'Nothing on the menu yet',
                'Check back for more bakes.',
              )
            else
              _ProductGrid(items),
          ],
        ),
      ),
    );
  }
}

class _ProductGrid extends StatelessWidget {
  const _ProductGrid(this.items);
  final List<Product> items;

  Future<void> _quickAdd(
    BuildContext context,
    Product product,
    List<ProductOption> options,
  ) async {
    final selected = options.length == 1
        ? options.single
        : await showDialog<ProductOption>(
            context: context,
            builder: (dialogContext) => SimpleDialog(
              title: Text(product.name),
              children: [
                for (final option in options)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(dialogContext, option),
                    child: Text('${option.label} · ${money(option.price!)}'),
                  ),
              ],
            ),
          );
    if (selected != null && context.mounted) {
      addCartItem(context, CartLine(product.id, selected.label, 1, '', false));
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth > 560 ? 3 : 2;
      const gutter = 11.0;
      final cardWidth =
          (constraints.maxWidth - gutter * (columns - 1)) / columns;
      final photoHeight = (cardWidth * 1.1).clamp(140.0, 246.0);
      final textSize = MediaQuery.textScalerOf(context).scale(14);
      final detailsHeight = 102 + (textSize - 14).clamp(0.0, 36.0) * 3.5;
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: items.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent: photoHeight + detailsHeight,
          crossAxisSpacing: gutter,
          mainAxisSpacing: gutter,
        ),
        itemBuilder: (context, index) {
          final item = items[index];
          final cartOptions = item.active && !item.soldOut && !item.customQuote
              ? item.options.where((option) => option.price != null).toList()
              : const <ProductOption>[];
          final price = item.startingPrice;
          final priceText = item.soldOut
              ? 'Sold out'
              : price == null
              ? 'Ask for price'
              : '${item.customQuote || item.options.length > 1 ? 'From ' : ''}${money(price)}';
          return Material(
            color: context.bakeryColors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: context.bakeryColors.outlineVariant),
              borderRadius: BorderRadius.circular(15),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => openPage(context, ProductPage(item.id)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: photoHeight,
                    child: ProductPhoto(
                      item.photo,
                      uploaded: item.uploadedPhoto,
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 6, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                            ),
                          ),
                          const Spacer(),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  priceText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color:
                                        context.bakeryColors.onSurfaceVariant,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (cartOptions.isNotEmpty)
                                IconButton.filledTonal(
                                  tooltip: 'Quick add ${item.name} to cart',
                                  onPressed: () =>
                                      _quickAdd(context, item, cartOptions),
                                  icon: const Icon(
                                    Icons.add_shopping_cart,
                                    size: 19,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class ProductPage extends StatefulWidget {
  const ProductPage(this.productId, {super.key});
  final String productId;
  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  int index = 0;
  bool fondant = false;
  final notes = TextEditingController();
  @override
  void dispose() {
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    final item = shop.product(widget.productId)!;
    final selection = item.options[index.clamp(0, item.options.length - 1)];
    return Scaffold(
      appBar: BakeryPageBar(title: Text(item.category.title)),
      body: Bounded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(19),
              child: LayoutBuilder(
                builder: (context, constraints) => SizedBox(
                  height: constraints.maxWidth.clamp(290.0, 460.0),
                  child: ProductPhoto(
                    item.photo,
                    uploaded: item.uploadedPhoto,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 17),
            TitleText(item.name, size: 32),
            const SizedBox(height: 8),
            Text(
              item.description,
              style: TextStyle(
                color: context.bakeryColors.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            if (item.seasonal)
              const Padding(
                padding: EdgeInsets.only(top: 9),
                child: Text('Seasonal availability'),
              ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (var i = 0; i < item.options.length; i++)
                  ChoiceChip(
                    label: Text(
                      '${item.options[i].label}'
                      '${item.options[i].price == null ? '' : ' · ${money(item.options[i].price!)}'}',
                    ),
                    selected: i == index,
                    onSelected: (_) => setState(() => index = i),
                  ),
              ],
            ),
            if (item.fondant)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: fondant,
                title: const Text('Add fondant lettering · Rs 150'),
                onChanged: (value) => setState(() => fondant = value),
              ),
            const SizedBox(height: 15),
            TextField(
              controller: notes,
              maxLength: 250,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Cake or order notes (optional)',
                hintText: 'Cake message, allergies, or other requests',
              ),
            ),
            const SizedBox(height: 9),
            FilledButton.icon(
              icon: Icon(
                item.customQuote
                    ? Icons.edit_note
                    : Icons.shopping_bag_outlined,
              ),
              label: Text(
                item.soldOut
                    ? 'Sold out'
                    : item.customQuote
                    ? 'Request a quote'
                    : 'Add to bag',
              ),
              onPressed: item.soldOut || !item.active
                  ? null
                  : () {
                      if (item.customQuote) {
                        openPage(
                          context,
                          CustomCakePage(
                            product: item.name,
                            isCake: item.category == Category.custom,
                            notes: notes.text.trim(),
                          ),
                        );
                        return;
                      }
                      addCartItem(
                        context,
                        CartLine(
                          item.id,
                          selection.label,
                          1,
                          notes.text.trim(),
                          fondant,
                        ),
                      );
                    },
            ),
            if (shop.cartCount > 0)
              OutlinedButton.icon(
                icon: const Icon(Icons.shopping_cart_outlined),
                label: Text('View cart (${shop.cartCount})'),
                onPressed: () => openPage(context, const BagPage()),
              ),
            ReviewsSection(item.id),
          ],
        ),
      ),
    );
  }
}
