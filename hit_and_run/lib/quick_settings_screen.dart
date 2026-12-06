import 'package:flutter/material.dart';
import 'quick_settings.dart';
import 'telegram.dart';

class QuickSettingsScreen extends StatefulWidget {
  const QuickSettingsScreen({super.key});

  @override
  State<QuickSettingsScreen> createState() => _QuickSettingsScreenState();
}

class _QuickSettingsScreenState extends State<QuickSettingsScreen> {
  final s = QuickSettings.i;
  late final TextEditingController _name = TextEditingController(text: s.techName);
  late final TextEditingController _token = TextEditingController(text: s.botToken);
  late final TextEditingController _chat = TextEditingController(text: s.chatId);
  bool _hide = true;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _token.dispose();
    _chat.dispose();
    super.dispose();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _saveAll() async {
    s.techName = _name.text.trim();
    s.botToken = _token.text.trim();
    s.chatId = _chat.text.trim();
    await s.save();
  }

  Future<void> _findChats() async {
    if (_token.text.trim().isEmpty) {
      _toast('Paste the bot token first');
      return;
    }
    setState(() => _busy = true);
    final r = await Telegram.findChats(_token.text.trim());
    if (!mounted) return;
    setState(() => _busy = false);
    if (r.error != null || r.chats.isEmpty) {
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('No chats found'),
          content: Text(r.error ??
              'Add the bot to your group, send any message in the group, then tap this again.'),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      );
      return;
    }
    final picked = await showDialog<TgChat>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('Pick the group'),
        children: [
          for (final c in r.chats)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, c),
              child: Text('${c.title}  (${c.type})'),
            ),
        ],
      ),
    );
    if (picked != null) setState(() => _chat.text = picked.id);
  }

  Future<void> _test() async {
    await _saveAll();
    if (!s.telegramReady) {
      _toast('Enter bot token and chat id first');
      return;
    }
    setState(() => _busy = true);
    final r = await Telegram.sendMessage(s.botToken, s.chatId, 'Hit and Run connected');
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(r.ok ? 'Test message sent' : r.message);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Quick snag settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(
                labelText: 'Your name (shown as "Reported by")', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 24),
          const Text('Telegram auto-send', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(
            controller: _token,
            obscureText: _hide,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Bot token',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hide = !_hide),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _chat,
            decoration: const InputDecoration(
                labelText: 'Group chat id (e.g. -1001234567890)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : _findChats,
                icon: const Icon(Icons.search),
                label: const Text('Find chat id'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _test,
                icon: const Icon(Icons.send),
                label: const Text('Send test'),
              ),
            ],
          ),
          if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          const SizedBox(height: 8),
          const ExpansionTile(
            title: Text('How to set up Telegram'),
            childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('1. In Telegram open @BotFather, send /newbot and follow the steps. '
                  'Copy the token it gives you.\n\n'
                  '2. Create your team group and add the new bot to it (make it admin if it '
                  'cannot see messages).\n\n'
                  '3. Send any message in the group, then tap "Find chat id" here and pick the group.\n\n'
                  '4. Tap "Send test" to confirm.\n\n'
                  'Keep the token private: anyone who has it can post in your group.'),
            ],
          ),
          const ExpansionTile(
            title: Text('WhatsApp group / community'),
            childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('WhatsApp opens its share screen with the photo and text ready. '
                  'Pick your group or community chat and tap Send. Pin that chat to the top '
                  'of WhatsApp so it is always the first one you see.\n\n'
                  'In a Community, choose the sub-group you want. The Announcements group '
                  'only accepts messages from admins.'),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () async {
              await _saveAll();
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
