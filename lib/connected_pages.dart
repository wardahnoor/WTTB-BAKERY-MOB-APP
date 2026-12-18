import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'bakery_api.dart';
import 'catalog.dart';
import 'design.dart';
import 'google_auth.dart';
import 'store.dart';

Future<bool> requireAccount(BuildContext context) async {
  final shop = ShopScope.read(context);
  if (!shop.connected || shop.account != null) return true;
  return await openPage<bool>(context, const SignInPage()) == true;
}

class SignInPage extends StatefulWidget {
  const SignInPage({super.key, this.owner = false});
  final bool owner;
  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController();
  final password = TextEditingController();
  final name = TextEditingController();
  final phone = TextEditingController();
  bool signup = false;
  bool busy = false;
  String? problem;
  String? pendingGoogleToken;

  @override
  void dispose() {
    for (final controller in [email, password, name, phone]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    final shop = ShopScope.read(context);
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      await shop.signIn(
        email.text.trim(),
        password.text,
        owner: widget.owner,
        name: signup ? name.text.trim() : null,
        contact: signup ? phone.text.trim() : null,
      );
      if (!mounted) return;
      closeCurrentPage(context, true);
    } catch (error) {
      if (mounted) setState(() => problem = error.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submitGoogle() async {
    final shop = ShopScope.read(context);
    final linking = pendingGoogleToken != null;
    if (linking && password.text.trim().isEmpty) {
      setState(
        () => problem = 'Enter your existing WTTB password to link Google.',
      );
      return;
    }
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final token =
          pendingGoogleToken ?? await GoogleAuth.idToken(shop.api!.base);
      if (token == null || !mounted) return;
      try {
        await shop.signInGoogle(
          token,
          password: linking ? password.text : null,
        );
      } on BakeryApiError catch (error) {
        if (!mounted) return;
        if (error.status == 409 && !linking) {
          setState(() {
            pendingGoogleToken = token;
            signup = false;
            problem = error.message;
          });
          return;
        }
        if (error.status != 401 ||
            !linking ||
            error.message != 'Your WTTB password did not match.') {
          pendingGoogleToken = null;
        }
        rethrow;
      }
      if (mounted) closeCurrentPage(context, true);
    } catch (error) {
      if (mounted) setState(() => problem = error.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String? requiredValue(String? value) =>
      (value ?? '').trim().isEmpty ? 'Complete this field.' : null;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: BakeryPageBar(
      title: Text(widget.owner ? 'Bakery owner login' : 'Your WTTB account'),
    ),
    body: Bounded(
      width: 480,
      child: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Panel(
              color: context.bakeryColors.secondaryContainer,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TitleText(signup ? 'Join WTTB' : 'Welcome to WTTB', size: 28),
                  const SizedBox(height: 6),
                  Text(
                    widget.owner ? 'Manage your bakery orders and inventory.' : 'Sign in to save orders, track deliveries and get help.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (signup) ...[
              TextFormField(
                controller: name,
                validator: requiredValue,
                decoration: const InputDecoration(labelText: 'Full name'),
              ),
              const SizedBox(height: 9),
              TextFormField(
                controller: phone,
                validator: requiredValue,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone number'),
              ),
              const SizedBox(height: 9),
            ],
            TextFormField(
              controller: email,
              validator: requiredValue,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            const SizedBox(height: 9),
            TextFormField(
              controller: password,
              obscureText: true,
              validator: (value) {
                if (requiredValue(value) != null) return requiredValue(value);
                if (signup &&
                    ((value?.length ?? 0) < 8 ||
                        !RegExp(r'\d').hasMatch(value ?? ''))) {
                  return 'Use at least 8 characters and include a number.';
                }
                return null;
              },
              decoration: const InputDecoration(labelText: 'Password'),
            ),
            if (problem != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  problem!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: busy ? null : submit,
              child: Text(
                busy
                    ? 'Connecting…'
                    : signup
                    ? 'Create account'
                    : 'Sign in',
              ),
            ),
            if (!widget.owner && GoogleAuth.supported) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: busy ? null : submitGoogle,
                child: Text(
                  pendingGoogleToken == null
                      ? 'Continue with Google'
                      : 'Link Google account',
                ),
              ),
            ],
            if (!widget.owner)
              TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                        signup = !signup;
                        problem = null;
                        pendingGoogleToken = null;
                      }),
                child: Text(
                  signup
                      ? 'Already signed up? Sign in'
                      : 'New to WTTB? Create an account',
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, required this.account, this.radius = 15});
  final Map<String, dynamic>? account;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final name = (account?['name'] as String? ?? '').trim();
    final email = (account?['email'] as String? ?? '').trim();
    final label = name.isEmpty ? email : name;
    return CircleAvatar(
      radius: radius,
      backgroundColor: context.bakeryColors.secondaryContainer,
      foregroundColor: context.bakeryColors.onSecondaryContainer,
      child: label.isEmpty
          ? const Icon(Icons.person_outline, size: 19)
          : Text(
              label.characters.first.toUpperCase(),
              style: TextStyle(fontSize: radius, fontWeight: FontWeight.w800),
            ),
    );
  }
}

class AccountPage extends StatefulWidget {
  const AccountPage({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final name = TextEditingController();
  final phone = TextEditingController();
  final addresses = TextEditingController();
  String? editingAccountId;
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    addresses.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    final account = shop.account;
    if (account == null) {
      final signIn = EmptyPanel(
        Icons.person_outline,
        'Your WTTB account',
        'Sign in to view your orders and addresses.',
        action: Column(
          children: [
            FilledButton(
              onPressed: () => openPage(context, const SignInPage()),
              child: const Text('Sign in'),
            ),
            if (widget.embedded && shop.canChangeServer)
              TextButton(
                onPressed: () =>
                    openPage(context, const ServerConnectionPage()),
                child: const Text('Change server'),
              ),
          ],
        ),
      );
      if (widget.embedded) return signIn;
      return Scaffold(
        appBar: BakeryPageBar(
          title: const Text('Account'),
          actions: [
            if (shop.canChangeServer)
              IconButton(
                tooltip: 'Change server',
                icon: const Icon(Icons.settings_ethernet),
                onPressed: () =>
                    openPage(context, const ServerConnectionPage()),
              ),
          ],
        ),
        body: signIn,
      );
    }
    final accountId = account['id'] as String;
    final editing = editingAccountId == accountId;
    final savedPhone = account['phone'] as String;
    final savedAddresses = (account['addresses'] as List).cast<String>();
    final profile = Bounded(
      width: 580,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AccountAvatar(account: account, radius: 30),
                const SizedBox(height: 12),
                TitleText(account['name'] as String),
                Text(account['email'] as String),
                const SizedBox(height: 9),
                Text(savedPhone.isEmpty ? 'No phone number added' : savedPhone),
                Text(
                  savedAddresses.isEmpty
                      ? 'No saved delivery addresses'
                      : savedAddresses.join('\n'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (!editing)
            FilledButton.icon(
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit profile'),
              onPressed: () => setState(() {
                name.text = account['name'] as String;
                phone.text = savedPhone;
                addresses.text = savedAddresses.join('\n');
                editingAccountId = accountId;
              }),
            ),
          if (editing) ...[
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Full name'),
            ),
            const SizedBox(height: 9),
            TextField(
              controller: phone,
              decoration: const InputDecoration(labelText: 'Phone number'),
            ),
            const SizedBox(height: 9),
            TextField(
              controller: addresses,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Delivery addresses',
                hintText: 'One address per line',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setState(() => busy = true);
                      try {
                        await shop.remoteAction(
                          'PUT',
                          'profile',
                          body: {
                            'name': name.text.trim(),
                            'phone': phone.text.trim(),
                            'addresses': addresses.text
                                .split('\n')
                                .map((line) => line.trim())
                                .where((line) => line.isNotEmpty)
                                .toList(),
                          },
                        );
                        if (context.mounted) {
                          setState(() => editingAccountId = null);
                          notice(context, 'Profile saved.');
                        }
                      } catch (error) {
                        if (context.mounted) notice(context, error.toString());
                      } finally {
                        if (mounted) setState(() => busy = false);
                      }
                    },
              child: const Text('Save profile'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() => editingAccountId = null),
              child: const Text('Cancel editing'),
            ),
          ],
          TextButton.icon(
            onPressed: () => openPage(context, const NoticePage()),
            icon: const Icon(Icons.notifications_outlined),
            label: const Text('Notifications'),
          ),
          OutlinedButton(
            onPressed: busy
                ? null
                : () async {
                    setState(() => editingAccountId = null);
                    await shop.signOut();
                    if (context.mounted && !widget.embedded) {
                      closeCurrentPage(context);
                    }
                  },
            child: const Text('Sign out'),
          ),
          if (!shop.isOwner)
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      final withGoogle = account['hasPassword'] == false;
                      final value = await showDialog<String>(
                        context: context,
                        builder: (_) =>
                            _DeleteAccountDialog(withGoogle: withGoogle),
                      );
                      if (value == null || !context.mounted) return;
                      setState(() => busy = true);
                      try {
                        final credential = withGoogle
                            ? await GoogleAuth.idToken(shop.api!.base)
                            : value;
                        if (credential == null || !context.mounted) return;
                        await shop.remoteAction(
                          'DELETE',
                          'profile',
                          body: {
                            if (withGoogle)
                              'idToken': credential
                            else
                              'password': credential,
                          },
                        );
                        await shop.signOut();
                        if (context.mounted) {
                          setState(() => editingAccountId = null);
                          if (!widget.embedded) closeCurrentPage(context);
                        }
                      } catch (error) {
                        if (context.mounted) {
                          notice(context, error.toString());
                        }
                      } finally {
                        if (mounted) setState(() => busy = false);
                      }
                    },
              child: const Text('Delete account'),
            ),
        ],
      ),
    );
    if (widget.embedded) return profile;
    return Scaffold(
      appBar: const BakeryPageBar(title: Text('Account')),
      body: profile,
    );
  }
}

