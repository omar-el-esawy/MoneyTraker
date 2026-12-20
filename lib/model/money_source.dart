class MoneySource {
  final int? id;
  final String name;

  /// Real balance in this source, including money that is not yours.
  final double amount;

  /// Part of [amount] someone else left here. It stays out of your totals.
  final double hiddenAmount;

  MoneySource({
    this.id,
    required this.name,
    required this.amount,
    this.hiddenAmount = 0,
  });

  MoneySource.create({
    required this.name,
    required this.amount,
    this.hiddenAmount = 0,
  }) : id = null;

  /// Balance that counts as your money.
  double get visibleAmount => amount - hiddenAmount;

  /// Hidden money cannot be larger than the real balance.
  double get clampedHiddenAmount {
    if (hiddenAmount < 0) return 0;
    if (hiddenAmount > amount) return amount < 0 ? 0 : amount;
    return hiddenAmount;
  }

  MoneySource copyWith({
    int? id,
    String? name,
    double? amount,
    double? hiddenAmount,
  }) {
    return MoneySource(
      id: id ?? this.id,
      name: name ?? this.name,
      amount: amount ?? this.amount,
      hiddenAmount: hiddenAmount ?? this.hiddenAmount,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'amount': amount,
      'hiddenAmount': hiddenAmount,
    };
  }

  factory MoneySource.fromMap(Map<String, dynamic> map) {
    return MoneySource(
      id: map['id'],
      name: map['name'],
      amount: map['amount'],
      hiddenAmount: (map['hiddenAmount'] as num?)?.toDouble() ?? 0,
    );
  }
}
