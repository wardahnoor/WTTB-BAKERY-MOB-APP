import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;
import 'package:url_launcher/url_launcher.dart';

import 'catalog.dart';
import 'bakery_api.dart';
import 'connected_pages.dart';
import 'design.dart';
import 'store.dart';

// Native Android toast (the original look). It is shown straight from the
// activity; going through a broadcast made some phones delay it by seconds.
Future<void> cartNotice(BuildContext context, {required bool added}) async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      const channel = MethodChannel('wttb/notifications');
      if (await channel.invokeMethod<bool>('cart', {'added': added}) == true) {
        return;
      }
    } on MissingPluginException {
      // App-only tests have no Android receiver.
    } on PlatformException {
      // Keep the feedback visible if Android cannot show the toast.
    }
  }
  if (context.mounted) {
    notice(context, added ? 'Added to cart' : 'Removed from cart');
  }
}

void addCartItem(BuildContext context, CartLine line) {
  final problem = ShopScope.read(context).add(line);
  if (problem != null) {
    notice(context, problem);
  } else {
    cartNotice(context, added: true);
  }
}

String _orderedItemName(String item) =>
    item.split(' · ').first.replaceFirst(RegExp(r'^\d+ × '), '');

Product? _orderedProduct(ShopStore shop, Order order, int index) {
  if (index < order.lineProductIds.length) {
    final id = order.lineProductIds[index];
    return shop.product(id) ??
        starterCatalog.where((item) => item.id == id).firstOrNull;
  }
  final name = _orderedItemName(order.items[index]);
  return shop.catalog.where((item) => item.name == name).firstOrNull ??
      starterCatalog.where((item) => item.name == name).firstOrNull;
}

class BagPage extends StatelessWidget {
  const BagPage({super.key});
  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    final problem = shop.cartProblem;
    return Scaffold(
      appBar: const BakeryPageBar(title: Text('Your bag'), showBag: false),
      body: shop.cart.isEmpty
          ? EmptyPanel(
              Icons.shopping_bag_outlined,
              'Your bag is empty',
              'Add something from the bakery menu.',
              action: FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Keep browsing'),
              ),
            )
          : Bounded(
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  TitleText(
                    '${shop.cartCount} ${shop.cartCount == 1 ? 'item' : 'items'} in your bag',
                  ),
                  const SizedBox(height: 14),
                  for (final entry in shop.cart) ...[
                    _BagLine(entry),
                    const SizedBox(height: 10),
                  ],
                  Panel(
                    color: context.bakeryColors.secondaryContainer,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Item subtotal',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          money(shop.total),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                  if (problem != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 11),
                      child: Text(
                        problem,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: problem == null
                        ? () async {
                            if (!await requireAccount(context) ||
                                !context.mounted) {
                              return;
                            }
                            final placed = await openPage<bool>(
                              context,
                              const CheckoutPage(),
                            );
                            if (placed == true && context.mounted) {
                              closeCurrentPage(context);
                            }
                          }
                        : null,
                    child: const Text('Continue to checkout'),
                  ),
                ],
              ),
            ),
    );
  }
}

class _BagLine extends StatelessWidget {
  const _BagLine(this.entry);
  final CartLine entry;

  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    final item = shop.product(entry.productId);
    return Panel(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 60,
              height: 66,
              child: AssetPhoto(
                item?.photo ?? '',
                uploaded: item?.uploadedPhoto,
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item?.name ?? 'Unavailable item',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  entry.option + (entry.fondant ? ' + fondant' : ''),
                  style: TextStyle(
                    fontSize: 12,
                    color: context.bakeryColors.onSurfaceVariant,
                  ),
                ),
                if (entry.notes.isNotEmpty) Text('Note: ${entry.notes}'),
                Text(
                  shop.isQuote(entry)
                      ? 'Quote required'
                      : money(shop.lineTotal(entry)),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Remove one',
            onPressed: () {
              shop.decrease(entry);
              cartNotice(context, added: false);
            },
            icon: Icon(entry.count == 1 ? Icons.delete_outline : Icons.remove),
          ),
          Text('${entry.count}'),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Add one',
            onPressed: () => addCartItem(context, entry.withCount(1)),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }
}

