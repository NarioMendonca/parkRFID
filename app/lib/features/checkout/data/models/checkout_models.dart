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

  /// Quantas pulseiras dividem este pedido (só faz sentido para pedidos do grupo).
  int get splitCount => shares.length;
}

/// Soma em centavos para não acumular erro de ponto flutuante.
double _sum(Iterable<double> values) =>
    values.fold<int>(0, (sum, v) => sum + (v * 100).round()) / 100;

List<CheckoutOrderItem> _groupItems(Iterable<CheckoutOrder> orders) {
  final map = <(String, double), CheckoutOrderItem>{};
  for (final order in orders) {
    for (final item in order.items) {
      final key = (item.menuItemId, item.unitPrice);
      map[key] = CheckoutOrderItem(
        menuItemId: item.menuItemId,
        name: item.name,
        unitPrice: item.unitPrice,
        subtotal: _sum([map[key]?.subtotal ?? 0, item.subtotal]),
        amount: (map[key]?.amount ?? 0) + item.amount,
      );
    }
  }
  return map.values.toList()..sort((a, b) => b.subtotal.compareTo(a.subtotal));
}

class CheckoutBracelet {
  final String sessionId;
  final String braceletId;
  final String ownerName;
  final bool isKid;
  final bool isLeader;
  final DateTime checkinDate;

  /// Pedidos feitos só para esta pulseira.
  final List<CheckoutOrder> ownOrders;

  /// Pedidos da comanda compartilhada em que esta pulseira tem parcela.
  final List<CheckoutOrder> sharedOrders;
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
      ownOrders = groupOrders.where((o) => !o.shared && o.sessionId == json['id']).toList(),
      sharedOrders = groupOrders
          .where((o) => o.shared && o.shares.containsKey(json['id']))
          .toList();

  bool get isSettled => pending <= 0;

  double get ownTotal => _sum(ownOrders.map((o) => o.total));

  /// Parcela desta pulseira na comanda compartilhada.
  double get sharedPortion => _sum(sharedOrders.map((o) => o.chargedTo(sessionId)));

  double get consumed => _sum([ownTotal, sharedPortion]);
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

  double get totalPending => _sum(bracelets.map((b) => b.pending));
  double get totalConsumed => _sum(orders.map((o) => o.total));
  double get totalPaid => _sum(bracelets.map((b) => b.paid));

  /// Pedidos feitos para a comanda compartilhada (createdFor = SESSION_GROUP).
  List<CheckoutOrder> get sharedOrders => orders.where((o) => o.shared).toList();

  double get sharedTotal => _sum(sharedOrders.map((o) => o.total));

  /// Itens da comanda compartilhada, agrupados por produto e preço.
  List<CheckoutOrderItem> get sharedItems => _groupItems(sharedOrders);

  /// Pulseiras que dividem a comanda compartilhada.
  List<CheckoutBracelet> get splitBracelets =>
      bracelets.where((b) => b.sharedOrders.isNotEmpty).toList();

  CheckoutBracelet? braceletByUid(String? uid) {
    if (uid == null) return null;
    final normalized = uid.trim().toUpperCase();
    for (final b in bracelets) {
      if (b.braceletId.trim().toUpperCase() == normalized) return b;
    }
    return null;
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
