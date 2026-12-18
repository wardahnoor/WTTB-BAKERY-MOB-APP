import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'checkout.dart' show BagPage;

import 'store.dart';

const forest = Color(0xFF233F34);
const muted = Color(0xFF596961);
const paper = Color(0xFFF5F8F1);
const cardSurface = Color(0xFFFCFDF9);
const sage = Color(0xFFDDE8D4);
const headerSage = Color(0xFFD5E2CD);
const sageTint = Color(0xFFE7EFE0);
const pine = Color(0xFF385846);
const line = Color(0xFFD9E3D3);
const bakeryFont = 'Baloo 2';
const bakeryLogo = AssetImage('assets/wttb-logo-themed.png');

class ShopScope extends InheritedNotifier<ShopStore> {
  const ShopScope({super.key, required ShopStore shop, required super.child})
    : super(notifier: shop);

  static ShopStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShopScope>()!.notifier!;
  static ShopStore read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ShopScope>()!.notifier!;
}

class StorefrontNavigation extends InheritedWidget {
  const StorefrontNavigation({super.key, required super.child});

  static bool isAvailable(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StorefrontNavigation>() !=
      null;

  static void goHome(BuildContext context) {
    Navigator.of(
      context,
      rootNavigator: true,
    ).pushNamedAndRemoveUntil<void>(Navigator.defaultRouteName, (_) => false);
  }

  @override
  bool updateShouldNotify(StorefrontNavigation oldWidget) => false;
}

class BakeryHomeLogo extends StatelessWidget {
  const BakeryHomeLogo({super.key, required this.onPressed, this.size = 44});

  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Back to home',
    onPressed: onPressed,
    iconSize: size,
    padding: EdgeInsets.zero,
    icon: SizedBox.square(
      dimension: size,
      child: const DecoratedBox(
        decoration: BoxDecoration(
          color: Color(0xFFECE0CD),
          shape: BoxShape.circle,
        ),
        child: Padding(
          padding: EdgeInsets.all(5),
          child: Image(
            image: AssetImage('assets/wttb-cake-doodle.png'),
            color: pine,
            excludeFromSemantics: true,
          ),
        ),
      ),
    ),
  );
}

class BakeryPageBar extends StatelessWidget implements PreferredSizeWidget {
  const BakeryPageBar({
    super.key,
    required this.title,
    this.actions = const [],
    this.showBag = true,
  });

  final Widget title;
  final List<Widget> actions;

  /// Shows the shopping bag (with item count) on every page header.
  final bool showBag;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final shop = context.dependOnInheritedWidgetOfExactType<ShopScope>()?.notifier;
    final colors = Theme.of(context).colorScheme;
    return AppBar(
    title: StorefrontNavigation.isAvailable(context)
        ? Row(
            children: [
              BakeryHomeLogo(
                size: 36,
                onPressed: () => StorefrontNavigation.goHome(context),
              ),
              const SizedBox(width: 6),
              Expanded(child: title),
            ],
          )
        : title,
    actions: [
      ...actions,
      if (showBag && shop != null)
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
  }
}

extension BakeryThemeContext on BuildContext {
  ColorScheme get bakeryColors => Theme.of(this).colorScheme;
}

ThemeData bakeryTheme({Brightness brightness = Brightness.light}) {
  final seed = ColorScheme.fromSeed(seedColor: forest, brightness: brightness);
  final colors = brightness == Brightness.dark
      ? seed.copyWith(
          primary: const Color(0xFFC0DDB3),
          onPrimary: const Color(0xFF193120),
          surface: const Color(0xFF131B16),
          surfaceContainerLow: const Color(0xFF1B261E),
          surfaceContainerHigh: const Color(0xFF28372C),
          onSurface: const Color(0xFFE5EEE2),
          onSurfaceVariant: const Color(0xFFB8C9BD),
          secondaryContainer: const Color(0xFF324437),
          onSecondaryContainer: const Color(0xFFE5EEE2),
          tertiary: const Color(0xFFBBD5C3),
          tertiaryContainer: const Color(0xFF2A3930),
          onTertiaryContainer: const Color(0xFFE5EEE2),
          outlineVariant: const Color(0xFF536459),
        )
      : seed.copyWith(
          primary: forest,
          onPrimary: Colors.white,
          surface: paper,
          surfaceContainerLow: cardSurface,
          surfaceContainerHigh: headerSage,
          secondaryContainer: sage,
          onSecondaryContainer: forest,
          tertiary: pine,
          tertiaryContainer: sageTint,
          onTertiaryContainer: forest,
          outlineVariant: line,
          onSurface: forest,
          onSurfaceVariant: muted,
        );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    fontFamily: bakeryFont,
  );
  return base.copyWith(
    scaffoldBackgroundColor: colors.surface,
    textTheme: base.textTheme.apply(
      bodyColor: colors.onSurface,
      displayColor: colors.onSurface,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      foregroundColor: colors.onSurface,
      titleTextStyle: TextStyle(
        color: colors.onSurface,
        fontFamily: bakeryFont,
        fontSize: 19,
        fontWeight: FontWeight.w700,
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surfaceContainerLow,
      elevation: 0,
      margin: EdgeInsets.zero,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        side: BorderSide(color: colors.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLow,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surface,
      indicatorColor: colors.secondaryContainer,
      height: 68,
    ),
    dividerTheme: DividerThemeData(color: colors.outlineVariant),
  );
}

class BakeryLogo extends StatelessWidget {
  const BakeryLogo({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Image(
    image: bakeryLogo,
    width: size,
    height: size,
    fit: BoxFit.contain,
    semanticLabel: 'Warda Tries to Bake logo',
  );
}

class TitleText extends StatelessWidget {
  const TitleText(this.text, {super.key, this.size = 29, this.color});
  final String text;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontFamily: bakeryFont,
      fontSize: size,
      height: 1.11,
      fontWeight: FontWeight.w700,
      color: color ?? context.bakeryColors.onSurface,
      letterSpacing: -0.3,
    ),
  );
}

class Bounded extends StatelessWidget {
  const Bounded({super.key, required this.child, this.width = 780});
  final Widget child;
  final double width;
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: child,
    ),
  );
}

