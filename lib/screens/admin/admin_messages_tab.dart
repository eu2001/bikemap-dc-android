import '../../localization.dart';
import 'package:flutter/material.dart';

import '../../moderation.dart' show ProfileAvatar;
import '../team_messages_screen.dart' show ChatBubble, ChatInput;
import 'admin_api.dart';
import 'admin_user_file_screen.dart';
import 'admin_users_tab.dart';

/// Opens the admin ↔ user chat. [contextText] (e.g. "Ponto: Praça X") is
/// sent with the next message so the user knows what it is about.
Future<void> openAdminChat(BuildContext context,
        {required String userId,
        String? username,
        String? avatar,
        String? avatarUrl,
        String contextText = ''}) =>
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdminChatScreen(
          userId: userId,
          username: username,
          avatar: avatar,
          avatarUrl: avatarUrl,
          initialContext: contextText,
        ),
      ),
    );

// ── Mensagens tab: conversations ──────────────────────────────────────────────

class AdminInboxTab extends StatefulWidget {
  const AdminInboxTab({super.key});

  @override
  State<AdminInboxTab> createState() => _AdminInboxTabState();
}

class _AdminInboxTabState extends State<AdminInboxTab> {
  List<AdminInboxRow>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await AdminApi.inbox();
      if (mounted) {
        setState(() {
          _rows = rows;
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('admin_inbox error: $e');
      if (mounted) setState(() => _error = adminErrorText(e));
    }
  }

  Future<void> _newConversation() async {
    final user = await Navigator.push<AdminUserRow>(
      context,
      MaterialPageRoute(builder: (_) => const AdminUserPickerScreen()),
    );
    if (user == null || !mounted) return;
    await openAdminChat(context,
        userId: user.userId,
        username: user.username,
        avatar: user.avatar,
        avatarUrl: user.avatarUrl);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Scaffold(
      backgroundColor: adminBg,
      floatingActionButton: FloatingActionButton(
        onPressed: _newConversation,
        tooltip: L('New message', 'Mensaje nuevo'),
        child: const Icon(Icons.add),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(
                L('The user gets a notification and can only reply to you.', 'El usuario recibe una notificación y solo puede responderte a ti.'),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ),
            if (rows == null && _error == null)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (rows == null)
              AdminEmpty(_error!)
            else if (rows.isEmpty)
              AdminEmpty(
                  L('No conversations yet. Tap + to write to a user.', 'Aún no hay conversaciones. Toca + para escribirle a un usuario.'))
            else
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AdminWhiteCard(
                    onTap: () async {
                      await openAdminChat(context,
                          userId: r.userId,
                          username: r.username,
                          avatar: r.avatar,
                          avatarUrl: r.avatarUrl);
                      await _load();
                    },
                    child: Row(
                      children: [
                        ProfileAvatar(
                            avatarUrl: r.avatarUrl,
                            assetAvatar: r.avatar ?? 'bobcat',
                            size: 42),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(r.username ?? '—',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontWeight: r.unread > 0
                                                ? FontWeight.w800
                                                : FontWeight.w600)),
                                  ),
                                  Text(adminAgo(r.lastAt),
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: Colors.grey.shade600)),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                L('${r.lastFromAdmin ? 'You: ' : ''}${r.lastBody}', '${r.lastFromAdmin ? 'Tú: ' : ''}${r.lastBody}'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.grey.shade700),
                              ),
                            ],
                          ),
                        ),
                        if (r.unread > 0)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.red,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text('${r.unread}',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700)),
                          ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

// ── Chat with one user ────────────────────────────────────────────────────────

class AdminChatScreen extends StatefulWidget {
  final String userId;
  final String? username;
  final String? avatar;
  final String? avatarUrl;
  final String initialContext;

  const AdminChatScreen({
    super.key,
    required this.userId,
    this.username,
    this.avatar,
    this.avatarUrl,
    this.initialContext = '',
  });

  @override
  State<AdminChatScreen> createState() => _AdminChatScreenState();
}

class _AdminChatScreenState extends State<AdminChatScreen> {
  List<TeamMessage>? _messages;
  String? _error;
  bool _sending = false;
  late String _context = widget.initialContext;
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await AdminApi.thread(widget.userId);
      if (!mounted) return;
      setState(() {
        _messages = list;
        _error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    } catch (e) {
      debugPrint('admin_thread error: $e');
      if (mounted) setState(() => _error = adminErrorText(e));
    }
  }

  Future<void> _send() async {
    final body = _input.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await AdminApi.send(widget.userId, body, context: _context);
      _input.clear();
      _context = '';
      await _load();
    } catch (e) {
      debugPrint('admin_send_message error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(L('Couldn\'t send. Try again.', 'No se pudo enviar. Inténtalo de nuevo.'))));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = _messages;
    return Scaffold(
      backgroundColor: adminBg,
      appBar: AppBar(
        backgroundColor: adminBg,
        titleSpacing: 0,
        title: InkWell(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => AdminUserFileScreen(userId: widget.userId)),
          ),
          child: Row(
            children: [
              ProfileAvatar(
                  avatarUrl: widget.avatarUrl,
                  assetAvatar: widget.avatar ?? 'bobcat',
                  size: 32),
              const SizedBox(width: 10),
              Flexible(
                child: Text(widget.username ?? L('User', 'Usuario'),
                    overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: messages == null
                  ? (_error != null
                      ? AdminEmpty(_error!)
                      : const Center(child: CircularProgressIndicator()))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: messages.isEmpty
                          ? ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: [
                                AdminEmpty(L('No messages yet.', 'Aún no hay mensajes.')),
                              ],
                            )
                          : ListView.builder(
                              controller: _scroll,
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(12),
                              itemCount: messages.length,
                              itemBuilder: (_, i) => ChatBubble(
                                message: messages[i],
                                mine: messages[i].fromAdmin,
                                teamLabel: widget.username,
                                showRead: true,
                              ),
                            ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                L('The user gets a notification and can only reply to you.', 'El usuario recibe una notificación y solo puede responderte a ti.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ),
            if (_context.isNotEmpty)
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(14, 6, 4, 0),
                child: Row(
                  children: [
                    Icon(Icons.label_outline,
                        size: 16, color: Colors.grey.shade600),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(L('About: $_context', 'Sobre: $_context'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade700)),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close, size: 16),
                      tooltip: L('Remove subject', 'Quitar asunto'),
                      onPressed: () => setState(() => _context = ''),
                    ),
                  ],
                ),
              ),
            ChatInput(
              controller: _input,
              hint: L('Message to ${widget.username ?? 'the user'}…', 'Mensaje para ${widget.username ?? 'el usuario'}…'),
              sending: _sending,
              onSend: _send,
            ),
          ],
        ),
      ),
    );
  }
}
