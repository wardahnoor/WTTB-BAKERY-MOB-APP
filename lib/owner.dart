import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'catalog.dart';
import 'checkout.dart';
import 'connected_pages.dart';
import 'design.dart';

class OwnerGate extends StatelessWidget {
  const OwnerGate({super.key});

  @override
  Widget build(BuildContext context) {
    if (ShopScope.of(context).isOwner) return const _OwnerDashboard();
    return Scaffold(
      appBar: AppBar(title: const Text('WTTB Owner')),
      body: EmptyPanel(
        Icons.storefront_outlined,
        'Bakery owner access',
        'Sign in to manage WTTB orders and inventory.',
        action: FilledButton(
          onPressed: () => openPage(context, const SignInPage(owner: true)),
          child: const Text('Owner sign in'),
        ),
      ),
    );
  }
}

class _OwnerDashboard extends StatelessWidget {
  const _OwnerDashboard();
  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    return DefaultTabController(
      length: 3,
      initialIndex: 1,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('WTTB Owner'),
          actions: [
            if (shop.connected)
              PopupMenuButton<String>(
                tooltip: 'Owner tools',
                onSelected: (value) => openPage(context, switch (value) {
                  'finance' => const FinancePage(),
                  'tickets' => const TicketsPage(),
                  'notices' => const NoticePage(),
                  _ => const AccountPage(),
                }),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'finance',
                    child: Text('Sales and expenses'),
                  ),
                  PopupMenuItem(
                    value: 'tickets',
                    child: Text('Complaint tickets'),
                  ),
                  PopupMenuItem(value: 'notices', child: Text('Notifications')),
                  PopupMenuItem(value: 'account', child: Text('Owner account')),
                ],
              ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Inventory'),
              Tab(text: 'Orders'),
              Tab(text: 'Support'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            Bounded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      const TitleText('Your inventory', size: 26),
                      FilledButton.icon(
                        onPressed: () =>
                            openPage(context, const _ProductEditor()),
                        icon: const Icon(Icons.add),
                        label: const Text('Add product'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  for (final item in shop.catalog) ...[
                    Panel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(7),
                          child: SizedBox(
                            width: 42,
                            height: 42,
                            child: AssetPhoto(
                              item.photo,
                              uploaded: item.uploadedPhoto,
                            ),
                          ),
                        ),
                        title: Text(
                          item.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${item.category.title} · ${!item.active
                              ? 'Hidden'
                              : item.stock == null
                              ? 'Stock untracked'
                              : '${item.stock} in stock'}',
                        ),
                        trailing: const Icon(Icons.edit_outlined, size: 19),
                        onTap: () =>
                            openPage(context, _ProductEditor(item: item)),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
            if (shop.orders.isEmpty)
              const EmptyPanel(
                Icons.receipt_long_outlined,
                'No orders yet',
                'New orders on this device are listed here.',
              )
            else
              Bounded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final order in shop.orders) ...[
                      Panel(
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            order.id,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            '${order.name} · ${order.stage.title}',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => openPage(
                            context,
                            OrderPage(order.id, owner: true),
                          ),
                        ),
                      ),
                      const SizedBox(height: 9),
                    ],
                  ],
                ),
              ),
            const _SupportSettings(),
          ],
        ),
      ),
    );
  }
}

class _ProductEditor extends StatefulWidget {
  const _ProductEditor({this.item});
  final Product? item;
  @override
  State<_ProductEditor> createState() => _ProductEditorState();
}

