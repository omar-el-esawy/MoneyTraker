import 'package:flutter_test/flutter_test.dart';
import 'package:money_traker/services/transfer_prediction.dart';

void main() {
  final now = DateTime(2026, 12, 20, 12);

  test('always predicts a destination when more than one source exists', () {
    final predicted = predictTransferDestination(
      from: 'Cash',
      targets: const ['Bank', 'Wallet'],
      history: const [],
      amount: 200,
      at: now,
      now: now,
    );

    expect(predicted, isNotNull);
    expect(['Bank', 'Wallet'], contains(predicted));
  });

  test('the usual destination from this source wins', () {
    final predicted = predictTransferDestination(
      from: 'Cash',
      targets: const ['Bank', 'Wallet', 'Savings'],
      history: [
        TransferSample(
          from: 'Cash',
          to: 'Wallet',
          amount: 150,
          at: now.subtract(const Duration(days: 1)),
        ),
        TransferSample(
          from: 'Cash',
          to: 'Wallet',
          amount: 180,
          at: now.subtract(const Duration(days: 3)),
        ),
        TransferSample(
          from: 'Cash',
          to: 'Bank',
          amount: 900,
          at: now.subtract(const Duration(days: 8)),
        ),
      ],
      amount: 160,
      at: now,
      now: now,
    );

    expect(predicted, 'Wallet');
  });

  test(
    'a large transfer prefers the destination that usually gets that amount',
    () {
      final predicted = predictTransferDestination(
        from: 'Cash',
        targets: const ['Bank', 'Wallet'],
        history: [
          TransferSample(
            from: 'Cash',
            to: 'Wallet',
            amount: 50,
            at: now.subtract(const Duration(days: 1)),
          ),
          TransferSample(
            from: 'Cash',
            to: 'Wallet',
            amount: 40,
            at: now.subtract(const Duration(days: 2)),
          ),
          TransferSample(
            from: 'Cash',
            to: 'Bank',
            amount: 2000,
            at: now.subtract(const Duration(days: 4)),
          ),
          TransferSample(
            from: 'Cash',
            to: 'Bank',
            amount: 1800,
            at: now.subtract(const Duration(days: 10)),
          ),
        ],
        amount: 1900,
        at: now,
        now: now,
      );

      expect(predicted, 'Bank');
    },
  );

  test('transfer notes keep the destination name', () {
    expect(transferDestinationFromNote('To Savings'), 'Savings');
    expect(transferDestinationFromNote('From Cash'), isNull);
  });
}
