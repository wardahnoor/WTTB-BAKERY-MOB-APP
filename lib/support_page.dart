import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'bakery_api.dart';
import 'design.dart';
import 'connected_pages.dart';
import 'store.dart';

import 'support.dart';

final _bakeryInstagramChat = Uri.https('ig.me', '/m/wardatriestobake');

class SupportView extends StatefulWidget {
  const SupportView({super.key});
  @override
  State<SupportView> createState() => _SupportViewState();
}

class _SupportViewState extends State<SupportView> {
  final message = TextEditingController();
  final scroll = ScrollController();
  final messages = <({String question, SupportReply? reply})>[];
  bool waiting = false;

  @override
  void dispose() {
    message.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _bottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && scroll.hasClients) {
      scroll.animateTo(
        scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  });

  Future<void> ask(String text) async {
    final question = text.trim();
    if (question.isEmpty || waiting) return;
    final assistant = BakerySupport(ShopScope.read(context));
    final orderReference = messages.lastOrNull?.reply?.orderReference;
    message.clear();
    setState(() {
      waiting = true;
      messages.add((question: question, reply: null));
    });
    _bottom();
    SupportReply reply;
    try {
      reply = await assistant.answer(question, orderReference: orderReference);
    } catch (_) {
      reply = const SupportReply(
        'Bakery information is temporarily unavailable. Tap Contact bakery or Chat on Instagram for help.',
        needsHelp: true,
      );
    }
    if (!mounted) return;
    setState(() {
      waiting = false;
      messages[messages.length - 1] = (question: question, reply: reply);
    });
    _bottom();
  }