class ServerConnectionPage extends StatefulWidget {
  const ServerConnectionPage({super.key});
  @override
  State<ServerConnectionPage> createState() => _ServerConnectionPageState();
}

class _ServerConnectionPageState extends State<ServerConnectionPage> {
  late final address = TextEditingController(
    text: ShopScope.read(context).api?.base.toString(),
  );
  bool busy = false;
  @override
  void dispose() {
    address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const BakeryPageBar(title: Text('Bakery server')),
    body: Bounded(
      width: 580,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text(
            'Enter the server address shown on your PC. Switching servers signs you out.',
          ),
          const SizedBox(height: 10),
          TextField(
            controller: address,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Server address',
              hintText: 'http://192.168.1.10:8787',
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setState(() => busy = true);
                    try {
                      await ShopScope.read(context).changeServer(address.text);
                      if (context.mounted) closeCurrentPage(context);
                    } catch (error) {
                      if (context.mounted) notice(context, error.toString());
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: const Text('Save connection'),
          ),
        ],
      ),
    ),
  );
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog({required this.withGoogle});
  final bool withGoogle;
  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final password = TextEditingController();
  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Delete your account?'),
    content: widget.withGoogle
        ? const Text('Confirm with Google to delete your WTTB account.')
        : TextField(
            controller: password,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Confirm your password',
            ),
          ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Keep account'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, password.text),
        child: Text(
          widget.withGoogle ? 'Confirm with Google' : 'Delete account',
        ),
      ),
    ],
  );
}

