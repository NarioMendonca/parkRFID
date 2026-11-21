enum PaymentMethod { pix, credito, debito, dinheiro }

extension PaymentMethodLabel on PaymentMethod {
  String get label => switch (this) {
    PaymentMethod.pix => 'Pix',
    PaymentMethod.credito => 'Crédito',
    PaymentMethod.debito => 'Débito',
    PaymentMethod.dinheiro => 'Dinheiro',
  };
}

class CheckoutOrderItem {
  final String menuItemId;
  final String name;
  final int amount;
  final double unitPrice;
  final double subtotal;

  const CheckoutOrderItem({
    required this.menuItemId,
    required this.name,
    required this.amount,
    required this.unitPrice,
    required this.subtotal,
  });

  factory CheckoutOrderItem.fromJson(Map<String, dynamic> json) => CheckoutOrderItem(
    menuItemId: json['menuItemId'],
    name: json['name'],
    amount: json['amount'],
    unitPrice: double.parse(json['unitPrice']),
    subtotal: double.parse(json['subtotal']),
  );
}

class CheckoutOrder {
  final String sessionId;
  final String ownerName;
  final bool shared;
  final DateTime date;
  final String? tableNumber;
  final double total;
  final List<CheckoutOrderItem> items;
  final Map<String, double> shares;

  CheckoutOrder.fromJson(Map<String, dynamic> json)
    : sessionId = json['sessionId'],
      ownerName = json['ownerName'],
      shared = json['createdFor'] == 'SESSION_GROUP',
      tableNumber = json['tableNumber'],
      date = DateTime.parse(json['date']).toLocal(),
      total = double.parse(json['total']),
      items = (json['items'] as List).map((i) => CheckoutOrderItem.fromJson(i)).toList(),
      shares = {
        for (final share in json['shares'])
          share['sessionId'] as String: double.parse(share['amount']),
      };

  double chargedTo(String id) => shared ? (shares[id] ?? 0) : (id == sessionId ? total : 0);
}

class CheckoutBracelet {
  final String sessionId;
  final String braceletId;
  final String ownerName;
  final bool isKid;
  final bool isLeader;
  final DateTime checkinDate;
  final List<CheckoutOrder> orders;
  double pending;
  double paid;
  bool exited;

  CheckoutBracelet.fromJson(Map<String, dynamic> json, List<CheckoutOrder> groupOrders)
    : sessionId = json['id'],
      braceletId = json['braceletId'],
      ownerName = json['ownerName'],
      isKid = json['sessionType'] == 'KID',
      isLeader = json['isLeader'],
      checkinDate = DateTime.parse(json['checkinDate']).toLocal(),
      pending = double.parse(json['total']),
      paid = double.parse(json['paid']),
      exited = json['status'] == 'CLOSED',
      orders = groupOrders
          .where((o) => o.sessionId == json['id'] || o.shares.containsKey(json['id']))
          .toList();

  bool get isSettled => pending <= 0;
}

class CheckoutGroup {
  final String id;
  final String responsibleCpf;
  final String responsiblePhone;
  final List<CheckoutBracelet> bracelets;
  final List<CheckoutOrder> orders;

  const CheckoutGroup({
    required this.id,
    required this.responsibleCpf,
    required this.responsiblePhone,
    required this.bracelets,
    required this.orders,
  });

  factory CheckoutGroup.fromJson(Map<String, dynamic> json) {
    final group = json['sessionGroup'];
    final orders = (json['orders'] as List).map((o) => CheckoutOrder.fromJson(o)).toList();
    return CheckoutGroup(
      id: group['id'],
      responsibleCpf: group['responsibleCpf'],
      responsiblePhone: group['responsiblePhoneNumber'],
      orders: orders,
      bracelets: (json['sessions'] as List)
          .map((s) => CheckoutBracelet.fromJson(s, orders))
          .toList(),
    );
  }

  double get totalPending => bracelets.fold(0, (sum, b) => sum + b.pending);
  double get totalConsumed => orders.fold(0, (sum, o) => sum + o.total);
  double get totalPaid => bracelets.fold(0, (sum, b) => sum + b.paid);

  List<CheckoutOrderItem> get groupedItems {
    final map = <(String, double), CheckoutOrderItem>{};
    for (final order in orders) {
      for (final item in order.items) {
        final key = (item.menuItemId, item.unitPrice);
        map[key] = CheckoutOrderItem(
          menuItemId: item.menuItemId,
          name: item.name,
          unitPrice: item.unitPrice,
          subtotal: (map[key]?.subtotal ?? 0) + item.subtotal,
          amount: (map[key]?.amount ?? 0) + item.amount,
        );
      }
    }
    return map.values.toList()..sort((a, b) => b.subtotal.compareTo(a.subtotal));
  }
}

class CheckoutPaymentResult {
  final double paidAmount;
  final PaymentMethod method;
  final List<String> braceletIds;
  final double? cashReceived;
  final DateTime date;

  const CheckoutPaymentResult({
    required this.paidAmount,
    required this.method,
    required this.braceletIds,
    required this.date,
    this.cashReceived,
  });

  double get change =>
      cashReceived == null ? 0 : (cashReceived! - paidAmount).clamp(0, double.infinity);
}
