import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:money_traker/domain/entities/transaction_entity.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();

  Future<void> initialize({required GlobalKey<NavigatorState> navigatorKey}) async {
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (_) {
        navigatorKey.currentState?.pushNamed('/notifications');
      },
    );
  }

  Future<void> sendSyncNotification({
    required int newCount,
    required List<TransactionEntity> newTransactions,
    Map<int, String> categoryNames = const {},
  }) async {
    if (newTransactions.isEmpty) return;

    final latest = newTransactions.first;
    final preview =
        '${syncNotificationAction(latest, categoryNames: categoryNames)}'
        ' ${latest.amount} جنيه — ${latest.bank}';

    final expanded = newTransactions
        .map(
          (t) =>
              '${(t.categoryAmount ?? 0) < -0.0001 ? '↩️' : (t.type == TransactionType.debit ? '🔴' : '🟢')} '
              '${syncNotificationAction(t, categoryNames: categoryNames)} '
              '${t.amount} جنيه — ${t.bank}',
        )
        .join('\n');

    await _plugin.show(
      0,
      '$newCount تحويل جديد',
      preview,
      NotificationDetails(
        android: AndroidNotificationDetails(
          'sync_channel',
          'Bank Transactions',
          channelDescription: 'إشعارات التحويلات البنكية',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          styleInformation: BigTextStyleInformation(expanded),
        ),
      ),
    );
  }
}

/// The word shown for one bank transfer in the phone notification.
String syncNotificationAction(
  TransactionEntity transaction, {
  Map<int, String> categoryNames = const {},
}) {
  if ((transaction.categoryAmount ?? 0) < -0.0001) {
    final name = transaction.categoryTagId == null
        ? null
        : categoryNames[transaction.categoryTagId!]?.trim();
    if (name != null && name.isNotEmpty) return 'استرداد من $name';
    return 'استرداد';
  }
  return transaction.type == TransactionType.debit ? 'خصم' : 'إيداع';
}