class NoticePage extends StatelessWidget {
  const NoticePage({super.key});
  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    return Scaffold(
      appBar: const BakeryPageBar(title: Text('Notifications')),
      body: RefreshIndicator(
        onRefresh: shop.refreshRemote,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(18),
          children: [
            if (shop.isOwner && shop.connected) ...[
              FilledButton.icon(
                icon: const Icon(Icons.campaign_outlined),
                label: const Text('Send announcement'),
                onPressed: () async {
                  final recipients = await showDialog<int>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => _AnnouncementDialog(shop: shop),
                  );
                  if (context.mounted && recipients != null) {
                    notice(
                      context,
                      recipients == 0
                          ? 'There are no customer accounts yet.'
                          : 'Announcement sent to $recipients customer accounts.',
                    );
                  }
                },
              ),
              const SizedBox(height: 9),
            ],
            if (shop.supportsPhoneAlerts) ...[
              OutlinedButton.icon(
                icon: const Icon(Icons.notifications_active_outlined),
                onPressed: shop.alertsEnabled
                    ? null
                    : () async {
                        final enabled = await shop.enableAlerts();
                        if (context.mounted && !enabled) {
                          notice(
                            context,
                            'Android notifications are disabled.',
                          );
                        }
                      },
                label: Text(
                  shop.alertsEnabled
                      ? 'Phone alerts enabled'
                      : 'Enable phone alerts while WTTB is open',
                ),
              ),
              const SizedBox(height: 9),
            ],
            if (shop.notifications.isEmpty)
              const EmptyPanel(
                Icons.notifications_none,
                'No updates yet',
                'Order updates, support replies, and bakery announcements will appear here.',
              ),
            for (final item in shop.notifications) ...[
              Panel(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    item['seen'] == true
                        ? Icons.notifications_none
                        : Icons.notifications_active_outlined,
                  ),
                  title: Text(item['title'] as String),
                  subtitle: Text(item['message'] as String),
                  onTap: () async {
                    try {
                      await shop.remoteAction(
                        'PUT',
                        'notifications/${item['id']}/read',
                      );
                    } catch (error) {
                      if (context.mounted) notice(context, error.toString());
                    }
                  },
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

class _AnnouncementDialog extends StatefulWidget {
  const _AnnouncementDialog({required this.shop});
  final ShopStore shop;

  @override
  State<_AnnouncementDialog> createState() => _AnnouncementDialogState();
}

class _AnnouncementDialogState extends State<_AnnouncementDialog> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController();
  final message = TextEditingController();
  final key =
      '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
  bool sending = false;
  String? problem;

  @override
  void dispose() {
    title.dispose();
    message.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (sending || !form.currentState!.validate()) return;
    setState(() {
      sending = true;
      problem = null;
    });
    try {
      final result = await widget.shop.remoteAction(
        'POST',
        'notifications/announcements',
        body: {
          'key': key,
          'title': title.text.trim(),
          'message': message.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, result['recipients'] as int);
    } catch (error) {
      if (mounted) setState(() => problem = error.toString());
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  String? requiredText(String? value) =>
      (value ?? '').trim().isEmpty ? 'Complete this field.' : null;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Send to all customers'),
    scrollable: true,
    content: Form(
      key: form,
      child: Column(
        children: [
          TextFormField(
            controller: title,
            enabled: !sending,
            maxLength: 80,
            validator: requiredText,
            decoration: const InputDecoration(labelText: 'Title'),
          ),
          TextFormField(
            controller: message,
            enabled: !sending,
            maxLength: 300,
            maxLines: 3,
            validator: requiredText,
            decoration: const InputDecoration(labelText: 'Message'),
          ),
          if (problem != null) Text(problem!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: sending ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: sending ? null : send,
        child: Text(sending ? 'Sending…' : 'Send'),
      ),
    ],
  );
}

class TicketsPage extends StatelessWidget {
  const TicketsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    return Scaffold(
      appBar: const BakeryPageBar(title: Text('Support tickets')),
      body: shop.account == null
          ? EmptyPanel(
              Icons.support_agent,
              'Your support tickets',
              'Sign in to see the bakery’s replies and your ticket status.',
              action: FilledButton(
                onPressed: () => requireAccount(context),
                child: const Text('Sign in'),
              ),
            )
          : RefreshIndicator(
              onRefresh: shop.refreshRemote,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(18),
                children: [
                  if (shop.complaints.isEmpty)
                    const EmptyPanel(
                      Icons.support_agent,
                      'No support tickets',
                      'Requests sent from Help will appear here.',
                    ),
                  for (final ticket in shop.complaints) ...[
                    Panel(
                      child: ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text(
                          ticket['category'] as String,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${ticket['status']} · ${ticket['priority']} priority',
                        ),
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(ticket['message'] as String),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text('Assistant: ${ticket['reply']}'),
                          ),
                          if ((ticket['ownerResponse'] as String)
                              .isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text('Bakery: ${ticket['ownerResponse']}'),
                            ),
                          ],
                          if (shop.isOwner)
                            TextButton(
                              onPressed: () =>
                                  openPage(context, _TicketEditor(ticket)),
                              child: const Text('Reply or change status'),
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

class _TicketEditor extends StatefulWidget {
  const _TicketEditor(this.ticket);
  final Map<String, dynamic> ticket;
  @override
  State<_TicketEditor> createState() => _TicketEditorState();
}

class _TicketEditorState extends State<_TicketEditor> {
  late final reply = TextEditingController(
    text: widget.ticket['ownerResponse'] as String,
  );
  late String status = widget.ticket['status'] as String;
  bool busy = false;
  @override
  void dispose() {
    reply.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const BakeryPageBar(title: Text('Update support ticket')),
    body: Bounded(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Panel(child: Text(widget.ticket['message'] as String)),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: status,
            decoration: const InputDecoration(labelText: 'Status'),
            items: [
              for (final value in ['Open', 'In review', 'Resolved', 'Archived'])
                DropdownMenuItem(value: value, child: Text(value)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => status = value);
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: reply,
            maxLines: 4,
            maxLength: 1200,
            decoration: const InputDecoration(labelText: 'Reply to customer'),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setState(() => busy = true);
                    try {
                      await ShopScope.read(context).remoteAction(
                        'PUT',
                        'complaints/${widget.ticket['id']}',
                        body: {
                          'status': status,
                          'ownerResponse': reply.text.trim(),
                        },
                      );
                      if (context.mounted) Navigator.pop(context);
                    } catch (error) {
                      if (context.mounted) notice(context, error.toString());
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: const Text('Save ticket'),
          ),
        ],
      ),
    ),
  );
}

class FinancePage extends StatelessWidget {
  const FinancePage({super.key});
  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    final report = shop.report;
    return Scaffold(
      appBar: const BakeryPageBar(title: Text('Sales and expenses')),
      body: Bounded(
        child: RefreshIndicator(
          onRefresh: shop.refreshRemote,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(18),
            children: [
              Panel(
                color: context.bakeryColors.secondaryContainer,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TitleText('Month ${report['month'] ?? ''}', size: 25),
                    const SizedBox(height: 8),
                    Text(
                      'Paid sales   ${money((report['sales'] as int?) ?? 0)}',
                    ),
                    Text(
                      'Expenses   ${money((report['expenses'] as int?) ?? 0)}',
                    ),
                    const Divider(),
                    Text(
                      'Profit / loss   ${money((report['profit'] as int?) ?? 0)}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Today’s orders ${report['today'] ?? 0} · Upcoming ${report['upcoming'] ?? 0} · Unpaid ${report['pendingPayments'] ?? 0}',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => openPage(context, const _ExpenseEditor()),
                icon: const Icon(Icons.add),
                label: const Text('Record an expense'),
              ),
              const SizedBox(height: 10),
              for (final item in shop.expenses) ...[
                Panel(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item['description'] as String),
                    subtitle: Text('${item['category']} · ${item['date']}'),
                    trailing: Text(money(item['amount'] as int)),
                    onTap: () => openPage(context, _ExpenseEditor(item: item)),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ExpenseEditor extends StatefulWidget {
  const _ExpenseEditor({this.item});
  final Map<String, dynamic>? item;
  @override
  State<_ExpenseEditor> createState() => _ExpenseEditorState();
}

class _ExpenseEditorState extends State<_ExpenseEditor> {
  late final description = TextEditingController(
    text: widget.item?['description'] as String?,
  );
  late final amount = TextEditingController(
    text: widget.item?['amount']?.toString(),
  );
  late String category = widget.item?['category'] as String? ?? 'Ingredients';
  late DateTime when =
      DateTime.tryParse(widget.item?['date'] as String? ?? '') ??
      DateTime.now();
  bool busy = false;
  @override
  void dispose() {
    description.dispose();
    amount.dispose();
    super.dispose();
  }

  Future<void> save({bool remove = false}) async {
    final id = widget.item?['id'];
    if (!remove &&
        (description.text.trim().isEmpty ||
            (int.tryParse(amount.text) ?? 0) <= 0)) {
      notice(context, 'Enter a description and a positive amount.');
      return;
    }
    setState(() => busy = true);
    try {
      await ShopScope.read(context).remoteAction(
        remove
            ? 'DELETE'
            : id == null
            ? 'POST'
            : 'PUT',
        id == null ? 'expenses' : 'expenses/$id',
        body: remove
            ? null
            : {
                'date': dateKey(when),
                'category': category,
                'description': description.text.trim(),
                'amount': int.parse(amount.text),
              },
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) notice(context, error.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: BakeryPageBar(
      title: Text(widget.item == null ? 'Record expense' : 'Edit expense'),
    ),
    body: Bounded(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          TextField(
            controller: description,
            decoration: const InputDecoration(labelText: 'Description'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Amount in rupees'),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: category,
            decoration: const InputDecoration(labelText: 'Category'),
            items: [
              for (final value in [
                'Ingredients',
                'Packaging',
                'Delivery',
                'Utilities',
                'Other',
              ])
                DropdownMenuItem(value: value, child: Text(value)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => category = value);
            },
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_month_outlined),
            onPressed: () async {
              final chosen = await showDatePicker(
                context: context,
                initialDate: when,
                firstDate: DateTime(2020),
                lastDate: DateTime(2040),
              );
              if (chosen != null && mounted) setState(() => when = chosen);
            },
            label: Text(MaterialLocalizations.of(context).formatFullDate(when)),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: busy ? null : () => save(),
            child: const Text('Save expense'),
          ),
          if (widget.item != null)
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      final approved = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Delete this expense?'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text('Keep'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(context, true),
                              child: const Text('Delete'),
                            ),
                          ],
                        ),
                      );
                      if (approved == true && mounted) await save(remove: true);
                    },
              child: const Text('Delete expense'),
            ),
        ],
      ),
    ),
  );
}

class ReviewsSection extends StatelessWidget {
  const ReviewsSection(this.productId, {super.key});
  final String productId;
  @override
  Widget build(BuildContext context) {
    final shop = ShopScope.of(context);
    if (!shop.connected) return const SizedBox.shrink();
    final items = shop.reviews.where((item) => item['productId'] == productId);
    final mine = items.where((item) => item['writable'] == true).firstOrNull;
    final canReview = shop.orders.any(
      (item) =>
          item.stage == OrderStage.delivered &&
          item.productIds.contains(productId),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const TitleText('Customer reviews', size: 22),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 7),
            child: Text('No reviews yet.'),
          ),
        for (final item in items)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${item['author']} · ${item['rating']}/5'),
            subtitle: Text(item['comment'] as String),
          ),
        if (canReview)
          TextButton(
            onPressed: () => openPage(context, _ReviewEditor(productId, mine)),
            child: Text(mine == null ? 'Write a review' : 'Edit your review'),
          ),
      ],
    );
  }
}

class _ReviewEditor extends StatefulWidget {
  const _ReviewEditor(this.productId, this.review);
  final String productId;
  final Map<String, dynamic>? review;
  @override
  State<_ReviewEditor> createState() => _ReviewEditorState();
}

class _ReviewEditorState extends State<_ReviewEditor> {
  late int rating = widget.review?['rating'] as int? ?? 5;
  late final comment = TextEditingController(
    text: widget.review?['comment'] as String?,
  );
  bool busy = false;
  @override
  void dispose() {
    comment.dispose();
    super.dispose();
  }

  Future<void> save({bool remove = false}) async {
    setState(() => busy = true);
    try {
      await ShopScope.read(context).remoteAction(
        remove ? 'DELETE' : 'PUT',
        'reviews/${widget.productId}',
        body: remove
            ? null
            : {'rating': rating, 'comment': comment.text.trim()},
        shop: true,
      );
      if (mounted) closeCurrentPage(context);
    } catch (error) {
      if (mounted) notice(context, error.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const BakeryPageBar(title: Text('Your review')),
    body: Bounded(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Wrap(
            children: [
              for (var value = 1; value <= 5; value++)
                IconButton(
                  tooltip: 'Rate $value',
                  onPressed: () => setState(() => rating = value),
                  icon: Icon(value <= rating ? Icons.star : Icons.star_outline),
                ),
            ],
          ),
          TextField(
            controller: comment,
            maxLines: 3,
            maxLength: 360,
            decoration: const InputDecoration(labelText: 'Review'),
          ),
          FilledButton(
            onPressed: busy ? null : () => save(),
            child: const Text('Save review'),
          ),
          if (widget.review != null)
            TextButton(
              onPressed: busy ? null : () => save(remove: true),
              child: const Text('Remove review'),
            ),
        ],
      ),
    ),
  );
}
