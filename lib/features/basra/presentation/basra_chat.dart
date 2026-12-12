import 'package:flutter/material.dart';

import '../../../theme/cafe_style.dart';
import '../../platform/game_platform.dart';

Future<void> showBasraChat(
        BuildContext context, GameRoomGateway gateway, String roomId) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _BasraChat(gateway: gateway, roomId: roomId),
    );

class _BasraChat extends StatefulWidget {
  const _BasraChat({required this.gateway, required this.roomId});
  final GameRoomGateway gateway;
  final String roomId;

  @override
  State<_BasraChat> createState() => _BasraChatState();
}

class _BasraChatState extends State<_BasraChat> {
  final _text = TextEditingController();
  late final _messages = widget.gateway.bridge.client
      .from('basra_chat')
      .stream(primaryKey: ['id'])
      .eq('room_id', widget.roomId)
      .order('created_at', ascending: false)
      .limit(80);
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (_sending || text.isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.gateway
          .request('send_chat', {'roomId': widget.roomId, 'text': text});
      if (mounted && _text.text.trim() == text) _text.clear();
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر إرسال الرسالة · جرّب تاني');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              14, 8, 14, MediaQuery.viewInsetsOf(context).bottom + 8),
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .42,
            child: Column(children: [
              Row(children: [
                const CafeImage(CafeArt.chat, size: 32),
                const SizedBox(width: 8),
                const Expanded(child: Text('شات القعدة')),
                ArtAction(
                    label: 'إغلاق',
                    art: CafeArt.close,
                    onTap: () => Navigator.pop(context)),
              ]),
              Expanded(
                child: StreamBuilder<List<Map<String, dynamic>>>(
                  stream: _messages,
                  builder: (context, snapshot) {
                    final messages = snapshot.data;
                    if (snapshot.hasError) {
                      return const Center(child: Text('تعذّر تحميل الرسائل'));
                    }
                    if (messages == null) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (messages.isEmpty) {
                      return const Center(child: Text('ابدأ الكلام مع أصحابك'));
                    }
                    return ListView.builder(
                      reverse: true,
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final message = messages[index];
                        return ListTile(
                          dense: true,
                          title: Text(message['sender_name'] as String),
                          subtitle: Text(message['body'] as String),
                        );
                      },
                    );
                  },
                ),
              ),
              if (_error case final message?) Text(message),
              Row(children: [
                Expanded(
                    child: TextField(
                  controller: _text,
                  maxLength: 400,
                  decoration: const InputDecoration(
                      hintText: 'اكتب رسالة', counterText: ''),
                  onSubmitted: (_) => _send(),
                )),
                ArtAction(
                    label: 'إرسال',
                    art: CafeArt.send,
                    onTap: _sending ? null : _send),
              ]),
            ]),
          ),
        ),
      );
}