class AssetPhoto extends StatelessWidget {
  const AssetPhoto(
    this.photo, {
    super.key,
    this.uploaded,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });
  final String photo;
  final String? uploaded;
  final BoxFit fit;
  final Alignment alignment;

  Widget _placeholder(BuildContext context) => ColoredBox(
    color: context.bakeryColors.tertiaryContainer,
    child: Center(
      child: Icon(
        Icons.bakery_dining_outlined,
        size: 34,
        color: context.bakeryColors.onTertiaryContainer,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (uploaded != null) {
      return Image.memory(
        base64Decode(uploaded!),
        fit: fit,
        alignment: alignment,
        gaplessPlayback: true,
        errorBuilder: (context, _, _) => _placeholder(context),
      );
    }
    if (photo.isEmpty) return _placeholder(context);
    return Image.asset(
      'assets/catalog/$photo',
      fit: fit,
      alignment: alignment,
      errorBuilder: (context, _, _) => _placeholder(context),
    );
  }
}

class ProductPhoto extends StatelessWidget {
  const ProductPhoto(
    this.photo, {
    super.key,
    this.uploaded,
    this.fit = BoxFit.cover,
  });

  final String photo;
  final String? uploaded;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.bakeryColors.brightness == Brightness.dark
        ? context.bakeryColors.surfaceContainerHigh
        : const Color(0xFFFBF9F5),
    child: Padding(
      padding: const EdgeInsets.all(5),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: AssetPhoto(photo, uploaded: uploaded, fit: fit),
      ),
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.color,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Material(
    color: color ?? context.bakeryColors.surfaceContainerLow,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.all(Radius.circular(17)),
      side: BorderSide(color: context.bakeryColors.outlineVariant),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding.add(const EdgeInsets.all(1)), child: child),
  );
}

void notice(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<T?> openPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));

void closeCurrentPage<T extends Object?>(BuildContext context, [T? result]) {
  if (ModalRoute.isCurrentOf(context) == true) {
    Navigator.of(context).pop(result);
  }
}

class EmptyPanel extends StatelessWidget {
  const EmptyPanel(this.icon, this.title, this.body, {super.key, this.action});
  final IconData icon;
  final String title, body;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 29,
            backgroundColor: context.bakeryColors.secondaryContainer,
            foregroundColor: context.bakeryColors.onSecondaryContainer,
            child: Icon(icon, size: 26),
          ),
          const SizedBox(height: 17),
          TitleText(title, size: 24),
          const SizedBox(height: 8),
          Text(
            body,
            textAlign: TextAlign.center,
            style: TextStyle(color: context.bakeryColors.onSurfaceVariant),
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}
