import 'package:flutter/foundation.dart';

import '../../data/models/checkout_models.dart';
import '../../data/repositories/checkout_repository.dart';

/// Abas da comanda:
/// - [pulseira]: checkout da pulseira que foi lida (aba inicial);
/// - [grupo]: só os pedidos da comanda compartilhada e a divisão por pessoa;
/// - [individual]: todas as pulseiras do grupo, uma por accordion.
enum CheckoutView { pulseira, grupo, individual }

class CheckoutController extends ChangeNotifier {
  CheckoutController(this._repository);

  final CheckoutRepository _repository;

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  CheckoutGroup? _group;
  CheckoutGroup? get group => _group;

  String? _scannedUid;
  String? get scannedUid => _scannedUid;

  CheckoutView _view = CheckoutView.pulseira;
  CheckoutView get view => _view;

  /// Pulseira que foi lida para abrir o checkout.
  CheckoutBracelet? get scannedBracelet => _group?.braceletByUid(_scannedUid);

  final Set<String> _selected = {};
  Set<String> get selected => _selected;

  PaymentMethod _method = PaymentMethod.pix;
  PaymentMethod get method => _method;

  double? _cashReceived;
  double? get cashReceived => _cashReceived;

  CheckoutPaymentResult? _lastPayment;
  CheckoutPaymentResult? get lastPayment => _lastPayment;

  bool _exitReleased = false;
  bool get exitReleased => _exitReleased;

  // ---------------------------------------------------------------------------
  // Valores calculados
  // ---------------------------------------------------------------------------
  List<CheckoutBracelet> get pendingBracelets =>
      _group?.bracelets.where((b) => !b.isSettled).toList() ?? [];

  double get selectedTotal => _group == null
      ? 0
      : _group!.bracelets
          .where((b) => _selected.contains(b.sessionId))
          .fold<int>(0, (sum, b) => sum + (b.pending * 100).round()) / 100;

  /// Só a pulseira lida está marcada para pagamento.
  bool get onlyScannedSelected {
    final scanned = scannedBracelet;
    return scanned != null && _selected.length == 1 && _selected.contains(scanned.sessionId);
  }

  /// Todas as pulseiras pendentes do grupo estão marcadas para pagamento.
  bool get allPendingSelected {
    final pending = pendingBracelets;
    return pending.isNotEmpty &&
        _selected.length == pending.length &&
        pending.every((b) => _selected.contains(b.sessionId));
  }

  /// Pulseiras pendentes do grupo, tirando a que foi lida.
  List<CheckoutBracelet> get otherPendingBracelets {
    final scannedId = scannedBracelet?.sessionId;
    return pendingBracelets.where((b) => b.sessionId != scannedId).toList();
  }

  double get change {
    if (_method != PaymentMethod.dinheiro || _cashReceived == null) return 0;
    final c = _cashReceived! - selectedTotal;
    return c > 0 ? c : 0;
  }

  bool get cashIsEnough =>
      _method != PaymentMethod.dinheiro ||
      (_cashReceived != null && _cashReceived!.isFinite && _cashReceived! >= selectedTotal);

  bool get canPay => !_isLoading && _selected.isNotEmpty && selectedTotal > 0 && cashIsEnough;

  // ---------------------------------------------------------------------------
  // Ações
  // ---------------------------------------------------------------------------
  Future<bool> loadByBracelet(String uid) async {
    if (_isLoading) return false;
    _isLoading = true;
    _errorMessage = null;
    _scannedUid = uid;
    notifyListeners();

    try {
      _group = await _repository.fetchGroupByBracelet(uid);
      final scanned = scannedBracelet;
      _selected.clear();
      if (scanned == null) {
        // Não deveria acontecer, mas sem a pulseira lida o checkout abre pelo grupo.
        _selected.addAll(pendingBracelets.map((b) => b.sessionId));
        _view = CheckoutView.grupo;
      } else {
        // Abre no checkout da pulseira lida, já pronta para pagar só ela.
        if (!scanned.isSettled) _selected.add(scanned.sessionId);
        _view = CheckoutView.pulseira;
      }
      _method = PaymentMethod.pix;
      _cashReceived = null;
      _lastPayment = null;
      _exitReleased = false;
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      _group = null;
      return false;
    } finally {
      _isLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  void setView(CheckoutView view) {
    _view = view;
    notifyListeners();
  }

  void toggleBracelet(String sessionId) {
    final b = _group?.bracelets.firstWhere((x) => x.sessionId == sessionId);
    if (b == null || b.isSettled) return;
    if (!_selected.remove(sessionId)) _selected.add(sessionId);
    notifyListeners();
  }

  void selectAllPending() {
    _selected
      ..clear()
      ..addAll(pendingBracelets.map((b) => b.sessionId));
    notifyListeners();
  }

  /// Marca para pagamento só a pulseira lida.
  void selectOnlyScanned() {
    final scanned = scannedBracelet;
    if (scanned == null || scanned.isSettled) return;
    _selected
      ..clear()
      ..add(scanned.sessionId);
    notifyListeners();
  }

  void setMethod(PaymentMethod method) {
    _method = method;
    if (method != PaymentMethod.dinheiro) _cashReceived = null;
    notifyListeners();
  }

  void setCashReceived(String text) {
    _cashReceived = double.tryParse(text.contains(',') ? text.replaceAll('.', '').replaceAll(',', '.') : text);
    notifyListeners();
  }

  Future<bool> pay() async {
    if (!canPay) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final group = _group!;
    final selected = group.bracelets.where((b) => _selected.contains(b.sessionId)).toList();
    try {
      final total = await _repository.pay(group.id, selected, _method);
      for (final b in selected) {
        b.paid += b.pending;
        b.pending = 0;
      }
      _exitReleased = false;
      _lastPayment = CheckoutPaymentResult(
        paidAmount: total,
        method: _method,
        braceletIds: selected.map((b) => b.braceletId).toList(),
        cashReceived: _method == PaymentMethod.dinheiro ? _cashReceived : null,
        date: DateTime.now(),
      );
      _selected.clear();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      return false;
    } finally {
      _isLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Libera a saída de todas as pulseiras do grupo que estão quitadas.
  Future<bool> releaseExit() async {
    final group = _group;
    if (group == null || _isLoading) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      for (final b in group.bracelets.where((b) => b.isSettled && !b.exited)) {
        await _repository.exitBracelet(b);
        b.exited = true;
      }
      _exitReleased = true;
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      return false;
    } finally {
      _isLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Volta do recibo para a comanda quando ainda há pulseiras pendentes.
  void backToComanda() {
    _lastPayment = null;
    _errorMessage = null;
    _cashReceived = null;
    // A pulseira lida já foi quitada: o que falta está nas outras pulseiras.
    if (scannedBracelet?.isSettled ?? false) _view = CheckoutView.individual;
    selectAllPending();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  void reset() {
    _group = null;
    _scannedUid = null;
    _selected.clear();
    _errorMessage = null;
    _lastPayment = null;
    _exitReleased = false;
    _cashReceived = null;
    _method = PaymentMethod.pix;
    _view = CheckoutView.pulseira;
    notifyListeners();
  }
}