class _ProductEditorState extends State<_ProductEditor> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.item?.name);
  late final description = TextEditingController(
    text: widget.item?.description,
  );
  late final stock = TextEditingController(
    text: widget.item?.stock?.toString(),
  );
  late final options = <TextEditingController>[
    if (widget.item case final item?)
      for (final option in item.options)
        TextEditingController(text: '${option.label} | ${option.price ?? ''}')
    else
      TextEditingController(text: 'Standard | '),
  ];
  late Category category = widget.item?.category ?? Category.classics;
  late bool active = widget.item?.active ?? true;
  late bool featured = widget.item?.featured ?? false;
  late String? uploaded = widget.item?.uploadedPhoto;
  bool picking = false;
  bool saving = false;

  @override
  void dispose() {
    for (final controller in [name, description, stock, ...options]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> pickPhoto() async {
    setState(() => picking = true);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1100,
        maxHeight: 1100,
        imageQuality: 72,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 700000) {
        notice(
          context,
          'Choose a smaller photo (under 700 KB after resizing).',
        );
        return;
      }
      setState(() => uploaded = base64Encode(bytes));
    } catch (_) {
      if (mounted) {
        notice(context, 'Couldn’t open the photo. Please try another one.');
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  ProductOption? parse(String value) {
    final parts = value.split('|').map((item) => item.trim()).toList();
    if (parts.length != 2 || parts[0].isEmpty) return null;
    final price = int.tryParse(parts[1]);
    if (price == null || price <= 0 || price > 1000000) {
      return null;
    }
    return ProductOption(parts[0], price);
  }

  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.item == null ? 'Add product' : 'Edit product'),
      ),
      body: Bounded(
        child: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  height: 170,
                  child: AssetPhoto(
                    widget.item?.photo ?? '',
                    uploaded: uploaded,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: picking ? null : pickPhoto,
                icon: const Icon(Icons.photo_library_outlined),
                label: Text(
                  picking ? 'Opening photos…' : 'Choose a product photo',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Product name'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a product name.'
                    : null,
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<Category>(
                initialValue: category,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  for (final value in Category.values.where(
                    (value) => value != Category.favourites,
                  ))
                    DropdownMenuItem(value: value, child: Text(value.title)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => category = value);
                },
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: description,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Description'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: stock,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Units in stock',
                  helperText: 'Leave blank to leave stock untracked.',
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: active,
                title: const Text('Visible in the shop'),
                onChanged: (value) => setState(() => active = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: featured,
                title: const Text('Show in Best Sellers'),
                onChanged: (value) => setState(() => featured = value),
              ),
              const TitleText('Sizes and prices', size: 23),
              const SizedBox(height: 7),
              Text(
                'Enter each option as Size | Price, e.g. 1 lb | 1300.',
                style: TextStyle(color: context.bakeryColors.onSurfaceVariant),
              ),
              const SizedBox(height: 9),
              for (final controller in options)
                Padding(
                  key: ObjectKey(controller),
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: controller,
                          decoration: const InputDecoration(
                            labelText: 'Size | Price',
                          ),
                          validator: (value) => parse(value ?? '') == null
                              ? 'Enter an option and a valid price.'
                              : null,
                        ),
                      ),
                      if (options.length > 1)
                        IconButton(
                          tooltip: 'Remove size',
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () {
                            setState(() => options.remove(controller));
                            WidgetsBinding.instance.addPostFrameCallback(
                              (_) => controller.dispose(),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              TextButton.icon(
                onPressed: () =>
                    setState(() => options.add(TextEditingController())),
                icon: const Icon(Icons.add),
                label: const Text('Add a size or pack'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (!(form.currentState?.validate() ?? false)) return;
                        final variants = options
                            .map((controller) => parse(controller.text)!)
                            .toList();
                        if (variants
                                .map((option) => option.label.toLowerCase())
                                .toSet()
                                .length !=
                            variants.length) {
                          notice(
                            context,
                            'Give each size or pack a different name.',
                          );
                          return;
                        }
                        final item = widget.item;
                        setState(() => saving = true);
                        try {
                          await shop.editProduct(
                            Product(
                              id:
                                  item?.id ??
                                  'product-${DateTime.now().microsecondsSinceEpoch}',
                              name: name.text.trim(),
                              description: description.text.trim(),
                              category: category,
                              photo: item?.photo ?? '',
                              uploadedPhoto: uploaded,
                              stock: int.tryParse(stock.text),
                              options: variants,
                              featured: featured,
                              active: active,
                              seasonal: item?.seasonal ?? false,
                              sundae: item?.sundae ?? false,
                              fondant: item?.fondant ?? false,
                            ),
                          );
                          if (context.mounted) Navigator.pop(context);
                        } catch (error) {
                          if (context.mounted) {
                            notice(context, error.toString());
                          }
                        } finally {
                          if (mounted) setState(() => saving = false);
                        }
                      },
                child: const Text('Save product'),
              ),
              if (shop.connected && widget.item != null)
                TextButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final approved = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text(
                                'Remove product from the shop?',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('Keep'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(context, true),
                                  child: const Text('Remove'),
                                ),
                              ],
                            ),
                          );
                          if (approved != true || !context.mounted) return;
                          try {
                            await shop.remoteAction(
                              'DELETE',
                              'products/${widget.item!.id}',
                              shop: true,
                            );
                            if (context.mounted) Navigator.pop(context);
                          } catch (error) {
                            if (context.mounted) {
                              notice(context, error.toString());
                            }
                          }
                        },
                  child: const Text('Remove product from shop'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SupportSettings extends StatefulWidget {
  const _SupportSettings();
  @override
  State<_SupportSettings> createState() => _SupportSettingsState();
}

class _SupportSettingsState extends State<_SupportSettings> {
  final form = GlobalKey<FormState>();
  late final email = TextEditingController(
    text: ShopScope.read(context).supportEmail,
  );
  late final policies = TextEditingController(
    text: ShopScope.read(context).policies.entries
        .map((entry) => '${entry.key}: ${entry.value}')
        .join('\n'),
  );

  @override
  void dispose() {
    email.dispose();
    policies.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    return Bounded(
      child: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const TitleText('Support settings', size: 26),
            const SizedBox(height: 9),
            TextFormField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Bakery support email',
              ),
              validator: (value) =>
                  RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                      .hasMatch(value?.trim() ?? '')
                  ? null
                  : 'Enter a valid email address.',
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: policies,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Additional chatbot policies',
                hintText: 'One per line, e.g. Delivery fee: Contact the bakery for a quote.',
              ),
              validator: (value) {
                for (final line in (value ?? '').split('\n')) {
                  if (line.trim().isEmpty) continue;
                  final divider = line.indexOf(':');
                  if (divider < 1 ||
                      line.substring(divider + 1).trim().isEmpty) {
                    return 'Use Topic: policy text on each line.';
                  }
                }
                return null;
              },
            ),
            const SizedBox(height: 9),
            FilledButton(
              onPressed: () async {
                if (!(form.currentState?.validate() ?? false)) return;
                final entries = <String, String>{};
                for (final line
                    in policies.text
                        .split('\n')
                        .where((line) => line.trim().isNotEmpty)) {
                  final divider = line.indexOf(':');
                  entries[line.substring(0, divider).trim()] = line
                      .substring(divider + 1)
                      .trim();
                }
                try {
                  await shop.editSupport(email.text.trim(), entries);
                  if (context.mounted) {
                    notice(context, 'Support settings saved.');
                  }
                } catch (error) {
                  if (context.mounted) notice(context, error.toString());
                }
              },
              child: const Text('Save support settings'),
            ),
            const SizedBox(height: 16),
            const TitleText('Saved support requests', size: 24),
            const SizedBox(height: 8),
            if (shop.requests.isEmpty)
              Text(
                'No support requests on this device.',
                style: TextStyle(color: context.bakeryColors.onSurfaceVariant),
              ),
            for (final request in shop.requests) ...[
              Panel(
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(request['subject'] ?? 'Support request'),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SelectableText(request['body'] ?? ''),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }
}
