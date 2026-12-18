import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'catalog.dart';
import 'design.dart';

class MonthlyDrop extends StatelessWidget {
  const MonthlyDrop({super.key, required this.product, required this.onOpen});

  final Product product;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.bakeryColors;
    final isDark = colors.brightness == Brightness.dark;
    final isBananaBread = product.id == 'banana-bread';
    final image = isBananaBread && product.uploadedPhoto == null
        ? const Image(
            image: AssetImage('assets/monthly-banana-bread.png'),
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          )
        : AssetPhoto(
            product.photo,
            uploaded: product.uploadedPhoto,
            fit: BoxFit.contain,
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: isDark ? const Color(0xFF462F36) : const Color(0xFFF2D9DC),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stacked =
                  constraints.maxWidth < 280 ||
                  MediaQuery.textScalerOf(context).scale(16) >= 23;
              final copy = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      color: forest,
                      borderRadius: BorderRadius.all(Radius.circular(7)),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      child: Text(
                        'MONTHLY DROP',
                        style: TextStyle(
                          color: paper,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    product.name,
                    style: TextStyle(
                      fontFamily: 'Dancing Script',
                      fontVariations: const [FontVariation('wght', 700)],
                      color: colors.onSurface,
                      fontSize: constraints.maxWidth >= 490 ? 60 : 41,
                      height: 1.02,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isBananaBread
                        ? 'Thick slices of banana bread with dark chocolate swirls.'
                        : product.description,
                    style: TextStyle(color: colors.tertiary, height: 1.2),
                  ),
                  const SizedBox(height: 13),
                  FilledButton(
                    onPressed: onOpen,
                    child: const Text('View product'),
                  ),
                ],
              );
              final photo = ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: AspectRatio(aspectRatio: 1, child: image),
              );
              return stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [copy, const SizedBox(height: 6), photo],
                    )
                  : Row(
                      children: [
                        Expanded(child: copy),
                        const SizedBox(width: 6),
                        Expanded(child: photo),
                      ],
                    );
            },
          ),
        ),
      ),
    );
  }
}

class BakeryFooter extends StatelessWidget {
  const BakeryFooter({
    super.key,
    required this.email,
    required this.onShop,
    required this.onTrack,
    required this.onInstagram,
  });

  final String email;
  final VoidCallback onShop;
  final VoidCallback onTrack;
  final VoidCallback onInstagram;

  Future<void> _openEmail(BuildContext context) async {
    try {
      if (await launchUrl(Uri(scheme: 'mailto', path: email))) return;
    } catch (_) {
      // Some devices have no mail app configured.
    }
    if (context.mounted) notice(context, 'Email the bakery at $email.');
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: forest,
    child: Bounded(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(21, 22, 21, 76),
        child: Theme(
          data: Theme.of(context).copyWith(
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(
                foregroundColor: paper,
                padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 8),
                alignment: Alignment.centerLeft,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TitleText('Why choose us?', size: 27, color: paper),
              const SizedBox(height: 8),
              const Text(
                'Choose a flavour, size and design for your celebration cake. Follow your order in the app or ask the bakery assistant for help.',
                style: TextStyle(color: sage, height: 1.35),
              ),
              const Divider(height: 28, color: pine),
              const TitleText('Contact', size: 23, color: paper),
              TextButton.icon(
                onPressed: () => _openEmail(context),
                icon: const Icon(Icons.mail_outline, size: 19),
                label: Text(email),
              ),
              TextButton.icon(
                onPressed: onInstagram,
                icon: const Icon(Icons.public, size: 19),
                label: const Text('@wardatriestobake on Instagram'),
              ),
              const SizedBox(height: 5),
              const TitleText('Quick links', size: 23, color: paper),
              Wrap(
                spacing: 20,
                children: [
                  TextButton(
                    onPressed: onShop,
                    child: const Text('Browse the menu'),
                  ),
                  TextButton(
                    onPressed: onTrack,
                    child: const Text('Track your order'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
