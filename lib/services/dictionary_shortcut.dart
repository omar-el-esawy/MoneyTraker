import 'package:money_traker/sms/template_engine/sms_template_mobile_store.dart';

class DictionaryShortcut {
  final SmsTemplateBank bank;
  final SmsTemplateStoredMessage message;

  const DictionaryShortcut({required this.bank, required this.message});
}

/// The bank dictionary and the message a notification came from.
DictionaryShortcut? dictionaryShortcutFor({
  required String? bankName,
  required String? rawSms,
  required String? smsHash,
  required String? smsId,
  required DateTime? date,
  required List<SmsTemplateBank> banks,
  required List<SmsTemplateStoredMessage> messages,
}) {
  final hash = smsHash?.trim() ?? '';
  final body = rawSms?.trim() ?? '';
  SmsTemplateStoredMessage? message;
  if (hash.isNotEmpty) {
    for (final candidate in messages) {
      if (candidate.hash == hash) {
        message = candidate;
        break;
      }
    }
  }
  if (message == null && body.isNotEmpty) {
    for (final candidate in messages) {
      if (candidate.body.trim() == body) {
        message = candidate;
        break;
      }
    }
  }

  SmsTemplateBank? bank;
  final matched = message;
  if (matched != null) {
    for (final candidate in banks) {
      if (candidate.id == matched.bankId) {
        bank = candidate;
        break;
      }
    }
  }
  if (bank == null) {
    final name = bankName?.trim().toLowerCase() ?? '';
    if (name.isNotEmpty) {
      for (final candidate in banks) {
        if (candidate.name.trim().toLowerCase() == name) {
          bank = candidate;
          break;
        }
      }
    }
  }
  if (bank == null) return null;

  if (message == null || message.bankId != bank.id) {
    if (body.isEmpty) return null;
    final when = date ?? DateTime.fromMillisecondsSinceEpoch(0);
    message = SmsTemplateStoredMessage(
      hash: hash.isEmpty
          ? 'notification-${bank.id}-${when.millisecondsSinceEpoch}'
          : hash,
      smsId: smsId,
      sender: bank.senders.isEmpty ? bank.name : bank.senders.first,
      body: body,
      date: when,
      bankId: bank.id,
      status: SmsTemplateMessageStatus.unrecognized,
      copiedAt: when,
    );
  }
  return DictionaryShortcut(bank: bank, message: message);
}
