import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

class TelegramResult {
  final bool ok;
  final String message;
  const TelegramResult(this.ok, this.message);
}

class TgChat {
  final String id;
  final String title;
  final String type;
  const TgChat(this.id, this.title, this.type);
}

class ChatsResult {
  final List<TgChat> chats;
  final String? error;
  const ChatsResult(this.chats, this.error);
}

/// Minimal Telegram Bot API client (official API, HTTPS only).
class Telegram {
  static Uri _u(String token, String method) =>
      Uri.parse('https://api.telegram.org/bot$token/$method');

  static TelegramResult _parse(http.Response res) {
    try {
      final m = jsonDecode(res.body) as Map<String, dynamic>;
      if (m['ok'] == true) return const TelegramResult(true, 'OK');
      return TelegramResult(false, (m['description'] ?? 'Telegram error ${res.statusCode}').toString());
    } catch (_) {
      return TelegramResult(false, 'Unexpected reply from Telegram (${res.statusCode})');
    }
  }

  static Future<TelegramResult> sendPhoto(
      String token, String chatId, File photo, String caption) async {
    try {
      final cap = caption.length > 1000 ? caption.substring(0, 1000) : caption;
      final req = http.MultipartRequest('POST', _u(token, 'sendPhoto'))
        ..fields['chat_id'] = chatId
        ..fields['caption'] = cap
        ..files.add(await http.MultipartFile.fromPath('photo', photo.path));
      final streamed = await req.send().timeout(const Duration(seconds: 90));
      return _parse(await http.Response.fromStream(streamed));
    } on SocketException {
      return const TelegramResult(false, 'No internet connection');
    } catch (e) {
      return TelegramResult(false, 'Telegram send failed: $e');
    }
  }

  static Future<TelegramResult> sendMessage(String token, String chatId, String text) async {
    try {
      final res = await http
          .post(_u(token, 'sendMessage'), body: {'chat_id': chatId, 'text': text})
          .timeout(const Duration(seconds: 30));
      return _parse(res);
    } on SocketException {
      return const TelegramResult(false, 'No internet connection');
    } catch (e) {
      return TelegramResult(false, 'Telegram send failed: $e');
    }
  }

  /// Lists chats/groups the bot has recently seen, so the user can pick the
  /// chat id instead of typing it.
  static Future<ChatsResult> findChats(String token) async {
    try {
      final res = await http.get(_u(token, 'getUpdates')).timeout(const Duration(seconds: 30));
      final m = jsonDecode(res.body) as Map<String, dynamic>;
      if (m['ok'] != true) {
        return ChatsResult([], (m['description'] ?? 'Telegram error').toString());
      }
      final found = <String, TgChat>{};
      for (final u in (m['result'] as List)) {
        for (final key in ['message', 'edited_message', 'channel_post', 'my_chat_member']) {
          final part = (u as Map<String, dynamic>)[key];
          if (part is Map && part['chat'] is Map) {
            final c = part['chat'] as Map;
            final id = c['id'].toString();
            final title = (c['title'] ?? c['first_name'] ?? c['username'] ?? id).toString();
            found[id] = TgChat(id, title, (c['type'] ?? '').toString());
          }
        }
      }
      return ChatsResult(found.values.toList(), null);
    } on SocketException {
      return const ChatsResult([], 'No internet connection');
    } catch (e) {
      return ChatsResult([], 'Could not read chats: $e');
    }
  }
}