class CheckoutPage extends StatefulWidget {
  const CheckoutPage({super.key});
  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final phone = TextEditingController();
  final address = TextEditingController();
  DateTime? date;
  TimeOfDay? time;
  String deliveryType = 'delivery';
  String paymentType = 'cash';
  bool prefilled = false;
  bool saving = false;

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    address.dispose();
    super.dispose();
  }

  String? requiredField(String? text) => text == null || text.trim().isEmpty
      ? 'Please complete this field.'
      : null;

  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    final profile = shop.account;
    if (!prefilled && profile != null) {
      prefilled = true;
      name.text = profile['name'] as String;
      phone.text = profile['phone'] as String;
      address.text =
          (profile['addresses'] as List).firstOrNull?.toString() ?? '';
    }
    final restrictDays = shop.weekdayDelivery && deliveryType == 'delivery';
    return Scaffold(
      appBar: const BakeryPageBar(title: Text('Checkout')),
      body: Bounded(
        child: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              const TitleText('Delivery details'),
              const SizedBox(height: 14),
              if (shop.connected) ...[
                DropdownButtonFormField<String>(
                  initialValue: deliveryType,
                  decoration: const InputDecoration(
                    labelText: 'Pickup or delivery',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'delivery',
                      child: Text('Delivery'),
                    ),
                    DropdownMenuItem(value: 'pickup', child: Text('Pickup')),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() {
                      deliveryType = value;
                      if (value == 'delivery' &&
                          shop.weekdayDelivery &&
                          (date?.weekday ?? 0) > DateTime.thursday) {
                        date = null;
                      }
                    });
                  },
                ),
                const SizedBox(height: 9),
                DropdownButtonFormField<String>(
                  initialValue: paymentType,
                  decoration: const InputDecoration(
                    labelText: 'Payment method',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    DropdownMenuItem(
                      value: 'bank',
                      child: Text('Bank transfer'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => paymentType = value);
                  },
                ),
                const SizedBox(height: 9),
              ],
              TextFormField(
                controller: name,
                validator: requiredField,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Full name'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: phone,
                validator: (value) {
                  final digits = (value ?? '').replaceAll(RegExp(r'\D'), '');
                  return digits.length < 7
                      ? 'Enter a valid contact number.'
                      : null;
                },
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone number'),
              ),
              const SizedBox(height: 10),
              if (deliveryType == 'delivery')
                TextFormField(
                  controller: address,
                  validator: requiredField,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Delivery address',
                  ),
                ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_month_outlined),
                onPressed: saving
                    ? null
                    : () async {
                        final first = DateUtils.dateOnly(DateTime.now());
                        final chosen = await showDatePicker(
                          context: context,
                          firstDate: first,
                          lastDate: first.add(const Duration(days: 180)),
                          initialDate:
                              date != null &&
                                  (!restrictDays ||
                                      date!.weekday <= DateTime.thursday)
                              ? date
                              : null,
                          selectableDayPredicate: (day) =>
                              !restrictDays || day.weekday <= DateTime.thursday,
                        );
                        if (chosen != null && mounted) {
                          setState(() => date = chosen);
                        }
                      },
                label: Text(
                  date == null
                      ? 'Choose a preferred delivery date'
                      : MaterialLocalizations.of(context).formatFullDate(date!),
                ),
              ),
              if (shop.connected) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.schedule_outlined),
                  onPressed: () async {
                    final selected = await showTimePicker(
                      context: context,
                      initialTime: time ?? const TimeOfDay(hour: 15, minute: 0),
                    );
                    if (selected != null && mounted) {
                      setState(() => time = selected);
                    }
                  },
                  label: Text(
                    time == null
                        ? 'Choose a preferred time'
                        : time!.format(context),
                  ),
                ),
              ],
              if (restrictDays)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Cookies and classic cakes deliver Monday through Thursday.',
                    style: TextStyle(
                      color: context.bakeryColors.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Panel(
                color: context.bakeryColors.secondaryContainer,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Item subtotal',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TitleText(money(shop.total), size: 24),
                    const SizedBox(height: 4),
                    Text(
                      'The bakery can confirm delivery and payment details.',
                      style: TextStyle(
                        color: context.bakeryColors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (!(form.currentState?.validate() ?? false)) return;
                        final requestedDate = date;
                        if (requestedDate == null) {
                          notice(context, 'Choose a preferred delivery date.');
                          return;
                        }
                        if (shop.connected && time == null) {
                          notice(context, 'Choose a preferred time.');
                          return;
                        }
                        setState(() => saving = true);
                        try {
                          final order = await shop.placeOrder(
                            name.text.trim(),
                            phone.text.trim(),
                            address.text.trim(),
                            requestedDate,
                            time: time == null
                                ? null
                                : '${time!.hour.toString().padLeft(2, '0')}:${time!.minute.toString().padLeft(2, '0')}',
                            deliveryType: deliveryType,
                            paymentType: paymentType,
                          );
                          if (!context.mounted ||
                              ModalRoute.isCurrentOf(context) != true) {
                            return;
                          }
                          await openPage(
                            context,
                            OrderPage(order.id, justPlaced: true),
                          );
                          if (context.mounted) closeCurrentPage(context, true);
                        } on BakeryApiError catch (error) {
                          if (context.mounted) notice(context, error.message);
                        } on StateError catch (error) {
                          if (context.mounted) {
                            notice(context, error.message.toString());
                          }
                        } catch (_) {
                          if (context.mounted) {
                            notice(
                              context,
                              'Could not save the order. Try again.',
                            );
                          }
                        } finally {
                          if (mounted) setState(() => saving = false);
                        }
                      },
                child: Text(saving ? 'Saving order…' : 'Place order'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class OrdersView extends StatefulWidget {
  const OrdersView({super.key});

  @override
  State<OrdersView> createState() => _OrdersViewState();
}

class _OrdersViewState extends State<OrdersView> {
  String _reference = '';

  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    final orders = shop.orders;
    if (shop.connected && shop.account == null) {
      return EmptyPanel(
        Icons.receipt_long_outlined,
        'Track your order',
        'Sign in to check the status of orders placed with your account.',
        action: FilledButton(
          onPressed: () => requireAccount(context),
          child: const Text('Sign in'),
        ),
      );
    }
    if (orders.isEmpty) {
      return const EmptyPanel(
        Icons.receipt_long_outlined,
        'No orders yet',
        'Orders you place on this device will appear here.',
      );
    }
    final matches = orders.where(
      (order) => order.id.toUpperCase().contains(_reference),
    );
    return Bounded(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const TitleText('Track your order', size: 32),
          const SizedBox(height: 12),
          TextField(
            onChanged: (value) =>
                setState(() => _reference = value.trim().toUpperCase()),
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: 'Find by order number',
              hintText: 'WTTB-…',
            ),
          ),
          const SizedBox(height: 12),
          if (matches.isEmpty)
            const EmptyPanel(
              Icons.search_off,
              'No matching order',
              'Check the order number and try again.',
            ),
          for (final order in matches) ...[
            Panel(
              child: InkWell(
                onTap: () => openPage(context, OrderPage(order.id)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _OrderSummary(order, showChevron: true),
                    if (order.items.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        order.items.map(_orderedItemName).toSet().join(', '),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 9),
          ],
        ],
      ),
    );
  }
}

class OrderPage extends StatelessWidget {
  const OrderPage(
    this.orderId, {
    super.key,
    this.justPlaced = false,
    this.owner = false,
  });
  final String orderId;
  final bool justPlaced, owner;
  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    final result = shop.orders.where((item) => item.id == orderId).firstOrNull;
    if (result == null) {
      return Scaffold(
        appBar: const BakeryPageBar(title: Text('Order details')),
        body: const EmptyPanel(
          Icons.receipt_long_outlined,
          'Order unavailable',
          'Sign in with the account that placed this order, then try again.',
        ),
      );
    }
    final order = result;
    return Scaffold(
      appBar: BakeryPageBar(
        title: Text(justPlaced ? 'Order placed' : 'Order details'),
      ),
      body: Bounded(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _OrderSummary(order),
                  if (justPlaced) ...[
                    const SizedBox(height: 12),
                    Text('Thank you, ${order.name.split(' ').first}!'),
                  ],
                  const Divider(height: 26),
                  _OrderProgress(order),
                  if (owner) const SizedBox(height: 14),
                  if (owner)
                    DropdownButtonFormField<OrderStage>(
                      key: ValueKey(order.stage),
                      initialValue: order.stage,
                      decoration: const InputDecoration(
                        labelText: 'Update order stage',
                      ),
                      items: [
                        for (final stage in OrderStage.values)
                          DropdownMenuItem(
                            value: stage,
                            child: Text(stage.title),
                          ),
                      ],
                      onChanged: (stage) async {
                        if (stage == null) return;
                        try {
                          await shop.updateStage(order, stage);
                        } catch (error) {
                          if (context.mounted) {
                            notice(context, error.toString());
                          }
                        }
                      },
                    ),
                  if (shop.connected && owner) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      key: ValueKey(order.paymentStatus),
                      initialValue: order.paymentStatus,
                      decoration: const InputDecoration(
                        labelText: 'Payment status',
                      ),
                      items: const [
                        DropdownMenuItem(value: 'paid', child: Text('Paid')),
                        DropdownMenuItem(
                          value: 'unpaid',
                          child: Text('Unpaid'),
                        ),
                      ],
                      onChanged: (value) async {
                        if (value == null) return;
                        try {
                          await shop.remoteAction(
                            'PUT',
                            'orders/${order.id}',
                            body: {'paymentStatus': value},
                          );
                        } catch (error) {
                          if (context.mounted) {
                            notice(context, error.toString());
                          }
                        }
                      },
                    ),
                  ],
                  const SizedBox(height: 16),
                  const TitleText('Items', size: 22),
                  for (var index = 0; index < order.items.length; index++)
                    _OrderedItem(
                      description: order.items[index],
                      product: _orderedProduct(shop, order, index),
                    ),
                  const Divider(height: 25),
                  Text(
                    'Item subtotal · ${money(order.total)}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  if (order.deliveryDate != null)
                    Text(
                      'Requested date · ${MaterialLocalizations.of(context).formatFullDate(order.deliveryDate!)}',
                    ),
                  if (owner) ...[
                    const SizedBox(height: 9),
                    Text(order.phone),
                    Text(order.address),
                  ],
                  if (shop.connected) ...[
                    const SizedBox(height: 7),
                    Text(
                      '${order.deliveryType == 'pickup' ? 'Pickup' : 'Delivery'}'
                      '${order.deliveryTime == null ? '' : ' · ${order.deliveryTime}'}',
                    ),
                    Text(
                      '${order.paymentType == 'cash' ? 'Cash' : 'Bank transfer'} · ${order.paymentStatus}',
                    ),
                  ],
                ],
              ),
            ),
            if (shop.connected && justPlaced) ...[
              const SizedBox(height: 9),
              OutlinedButton.icon(
                icon: const Icon(Icons.mail_outline),
                label: const Text('Email a copy to the bakery'),
                onPressed: () async {
                  final subject = 'WTTB order ${order.id}';
                  final body = [
                    'Order: ${order.id}',
                    'Customer: ${order.name}',
                    ...order.items,
                    'Subtotal: ${money(order.total)}',
                    if (order.deliveryDate != null)
                      'Requested date: ${dateKey(order.deliveryDate!)} ${order.deliveryTime ?? ''}',
                  ].join('\n');
                  final draft = Uri(
                    scheme: 'mailto',
                    path: shop.supportEmail,
                    query:
                        'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body)}',
                  );
                  try {
                    final opened = await launchUrl(
                      draft,
                      mode: LaunchMode.externalApplication,
                    );
                    if (!opened && context.mounted) {
                      notice(context, 'No email app is available.');
                    }
                  } catch (_) {
                    if (context.mounted) {
                      notice(context, 'The email draft could not open.');
                    }
                  }
                },
              ),
            ],
            if (shop.connected &&
                !owner &&
                order.stage == OrderStage.placed) ...[
              const SizedBox(height: 9),
              OutlinedButton(
                onPressed: () => openPage(context, _EditOrder(order)),
                child: const Text('Edit order details'),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'Need to cancel? Ask in Help and the bakery will assist you.',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
            if (!owner) ...[
              const SizedBox(height: 9),
              FilledButton.icon(
                icon: const Icon(Icons.home_outlined),
                label: const Text('Continue shopping'),
                onPressed: () => StorefrontNavigation.isAvailable(context)
                    ? StorefrontNavigation.goHome(context)
                    : Navigator.of(context).popUntil((route) => route.isFirst),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OrderSummary extends StatelessWidget {
  const _OrderSummary(this.order, {this.showChevron = false});

  final Order order;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final colors = context.bakeryColors;
    final canceled = order.stage == OrderStage.cancelled;
    final date = order.createdAt.toLocal();
    final placed = MaterialLocalizations.of(context).formatShortMonthDay(date);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TitleText('Order #${order.id}', size: 20),
              const SizedBox(height: 5),
              Text(
                'Placed $placed, ${date.year}',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          flex: 0,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 102),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: canceled
                  ? colors.errorContainer
                  : colors.secondaryContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              order.stage.title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: canceled
                    ? colors.onErrorContainer
                    : colors.onSecondaryContainer,
              ),
            ),
          ),
        ),
        if (showChevron) const Icon(Icons.chevron_right, size: 19),
      ],
    );
  }
}