  Future<void> _chatOnInstagram() async {
    try {
      if (await launchUrl(
        _bakeryInstagramChat,
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      // Show the handle so the customer can open Instagram directly.
    }
    if (mounted) {
      notice(context, 'Open Instagram and message @wardatriestobake.');
    }
  }

  @override
  Widget build(BuildContext context) => Bounded(
    child: Column(
      children: [
        Expanded(
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
            children: [
              Panel(
                color: context.bakeryColors.secondaryContainer,
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: context.bakeryColors.surfaceContainerLow,
                      foregroundColor:
                          context.bakeryColors.onSecondaryContainer,
                      child: const Icon(Icons.support_agent_rounded),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const TitleText('Bakery help', size: 26),
                          const SizedBox(height: 4),
                          Text(
                            'Ask about your order, the menu, or a custom cake.',
                            style: TextStyle(
                              color: context.bakeryColors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 7,
                runSpacing: 2,
                children: [
                  ActionChip(
                    label: const Text('Track order'),
                    onPressed: waiting ? null : () => ask('Where is my order?'),
                  ),
                  if (ShopScope.of(context).connected)
                    ActionChip(
                      label: const Text('My tickets'),
                      onPressed: () => openPage(context, const TicketsPage()),
                    ),
                  ActionChip(
                    label: const Text('Delivery days'),
                    onPressed: waiting
                        ? null
                        : () => ask('What days do you deliver?'),
                  ),
                  ActionChip(
                    label: const Text('Customize cake'),
                    onPressed: () => openPage(context, const CustomCakePage()),
                  ),
                  ActionChip(
                    label: const Text('Report damage'),
                    onPressed: () => openPage(
                      context,
                      const SupportRequestPage(damage: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final entry in messages) ...[
                Align(
                  alignment: Alignment.centerRight,
                  child: Panel(
                    color: context.bakeryColors.tertiaryContainer,
                    child: Text(entry.question),
                  ),
                ),
                const SizedBox(height: 7),
                if (entry.reply case final reply?)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            reply.text.replaceAll('**', ''),
                            style: const TextStyle(height: 1.45),
                          ),
                          if (reply.sources.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              reply.sources.join(' · '),
                              style: TextStyle(
                                color: context.bakeryColors.onSurfaceVariant,
                                fontSize: 11,
                              ),
                            ),
                          ],
                          if (reply.needsHelp)
                            TextButton.icon(
                              onPressed: () => openPage(
                                context,
                                SupportRequestPage(
                                  initial: entry.question,
                                  orderNumber: reply.orderReference ?? '',
                                  damage: RegExp(
                                    r'damag|broken|crush|smash|ruin',
                                    caseSensitive: false,
                                  ).hasMatch(entry.question),
                                ),
                              ),
                              icon: const Icon(Icons.mail_outline),
                              label: const Text('Contact bakery'),
                            ),
                          for (final item in reply.recommendations)
                            TextButton.icon(
                              icon: const Icon(
                                Icons.add_shopping_cart_outlined,
                              ),
                              label: Text(
                                '${item['name']} · ${item['option']} · Rs ${item['price']}',
                              ),
                              onPressed: () {
                                final shop = ShopScope.read(context);
                                final problem = shop.add(
                                  CartLine(
                                    item['productId'] as String,
                                    item['option'] as String,
                                    1,
                                    '',
                                    false,
                                  ),
                                );
                                notice(
                                  context,
                                  problem ?? 'Added to your bag.',
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  )
                else
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Panel(
                      child: Text('Checking the bakery information…'),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
        TextButton.icon(
          onPressed: _chatOnInstagram,
          icon: const Icon(Icons.chat_bubble_outline, size: 17),
          label: const Text('Chat on Instagram'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(15, 0, 11, 9),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: message,
                  maxLength: 500,
                  textInputAction: TextInputAction.send,
                  onSubmitted: ask,
                  decoration: const InputDecoration(
                    hintText: 'Ask a question',
                    counterText: '',
                  ),
                ),
              ),
              const SizedBox(width: 5),
              IconButton.filled(
                tooltip: 'Send message',
                icon: const Icon(Icons.arrow_upward),
                onPressed: waiting ? null : () => ask(message.text),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class CustomCakePage extends StatelessWidget {
  const CustomCakePage({
    super.key,
    this.product,
    this.isCake = true,
    this.notes = '',
  });
  final String? product;
  final bool isCake;
  final String notes;
  @override
  Widget build(BuildContext context) => SupportRequestPage(
    custom: isCake,
    product: product,
    initial: [
      if (!isCake && product != null) 'I’d like a quote for $product.',
      if (notes.isNotEmpty) notes,
    ].join('\n'),
  );
}

class SupportRequestPage extends StatefulWidget {
  const SupportRequestPage({
    super.key,
    this.damage = false,
    this.custom = false,
    this.initial = '',
    this.product,
    this.orderNumber = '',
  });
  final bool damage, custom;
  final String initial;
  final String? product;
  final String orderNumber;

  @override
  State<SupportRequestPage> createState() => _SupportRequestPageState();
}

class _SupportRequestPageState extends State<SupportRequestPage> {
  static const relay = String.fromEnvironment('WTTB_SUPPORT_ENDPOINT');
  final form = GlobalKey<FormState>();
  late final details = TextEditingController(text: widget.initial);
  final contact = TextEditingController();
  late final order = TextEditingController(text: widget.orderNumber);
  final event = TextEditingController();
  final size = TextEditingController();
  final flavour = TextEditingController();
  final design = TextEditingController();
  String? damageCause;
  String? wantsFix;
  DateTime? date;
  bool sending = false;
  String? savedBody;
  bool deliveredToRelay = false;

  @override
  void dispose() {
    for (final controller in [
      details,
      contact,
      order,
      event,
      size,
      flavour,
      design,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  String? requiredValue(String? value) => value == null || value.trim().isEmpty
      ? 'Please complete this field.'
      : null;

  Widget field(
    TextEditingController controller,
    String label, {
    bool required = false,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: controller,
      maxLines: lines,
      validator: required ? requiredValue : null,
      decoration: InputDecoration(labelText: label),
    ),
  );

  String get title => widget.damage
      ? 'Report a damaged cake'
      : widget.custom
      ? 'Customize a cake'
      : 'Contact the bakery';
  String get subject =>
      widget.damage ? 'WTTB damaged cake request' : 'WTTB support request';

  Future<void> _openInstagramRequest(DateTime requestedDate) async {
    final message = [
      'Hi Warda! I’d like a quote for a custom cake.',
      if (widget.product != null) 'Design reference: ${widget.product}',
      'Occasion: ${event.text.trim()}',
      'Needed on: ${dateKey(requestedDate)}',
      'Size or servings: ${size.text.trim()}',
      'Flavour: ${flavour.text.trim()}',
      if (design.text.trim().isNotEmpty)
        'Colours, design or cake message: ${design.text.trim()}',
      if (details.text.trim().isNotEmpty) 'Notes: ${details.text.trim()}',
    ].join('\n');
    setState(() => sending = true);
    try {
      await Clipboard.setData(ClipboardData(text: message));
      if (!mounted) return;
      setState(() => savedBody = message);
      final opened = await launchUrl(
        _bakeryInstagramChat,
        mode: LaunchMode.externalApplication,
      );
      if (mounted) {
        notice(
          context,
          opened
              ? 'Request copied. Paste it into the chat and tap Send.'
              : 'Request copied. Open Instagram and message @wardatriestobake.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => savedBody = message);
        notice(context, 'Open Instagram and use the request text below.');
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<bool> _sendToRelay(Uri endpoint, String body) async {
    try {
      final response = await http
          .post(
            endpoint,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'subject': subject, 'message': body}),
          )
          .timeout(const Duration(seconds: 10));
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<void> submit() async {
    if (!(form.currentState?.validate() ?? false)) return;
    if (widget.custom) {
      final requestedDate = date;
      if (requestedDate == null) {
        notice(context, 'Choose the date you need the cake.');
        return;
      }
      await _openInstagramRequest(requestedDate);
      return;
    }
    final shop = ShopScope.read(context);
    if (shop.connected && (!await requireAccount(context) || !mounted)) return;
    final body = [
      if (widget.product != null) 'Product: ${widget.product}',
      'Reply to: ${contact.text.trim()}',
      if (order.text.trim().isNotEmpty) 'Order: ${order.text.trim()}',
      if (widget.damage) ...[
        'What happened: $damageCause',
        'Would like the bakery to fix it: $wantsFix',
      ],
      if (details.text.trim().isNotEmpty)
        'Customer notes: ${details.text.trim()}',
    ].join('\n');
    setState(() => sending = true);
    try {
      if (shop.connected) {
        final response = await shop.remoteAction(
          'POST',
          'complaints',
          body: {
            'orderId': order.text.trim(),
            'message': body,
            'kind': widget.damage ? 'complaint' : 'general',
          },
        );
        if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
        setState(() {
          deliveredToRelay = true;
          savedBody = body;
        });
        notice(
          context,
          '${response['category']} ticket submitted to the bakery.',
        );
        await openPage(context, const TicketsPage());
        return;
      }
      if (savedBody != body) {
        await shop.saveRequest(subject, body);
        savedBody = body;
      }
      final endpoint = Uri.tryParse(relay);
      if (endpoint != null &&
          endpoint.scheme == 'https' &&
          endpoint.host.isNotEmpty) {
        if (await _sendToRelay(endpoint, body)) {
          if (!mounted) return;
          setState(() => deliveredToRelay = true);
          notice(context, 'Your request was sent to the bakery.');
          return;
        }
        if (mounted) {
          notice(
            context,
            'The bakery email service is unavailable. Opening an email draft.',
          );
        }
      }
      final query =
          'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body)}';
      final draft = Uri(
        scheme: 'mailto',
        path: shop.supportEmail,
        query: query,
      );
      if (!await launchUrl(draft, mode: LaunchMode.externalApplication)) {
        if (mounted) {
          notice(
            context,
            'No email app opened. Copy the request to send it to ${shop.supportEmail}.',
          );
        }
      } else if (mounted) {
        notice(context, 'Email draft opened. Tap Send in your email app.');
      }
    } catch (error) {
      if (mounted) {
        notice(
          context,
          shop.connected
              ? error.toString()
              : 'Couldn’t open email. You can copy the saved request below.',
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    return Scaffold(
      appBar: BakeryPageBar(title: Text(title)),
      body: Bounded(
        child: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Panel(
                color: widget.damage
                    ? context.bakeryColors.tertiaryContainer
                    : context.bakeryColors.secondaryContainer,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TitleText(widget.product ?? title, size: 25),
                    const SizedBox(height: 7),
                    Text(
                      widget.custom
                          ? 'Share the flavour, size and design you have in mind. The bakery will reply on Instagram with a quote.'
                          : widget.damage
                          ? 'Share what happened so the bakery owner can review your cake and help.'
                          : 'Send your question to the bakery owner at ${shop.supportEmail}.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 13),
              if (widget.damage) ...[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: damageCause,
                  decoration: const InputDecoration(
                    labelText: 'When did the damage happen?',
                  ),
                  validator: requiredValue,
                  onChanged: (value) => setState(() => damageCause = value),
                  items: const [
                    DropdownMenuItem(
                      value: 'Arrived damaged',
                      child: Text('I received it damaged'),
                    ),
                    DropdownMenuItem(
                      value: 'Damaged after delivery',
                      child: Text('It was damaged after I received it'),
                    ),
                    DropdownMenuItem(
                      value: 'Unsure',
                      child: Text('I’m unsure'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: wantsFix,
                  decoration: const InputDecoration(
                    labelText: 'Would you like the bakery to fix it?',
                  ),
                  validator: requiredValue,
                  onChanged: (value) => setState(() => wantsFix = value),
                  items: const [
                    DropdownMenuItem(value: 'Yes', child: Text('Yes, please')),
                    DropdownMenuItem(
                      value: 'No',
                      child: Text('No, I want to report it'),
                    ),
                    DropdownMenuItem(
                      value: 'Discuss options',
                      child: Text('I’d like to discuss options'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              if (widget.custom) ...[
                field(event, 'Occasion', required: true),
                field(size, 'Size or number of servings', required: true),
                field(flavour, 'Flavour', required: true),
                field(design, 'Colours, design and cake message', lines: 2),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined),
                  onPressed: () async {
                    final today = DateUtils.dateOnly(DateTime.now());
                    final selected = await showDatePicker(
                      context: context,
                      firstDate: today,
                      lastDate: today.add(const Duration(days: 365)),
                      initialDate: date ?? today,
                    );
                    if (mounted && selected != null) {
                      setState(() => date = selected);
                    }
                  },
                  label: Text(
                    date == null
                        ? 'Choose the date you need the cake'
                        : MaterialLocalizations.of(context)
                              .formatFullDate(date!),
                  ),
                ),
                const SizedBox(height: 10),
              ] else ...[
                field(order, 'Order number (optional)'),
                field(contact, 'Your email or phone number', required: true),
              ],
              field(
                details,
                widget.custom || widget.damage
                    ? 'Anything else? (optional)'
                    : 'How can we help?',
                required: !widget.custom && !widget.damage,
                lines: 3,
              ),
              FilledButton.icon(
                icon: Icon(
                  widget.custom ? Icons.send_outlined : Icons.mail_outline,
                ),
                onPressed: sending || deliveredToRelay ? null : submit,
                label: Text(
                  deliveredToRelay
                      ? 'Request sent'
                      : sending
                      ? 'Preparing request…'
                      : widget.custom
                      ? 'Copy request & open Instagram'
                      : relay.isEmpty && !shop.connected
                      ? 'Open email draft'
                      : 'Send request',
                ),
              ),
              if (widget.custom) ...[
                const SizedBox(height: 8),
                const Text(
                  'Paste the request into your chat with @wardatriestobake, then tap Send.',
                ),
                if (savedBody case final message?) ...[
                  const SizedBox(height: 10),
                  Panel(child: SelectableText(message)),
                ],
              ] else if (savedBody != null && !deliveredToRelay)
                TextButton(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: savedBody!));
                    if (context.mounted) notice(context, 'Request copied.');
                  },
                  child: const Text('Copy request'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
