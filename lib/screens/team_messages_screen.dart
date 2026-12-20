import '../localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import 'admin/admin_api.dart';

// "Mensagens da equipe BikeMap": admin → user conversation. Users can only
// answer a conversation an admin started (they can NOT message each other).
// Backed by my_admin_messages / reply_admin_message (sql/23_admin_tools.sql).

/// Row in Perfil: "Mensagens da equipe" + unread badge.
class TeamMessagesRow extends StatelessWidget {
  const TeamMessagesRow({super.key});

  @override
  Widget build(BuildContext context) {
    final unread = context.select<AppState, int>((s) => s.adminUnread);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => const TeamMessagesScreen())),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            const Icon(Icons.mail_outline, color: Color(0xFF1A56DB)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(L('Team messages', 'Mensajes del equipo'),
                  style: TextStyle(
                      fontSize: 16,
                      color: Color(0xFF1A56DB),
                      fontWeight: FontWeight.w600)),
            ),
            if (unread > 0)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                constraints: const BoxConstraints(minWidth: 24),
                decoration: BoxDecoration(
                  color: Colors.red,
                  borderRadius: BorderRadius.circular(20),
                ),
                alignment: Alignment.center,
                child: Text('$unread',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700)),
              ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, color: Colors.grey.shade400),
          ],
        ),
      ),
    );
  }
}

class TeamMessagesScreen extends StatefulWidget {
  const TeamMessagesScreen({super.key});

  @override
  State<TeamMessagesScreen> createState() => _TeamMessagesScreenState();
}

class _TeamMessagesScreenState extends State<TeamMessagesScreen> {
  List<TeamMessage>? _messages;
  String? _error;
  bool _sending = false;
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
      // Also marks the team's messages as read.
      final list = await AdminApi.myMessages();
      if (!mounted) return;
      setState(() {
        _messages = list;
        _error = null;
      });
      context.read<AppState>().refreshAdminUnread();
      _scrollToEnd();
    } catch (e) {
      debugPrint('my_admin_messages error: $e');
      if (mounted) {
        setState(() => _error = L('Couldn\'t load the messages.', 'No se pudieron cargar los mensajes.'));
      }
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send() async {
    final body = _input.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await AdminApi.reply(body);
      _input.clear();
      await _load();
    } catch (e) {
      debugPrint('reply_admin_message error: $e');
      if (mounted) {
        final s = e.toString();
        final msg = s.contains('too_many')
            ? L('You\'ve sent a lot of messages today. Try again tomorrow.', 'Enviaste muchos mensajes hoy. Inténtalo mañana.')
            : L('Couldn\'t send. Try again.', 'No se pudo enviar. Inténtalo de nuevo.');
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = _messages;
    final canReply = messages != null && messages.any((m) => m.fromAdmin);
    return Scaffold(
      backgroundColor: adminBg,
      appBar: AppBar(
        title: Text(L('BikeMap team messages', 'Mensajes del equipo de BikeMap')),
        backgroundColor: adminBg,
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
                                SizedBox(height: 80),
                                Icon(Icons.mail_outline,
                                    size: 48, color: Colors.grey),
                                AdminEmpty(
                                    L('No messages. If the team needs to reach you, the message will show up here.', 'No hay mensajes. Si el equipo necesita hablar contigo, el mensaje aparecerá aquí.')),
                              ],
                            )
                          : ListView.builder(
                              controller: _scroll,
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding:
                                  const EdgeInsets.fromLTRB(12, 12, 12, 12),
                              itemCount: messages.length,
                              itemBuilder: (_, i) => ChatBubble(
                                message: messages[i],
                                mine: !messages[i].fromAdmin,
                                teamLabel: L('BikeMap team', 'Equipo BikeMap'),
                              ),
                            ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                L('Only the BikeMap team can message you here.', 'Solo el equipo de BikeMap puede enviarte mensajes aquí.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ),
            if (canReply)
              ChatInput(
                controller: _input,
                hint: L('Reply to the team…', 'Responder al equipo…'),
                sending: _sending,
                onSend: _send,
              ),
          ],
        ),
      ),
    );
  }
}

// ── Shared chat pieces (also used by the admin chat) ──────────────────────────

class ChatBubble extends StatelessWidget {
  final TeamMessage message;

  /// True = right side (blue). The team / other side is on the left.
  final bool mine;

  /// Label above left-side bubbles (e.g. "Equipe BikeMap").
  final String? teamLabel;

  /// Shows "Lida" under right-side bubbles when the other side read it.
  final bool showRead;

  const ChatBubble({
    super.key,
    required this.message,
    required this.mine,
    this.teamLabel,
    this.showRead = false,
  });

  @override
  Widget build(BuildContext context) {
    final m = message;
    final time = adminDateTime(m.createdAt);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.78),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment:
                mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (!mine && teamLabel != null)
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 2),
                  child: Text(teamLabel!,
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: adminPurple)),
                ),
              if (m.context.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(L('About: ${m.context}', 'Sobre: ${m.context}'),
                      style:
                          TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                ),
              Container(
                margin: const EdgeInsets.only(top: 2),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: mine ? const Color(0xFF1A56DB) : Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(mine ? 16 : 4),
                    bottomRight: Radius.circular(mine ? 4 : 16),
                  ),
                ),
                child: SelectableText(m.body,
                    style: TextStyle(
                        fontSize: 15,
                        color: mine ? Colors.white : Colors.black87)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
                child: Text(
                  showRead && mine && m.readAt != null ? L('$time · Read', '$time · Leído') : time,
                  style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ChatInput extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final bool sending;
  final VoidCallback onSend;

  const ChatInput({
    super.key,
    required this.controller,
    required this.hint,
    required this.sending,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) => Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                maxLength: 1000,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: hint,
                  counterText: '',
                  isDense: true,
                  filled: true,
                  fillColor: adminBg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 6),
            sending
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : IconButton.filled(
                    onPressed: onSend,
                    icon: const Icon(Icons.send),
                    tooltip: L('Send', 'Enviar'),
                  ),
          ],
        ),
      );
}