class _OrderProgress extends StatelessWidget {
  const _OrderProgress(this.order);
  final Order order;

  static const steps = [
    (OrderStage.placed, 'Received', Icons.receipt_long_outlined),
    (OrderStage.confirmed, 'Confirmed', Icons.event_available_outlined),
    (OrderStage.preparing, 'Preparing', Icons.inventory_2_outlined),
    (OrderStage.delivery, 'Out for delivery', Icons.local_shipping_outlined),
    (OrderStage.delivered, 'Delivered', Icons.task_alt),
  ];

  String dateLabel(BuildContext context, OrderStage stage) {
    final date = order.dateForStage(stage)?.toLocal();
    if (date == null) return '';
    return MaterialLocalizations.of(context).formatShortMonthDay(date);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bakeryColors;
    final accent = colors.brightness == Brightness.dark
        ? const Color(0xFFF0A8C1)
        : const Color(0xFF913653);
    if (order.stage == OrderStage.cancelled) {
      final cancelled = dateLabel(context, OrderStage.cancelled);
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.cancel_outlined, color: colors.error),
        title: Text(order.stage.message),
        subtitle: cancelled.isEmpty ? null : Text(cancelled),
      );
    }
    final active = order.stage.index;
    return Semantics(
      container: true,
      label: 'Order progress, ${order.stage.title}',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(15),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 15),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final vertical =
                  constraints.maxWidth < 255 ||
                  MediaQuery.textScalerOf(context).scale(12) > 17;
              final inset = constraints.maxWidth / (2 * steps.length);

              Widget marker(int index) {
                final current = index == active;
                final reached = index <= active;
                final ink = current && index == steps.length - 1
                    ? colors.primary
                    : accent;
                return Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: current ? ink : colors.surfaceContainerLow,
                    border: Border.all(
                      color: reached ? ink : colors.outlineVariant,
                      width: 1.5,
                    ),
                  ),
                  child: Icon(
                    steps[index].$3,
                    size: 18,
                    color: current
                        ? (index == steps.length - 1
                              ? colors.onPrimary
                              : (colors.brightness == Brightness.dark
                                    ? const Color(0xFF3D1425)
                                    : Colors.white))
                        : reached
                        ? ink
                        : colors.onSurfaceVariant,
                  ),
                );
              }

              if (vertical) {
                return Column(
                  children: [
                    for (var index = 0; index < steps.length; index++)
                      ListTile(
                        dense: true,
                        leading: marker(index),
                        title: Text(steps[index].$2),
                        subtitle:
                            index <= active &&
                                dateLabel(context, steps[index].$1).isNotEmpty
                            ? Text(dateLabel(context, steps[index].$1))
                            : null,
                      ),
                  ],
                );
              }
              return Stack(
                children: [
                  Positioned(
                    top: 17,
                    left: inset,
                    right: inset,
                    child: Container(
                      height: 2,
                      color: colors.outlineVariant,
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: active / (steps.length - 1),
                        child: ColoredBox(color: accent),
                      ),
                    ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var index = 0; index < steps.length; index++)
                        Expanded(
                          child: Column(
                            children: [
                              marker(index),
                              const SizedBox(height: 6),
                              Text(
                                steps[index].$2,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  height: 1.15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (index <= active &&
                                  dateLabel(
                                    context,
                                    steps[index].$1,
                                  ).isNotEmpty)
                                Text(
                                  dateLabel(context, steps[index].$1),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _OrderedItem extends StatelessWidget {
  const _OrderedItem({required this.description, this.product});
  final String description;
  final Product? product;

  @override
  Widget build(BuildContext context) {
    final quantity = RegExp(r'^([0-9]+) × ').firstMatch(description)?.group(1);
    final detail = [
      if (quantity != null) 'Qty $quantity',
      ...description.split(' · ').skip(1),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox.square(
              dimension: 56,
              child: AssetPhoto(
                product?.photo ?? '',
                uploaded: product?.uploadedPhoto,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _orderedItemName(description),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    style: TextStyle(
                      color: context.bakeryColors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EditOrder extends StatefulWidget {
  const _EditOrder(this.order);
  final Order order;
  @override
  State<_EditOrder> createState() => _EditOrderState();
}

class _EditOrderState extends State<_EditOrder> {
  late final phone = TextEditingController(text: widget.order.phone);
  late final address = TextEditingController(text: widget.order.address);
  final notes = TextEditingController();
  bool busy = false;
  @override
  void dispose() {
    phone.dispose();
    address.dispose();
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const BakeryPageBar(title: Text('Edit order details')),
    body: Bounded(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          TextField(
            controller: phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone number'),
          ),
          if (widget.order.deliveryType == 'delivery') ...[
            const SizedBox(height: 9),
            TextField(
              controller: address,
              decoration: const InputDecoration(labelText: 'Delivery address'),
            ),
          ],
          const SizedBox(height: 9),
          TextField(
            controller: notes,
            maxLength: 300,
            decoration: const InputDecoration(
              labelText: 'Notes for the bakery',
            ),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setState(() => busy = true);
                    try {
                      await ShopScope.read(context).remoteAction(
                        'PUT',
                        'orders/${widget.order.id}',
                        body: {
                          'phone': phone.text,
                          'address': address.text,
                          'notes': notes.text,
                        },
                      );
                      if (context.mounted) closeCurrentPage(context);
                    } catch (error) {
                      if (context.mounted) notice(context, error.toString());
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: const Text('Save changes'),
          ),
        ],
      ),
    ),
  );
}
