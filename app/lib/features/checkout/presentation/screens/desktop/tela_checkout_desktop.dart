import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../../core/api/api_client.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../../../core/widgets/app_ui.dart';
import '../../../data/models/checkout_models.dart';
import '../../../data/repositories/checkout_repository.dart';
import '../../controllers/checkout_controller.dart';

/// Checkout (fechamento de comanda) — versão desktop.
///
/// Fluxo:
/// 1. Ler a pulseira (leitor USB ou digitação manual).
/// 2. Abre no checkout da pulseira lida (já pronta para pagar só ela); dá para
///    ver a comanda compartilhada ou cada pulseira e escolher quais pagar.
/// 3. Escolher a forma de pagamento e confirmar.
/// 4. Recibo + liberar a saída das pulseiras quitadas.
class TelaCheckoutDesktop extends StatelessWidget {
  const TelaCheckoutDesktop({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => CheckoutController(CheckoutRepository(ApiClient.dio)),
      child: const _TelaCheckoutDesktopContent(),
    );
  }
}

String _brl(double v) => 'R\$ ${v.toStringAsFixed(2).replaceAll('.', ',')}';

String _hora(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

class _TelaCheckoutDesktopContent extends StatefulWidget {
  const _TelaCheckoutDesktopContent();

  @override
  State<_TelaCheckoutDesktopContent> createState() => _TelaCheckoutDesktopContentState();
}

class _TelaCheckoutDesktopContentState extends State<_TelaCheckoutDesktopContent> {
  final _manualController = TextEditingController();
  final _manualFocus = FocusNode();
  final _cashController = TextEditingController();
  final StringBuffer _usbBuffer = StringBuffer();
  Timer? _tagTimer;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _tagTimer?.cancel();
    _manualController.dispose();
    _manualFocus.dispose();
    _cashController.dispose();
    super.dispose();
  }

  CheckoutController get _controller => context.read<CheckoutController>();

  bool _handleHardwareKey(KeyEvent event) {
    if (!mounted) return false;
    final c = _controller;
    if (c.group != null || c.isLoading) return false;
    if (_manualFocus.hasFocus) return false;
    if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) return false;

    if (event is KeyDownEvent) {
      final char = event.character;
      if (char != null && char.isNotEmpty && char != '\n' && char != '\r') {
        _usbBuffer.write(char);
        _tagTimer?.cancel();
        _tagTimer = Timer(const Duration(milliseconds: 80), () {
          final raw = _usbBuffer.toString().trim();
          _usbBuffer.clear();
          if (raw.isNotEmpty) _search(raw);
        });
        return true;
      }
    }
    return false;
  }

  Future<void> _search(String raw) async {
    final uid = raw.trim().toUpperCase();
    if (uid.isEmpty) return;
    HapticFeedback.lightImpact();
    _cashController.clear();
    final ok = await _controller.loadByBracelet(uid);
    if (ok && mounted) _manualController.clear();
  }

  void _newCheckout() {
    HapticFeedback.lightImpact();
    _manualController.clear();
    _cashController.clear();
    _controller.reset();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<CheckoutController>();
    final step = c.group == null ? 1 : (c.lastPayment == null ? 2 : 3);

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DesktopHeader(
            title: 'Checkout',
            subtitle: 'Fechamento da comanda e pagamento.',
            trailing: step > 1
                ? HeaderButton(
                    label: 'Novo checkout',
                    icon: Icons.restart_alt_rounded,
                    onPressed: c.isLoading ? null : _newCheckout,
                  )
                : null,
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: AbsorbPointer(
                key: ValueKey(step),
                absorbing: c.isLoading,
                child: switch (step) {
                  1 => _buildStepRead(c),
                  2 => _buildStepComanda(c),
                  _ => _buildStepReceipt(c),
                },
              ),
            ),
          ),
        ],
      ),
    );
  }


  Widget _buildStepRead(CheckoutController c) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: AppCard(
            padding: const EdgeInsets.all(40),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const IconBadge(icon: Icons.point_of_sale_rounded, size: 84, solid: true),
                const SizedBox(height: 22),
                Text('Aproxime a pulseira', style: AppTheme.display(size: 30, color: AppTheme.textDark)),
                const SizedBox(height: 6),
                const Text(
                  'Abre o checkout da pulseira lida, com a comanda do grupo ao lado.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15.5, color: AppTheme.textMuted),
                ),
                const SizedBox(height: 28),
                if (c.isLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 22),
                    child: CircularProgressIndicator(),
                  )
                else ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _manualController,
                          focusNode: _manualFocus,
                          textCapitalization: TextCapitalization.characters,
                          onSubmitted: _search,
                          decoration: const InputDecoration(
                            hintText: 'Ou digite o ID da pulseira',
                            prefixIcon: Icon(Icons.nfc_rounded),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 140,
                        child: AppButton(
                          label: 'Buscar',
                          icon: Icons.search_rounded,
                          height: 54,
                          onPressed: () => _search(_manualController.text),
                        ),
                      ),
                    ],
                  ),
                  if (c.errorMessage != null) ...[
                    const SizedBox(height: 16),
                    HintBanner(
                      text: c.errorMessage!,
                      icon: Icons.error_outline_rounded,
                      tone: AppTone.danger,
                    ),
                  ],
                ],

              ],
            ),
          ),
        ),
      ),
    );
  }


  Widget _buildStepComanda(CheckoutController c) {
    final group = c.group!;
    final scanned = c.scannedBracelet;
    final view = c.view == CheckoutView.pulseira && scanned == null ? CheckoutView.grupo : c.view;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 4, 32, 28),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 7,
            child: AppCard(
              padding: const EdgeInsets.all(28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _GroupSummary(group: group),
                  const SizedBox(height: 22),
                  _ViewToggle(
                    value: view,
                    scannedName: scanned?.ownerName,
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      c.setView(v);
                    },
                  ),
                  const SizedBox(height: 18),
                  Expanded(
                    child: switch (view) {
                      CheckoutView.pulseira => _ScannedBraceletView(
                          bracelet: scanned!,
                          groupHasSharedOrders: group.sharedOrders.isNotEmpty,
                          others: c.otherPendingBracelets,
                          onSeeOthers: () {
                            HapticFeedback.selectionClick();
                            c.setView(CheckoutView.individual);
                          },
                        ),
                      CheckoutView.grupo => _SharedComanda(group: group),
                      CheckoutView.individual => ListView(
                          children: [
                            for (final b in group.bracelets)
                              _BraceletComanda(
                                bracelet: b,
                                scanned: b.sessionId == scanned?.sessionId,
                                groupHasSharedOrders: group.sharedOrders.isNotEmpty,
                                selected: c.selected.contains(b.sessionId),
                                onToggle: () {
                                  HapticFeedback.selectionClick();
                                  c.toggleBracelet(b.sessionId);
                                },
                              ),
                          ],
                        ),
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 24),
          SizedBox(
            width: 400,
            child: _PaymentPanel(
              controller: c,
              cashController: _cashController,
              onPay: () async {
                HapticFeedback.mediumImpact();
                await c.pay();
              },
            ),
          ),
        ],
      ),
    );
  }


  Widget _buildStepReceipt(CheckoutController c) {
    final p = c.lastPayment!;
    final group = c.group!;
    final remaining = group.totalPending;
    final canRelease = !c.exitReleased && group.bracelets.any((b) => b.isSettled && !b.exited);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: AppCard(
            padding: const EdgeInsets.all(36),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StatePanel(
                  icon: Icons.check_rounded,
                  tone: AppTone.success,
                  title: 'Pagamento confirmado',
                  message: '${_brl(p.paidAmount)} via ${p.method.label} às ${_hora(p.date)}',
                ),
                const SizedBox(height: 26),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppTheme.inputBg,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    children: [
                      InfoRow(label: 'Valor pago', value: _brl(p.paidAmount), icon: Icons.payments_outlined, emphasize: true),
                      const Divider(height: 26),
                      InfoRow(label: 'Forma de pagamento', value: p.method.label, icon: Icons.credit_card_rounded),
                      if (p.method == PaymentMethod.dinheiro) ...[
                        const Divider(height: 26),
                        InfoRow(label: 'Recebido', value: _brl(p.cashReceived ?? 0), icon: Icons.attach_money_rounded),
                        const Divider(height: 26),
                        InfoRow(label: 'Troco', value: _brl(p.change), icon: Icons.currency_exchange_rounded, emphasize: true),
                      ],
                      const Divider(height: 26),
                      InfoRow(
                        label: 'Pulseiras quitadas',
                        value: '${p.braceletIds.length}',
                        icon: Icons.watch_rounded,
                      ),
                    ],
                  ),
                ),
                if (remaining > 0) ...[
                  const SizedBox(height: 16),
                  HintBanner(
                    icon: Icons.warning_amber_rounded,
                    tone: AppTone.warning,
                    text: 'Ainda há ${_brl(remaining)} pendentes em '
                        '${c.pendingBracelets.length} pulseira(s) do grupo.',
                  ),
                ],
                if (c.errorMessage != null) ...[
                  const SizedBox(height: 16),
                  HintBanner(text: c.errorMessage!, icon: Icons.error_outline_rounded, tone: AppTone.danger),
                ],
                const SizedBox(height: 26),
                if (c.exitReleased)
                  const Center(
                    child: StatusPill(
                      label: 'Saída liberada para as pulseiras quitadas',
                      icon: Icons.logout_rounded,
                      tone: AppTone.success,
                    ),
                  )
                else if (canRelease)
                  AppButton(
                    label: 'Liberar saída',
                    icon: Icons.logout_rounded,
                    tone: AppTone.success,
                    loading: c.isLoading,
                    onPressed: c.isLoading
                        ? null
                        : () {
                            HapticFeedback.lightImpact();
                            c.releaseExit();
                          },
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (remaining > 0) ...[
                      Expanded(
                        child: AppButton(
                          label: 'Voltar à comanda',
                          icon: Icons.receipt_long_rounded,
                          outlined: true,
                          tone: AppTone.primary,
                          height: 52,
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            _cashController.clear();
                            c.backToComanda();
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: AppButton(
                        label: 'Novo checkout',
                        icon: Icons.restart_alt_rounded,
                        outlined: true,
                        tone: AppTone.neutral,
                        height: 52,
                        onPressed: c.isLoading ? null : _newCheckout,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}



class _GroupSummary extends StatelessWidget {
  const _GroupSummary({required this.group});

  final CheckoutGroup group;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const IconBadge(icon: Icons.groups_rounded, size: 54),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Comanda do grupo', style: AppTheme.display(size: 22, color: AppTheme.textDark)),
              Text(
                'Responsável ${group.responsibleCpf} · ${group.responsiblePhone}',
                style: const TextStyle(fontSize: 14, color: AppTheme.textMuted),
              ),
            ],
          ),
        ),
        _MiniStat(label: 'Pulseiras', value: '${group.bracelets.length}'),
        const SizedBox(width: 12),
        _MiniStat(label: 'Consumido', value: _brl(group.totalConsumed)),
        const SizedBox(width: 12),
        _MiniStat(label: 'Pendente', value: _brl(group.totalPending), highlight: true),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value, this.highlight = false});

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: highlight ? AppTheme.accentSoft : AppTheme.inputBg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textMuted)),
          Text(value, style: AppTheme.display(size: 19, color: highlight ? AppTheme.accentInk : AppTheme.textDark)),
        ],
      ),
    );
  }
}

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.value, required this.onChanged, this.scannedName});

  final CheckoutView value;
  final ValueChanged<CheckoutView> onChanged;

  /// Dono da pulseira lida; quando nulo a aba "Pulseira de ..." não aparece.
  final String? scannedName;

  @override
  Widget build(BuildContext context) {
    Widget option(CheckoutView v, String label, IconData icon) {
      final selected = value == v;
      return Expanded(
        flex: label.length.clamp(10, 24) + 4,
        child: Material(
          color: selected ? AppTheme.primary : Colors.transparent,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onChanged(v),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 20, color: selected ? Colors.white : AppTheme.textMuted),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: selected ? Colors.white : AppTheme.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(color: AppTheme.inputBg, borderRadius: BorderRadius.circular(40)),
      child: Row(
        children: [
          if (scannedName != null)
            option(CheckoutView.pulseira, 'Pulseira de $scannedName', Icons.person_rounded),
          option(CheckoutView.grupo, 'Comanda compartilhada', Icons.groups_rounded),
          option(CheckoutView.individual, 'Por pulseira', Icons.watch_rounded),
        ],
      ),
    );
  }
}

/// Aba "Pulseira de ...": o checkout só da pulseira que foi lida.
class _ScannedBraceletView extends StatelessWidget {
  const _ScannedBraceletView({
    required this.bracelet,
    required this.groupHasSharedOrders,
    required this.others,
    required this.onSeeOthers,
  });

  final CheckoutBracelet bracelet;
  final bool groupHasSharedOrders;
  final List<CheckoutBracelet> others;
  final VoidCallback onSeeOthers;

  @override
  Widget build(BuildContext context) {
    final b = bracelet;
    final othersPending = others.fold<int>(0, (sum, o) => sum + (o.pending * 100).round()) / 100;
    final one = others.length == 1;

    return ListView(
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: AppTheme.inputBg, borderRadius: BorderRadius.circular(18)),
          child: Row(
            children: [
              IconBadge(icon: b.isKid ? Icons.child_care_rounded : Icons.person_rounded, size: 50),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _BraceletTitle(bracelet: b, fontSize: 19),
                    const SizedBox(height: 3),
                    Text(
                      _braceletSubtitle(b),
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, color: AppTheme.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text(
                    'A pagar',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textMuted),
                  ),
                  Text(
                    _brl(b.pending),
                    style: AppTheme.display(size: 26, color: b.isSettled ? AppTheme.textSubtle : AppTheme.textDark),
                  ),
                  if (b.paid > 0)
                    Text(
                      'pago ${_brl(b.paid)}',
                      style: const TextStyle(fontSize: 12, color: AppTheme.success, fontWeight: FontWeight.w700),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _BraceletBreakdown(bracelet: b, groupHasSharedOrders: groupHasSharedOrders),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 16),
          HintBanner(
            icon: Icons.groups_rounded,
            text: '${one ? 'Outra pulseira' : 'Outras ${others.length} pulseiras'} do grupo '
                '${one ? 'tem' : 'têm'} ${_brl(othersPending)} pendentes. '
                'Para pagar tudo junto, escolha "Grupo todo" no pagamento.',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onSeeOthers,
              icon: const Icon(Icons.watch_rounded),
              label: const Text('Ver todas as pulseiras'),
            ),
          ),
        ],
      ],
    );
  }
}

String _braceletSubtitle(CheckoutBracelet b) =>
    '${b.isKid ? 'Infantil' : 'Adulto'} · ${b.braceletId} · entrada ${_hora(b.checkinDate)}';

/// Nome da pulseira com as tags de líder, pulseira lida e situação.
class _BraceletTitle extends StatelessWidget {
  const _BraceletTitle({required this.bracelet, this.fontSize = 16, this.scanned = false});

  final CheckoutBracelet bracelet;
  final double fontSize;
  final bool scanned;

  @override
  Widget build(BuildContext context) {
    final b = bracelet;
    return Row(
      children: [
        Flexible(
          child: Text(
            b.ownerName,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: fontSize),
          ),
        ),
        if (b.isLeader) ...[
          const SizedBox(width: 8),
          const StatusPill(label: 'Líder', tone: AppTone.accent),
        ],
        if (scanned) ...[
          const SizedBox(width: 8),
          const StatusPill(label: 'Lida agora', icon: Icons.nfc_rounded, tone: AppTone.info),
        ],
        const SizedBox(width: 8),
        StatusPill(
          label: b.exited ? 'Encerrada' : (b.isSettled ? 'Quitada' : 'Pendente'),
          tone: b.isSettled ? AppTone.success : AppTone.warning,
        ),
      ],
    );
  }
}

/// Detalhe de uma pulseira separando o que é dela e o que é parcela do grupo.
class _BraceletBreakdown extends StatelessWidget {
  const _BraceletBreakdown({required this.bracelet, required this.groupHasSharedOrders});

  final CheckoutBracelet bracelet;
  final bool groupHasSharedOrders;

  @override
  Widget build(BuildContext context) {
    final b = bracelet;
    final splits = b.sharedOrders.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BreakdownSection(
          icon: Icons.person_rounded,
          tone: AppTone.primary,
          title: 'Pedidos de ${b.ownerName}',
          caption: 'Consumo só desta pulseira, cobrado inteiro',
          amount: b.ownTotal,
          children: [
            if (b.ownOrders.isEmpty)
              const _EmptyLine('Nenhum pedido próprio.')
            else
              for (final o in b.ownOrders)
                _OrderBlock(
                  order: o,
                  header: 'Pedido às ${_hora(o.date)}${o.tableNumber != null ? ' · mesa ${o.tableNumber}' : ''}',
                  trailing: Text(
                    _brl(o.total),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppTheme.textMuted),
                  ),
                ),
          ],
        ),
        if (splits || groupHasSharedOrders) ...[
          const SizedBox(height: 12),
          _BreakdownSection(
            icon: Icons.groups_rounded,
            tone: AppTone.accent,
            title: 'Parcela da comanda compartilhada',
            caption: splits
                ? 'Pedidos do grupo, divididos igualmente entre os adultos'
                : (b.isKid
                    ? 'Pulseira infantil não entra na divisão'
                    : 'Não participa da divisão dos pedidos do grupo'),
            amount: b.sharedPortion,
            children: [
              for (final o in b.sharedOrders)
                _OrderBlock(
                  order: o,
                  mutedItems: true,
                  header: 'Pedido de ${o.ownerName} às ${_hora(o.date)}'
                      '${o.tableNumber != null ? ' · mesa ${o.tableNumber}' : ''}',
                  trailing: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${_brl(o.total)} ÷ ${o.splitCount} = ',
                          style: const TextStyle(color: AppTheme.textMuted, fontWeight: FontWeight.w700),
                        ),
                        TextSpan(
                          text: _brl(o.chargedTo(b.sessionId)),
                          style: const TextStyle(color: AppTheme.accentInk, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(color: AppTheme.inputBg, borderRadius: BorderRadius.circular(16)),
          child: Column(
            children: [
              _TotalLine(label: 'Pedidos próprios', value: _brl(b.ownTotal)),
              if (splits) _TotalLine(label: 'Parcela da comanda compartilhada', value: _brl(b.sharedPortion)),
              if (b.paid > 0)
                _TotalLine(label: 'Já pago', value: '− ${_brl(b.paid)}', color: AppTheme.success),
              const Divider(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Total a pagar de ${b.ownerName}',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                  ),
                  Text(_brl(b.pending), style: AppTheme.display(size: 20, color: AppTheme.textDark)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BreakdownSection extends StatelessWidget {
  const _BreakdownSection({
    required this.icon,
    required this.tone,
    required this.title,
    required this.caption,
    required this.amount,
    required this.children,
  });

  final IconData icon;
  final AppTone tone;
  final String title;
  final String caption;
  final double amount;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tone.edge, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(icon: icon, tone: tone, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    Text(caption, style: const TextStyle(fontSize: 12.5, color: AppTheme.textMuted)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(_brl(amount), style: AppTheme.display(size: 18, color: tone.ink)),
            ],
          ),
          if (children.isNotEmpty) ...[
            const SizedBox(height: 4),
            ...children,
          ],
        ],
      ),
    );
  }
}

class _OrderBlock extends StatelessWidget {
  const _OrderBlock({required this.order, required this.header, required this.trailing, this.mutedItems = false});

  final CheckoutOrder order;
  final String header;
  final Widget trailing;

  /// Itens do grupo aparecem esmaecidos: o valor cheio não é o que a pulseira paga.
  final bool mutedItems;

  @override
  Widget build(BuildContext context) {
    final color = mutedItems ? AppTheme.textMuted : AppTheme.textDark;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  header,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppTheme.textSubtle),
                ),
              ),
              trailing,
            ],
          ),
          for (final it in order.items)
            Padding(
              padding: const EdgeInsets.only(top: 5, left: 2),
              child: Row(
                children: [
                  Text(
                    '${it.amount}x',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: mutedItems ? AppTheme.textSubtle : AppTheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(it.name, style: TextStyle(color: color))),
                  Text(_brl(it.subtotal), style: TextStyle(fontWeight: FontWeight.w700, color: color)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, left: 2),
      child: Text(text, style: const TextStyle(fontSize: 13.5, color: AppTheme.textSubtle)),
    );
  }
}

class _TotalLine extends StatelessWidget {
  const _TotalLine({required this.label, required this.value, this.color = AppTheme.textDark});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(color: AppTheme.textMuted, fontWeight: FontWeight.w600))),
          Text(value, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }
}

/// Aba "Comanda compartilhada": só os pedidos feitos para o grupo e quanto
/// cada pessoa paga deles.
class _SharedComanda extends StatelessWidget {
  const _SharedComanda({required this.group});

  final CheckoutGroup group;

  @override
  Widget build(BuildContext context) {
    if (group.sharedOrders.isEmpty) {
      return const Center(
        child: StatePanel(
          icon: Icons.groups_rounded,
          tone: AppTone.neutral,
          title: 'Nenhum pedido para o grupo',
          message: 'Os pedidos feitos para a comanda compartilhada aparecem aqui.',
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final items = _SharedItemsTable(group: group);
        final split = _SharedSplit(group: group);
        if (constraints.maxWidth < 720) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: items),
              const SizedBox(height: 16),
              ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260), child: split),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: items),
            const SizedBox(width: 20),
            SizedBox(width: 300, child: Align(alignment: Alignment.topCenter, child: split)),
          ],
        );
      },
    );
  }
}

class _SharedSplit extends StatelessWidget {
  const _SharedSplit({required this.group});

  final CheckoutGroup group;

  @override
  Widget build(BuildContext context) {
    final people = group.splitBracelets;
    final counts = group.sharedOrders.map((o) => o.splitCount).toSet();
    final hasKids = group.bracelets.any((b) => b.isKid);
    final caption = counts.length == 1
        ? '${_brl(group.sharedTotal)} dividido igualmente entre ${counts.first} '
            '${counts.first == 1 ? 'adulto' : 'adultos'}.'
        : 'Cada pedido é dividido entre os adultos que estavam no grupo na hora do pedido.';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: AppTheme.accentSoft, borderRadius: BorderRadius.circular(18)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Quanto sai para cada um', style: AppTheme.display(size: 18, color: AppTheme.textDark)),
          const SizedBox(height: 4),
          Text(caption, style: const TextStyle(fontSize: 13, color: AppTheme.textMuted, height: 1.35)),
          const SizedBox(height: 8),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: people.length,
              separatorBuilder: (_, _) => Divider(height: 1, color: AppTheme.accent.withValues(alpha: 0.25)),
              itemBuilder: (context, i) {
                final b = people[i];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          b.ownerName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                      ),
                      if (b.isSettled) ...[
                        const StatusPill(label: 'Quitada', tone: AppTone.success),
                        const SizedBox(width: 8),
                      ],
                      Text(_brl(b.sharedPortion), style: AppTheme.display(size: 17, color: AppTheme.textDark)),
                    ],
                  ),
                );
              },
            ),
          ),
          if (hasKids)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text(
                'Pulseiras infantis não entram na divisão.',
                style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
              ),
            ),
          Divider(height: 14, color: AppTheme.accent.withValues(alpha: 0.4)),
          Row(
            children: [
              const Expanded(child: Text('Total do grupo', style: TextStyle(fontWeight: FontWeight.w800))),
              Text(_brl(group.sharedTotal), style: AppTheme.display(size: 19, color: AppTheme.accentInk)),
            ],
          ),
        ],
      ),
    );
  }
}

class _SharedItemsTable extends StatelessWidget {
  const _SharedItemsTable({required this.group});

  final CheckoutGroup group;

  @override
  Widget build(BuildContext context) {
    final items = group.sharedItems;
    final orders = group.sharedOrders.length;
    const head = TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppTheme.textSubtle, letterSpacing: 0.6);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Row(
            children: [
              const Icon(Icons.groups_rounded, size: 18, color: AppTheme.accentInk),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Itens pedidos para o grupo · $orders ${orders == 1 ? 'pedido' : 'pedidos'}',
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppTheme.textMuted),
                ),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(child: Text('ITEM', style: head)),
              SizedBox(width: 70, child: Text('QTD', style: head, textAlign: TextAlign.center)),
              SizedBox(width: 110, child: Text('UNITÁRIO', style: head, textAlign: TextAlign.right)),
              SizedBox(width: 120, child: Text('SUBTOTAL', style: head, textAlign: TextAlign.right)),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final it = items[i];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(it.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                    ),
                    SizedBox(
                      width: 70,
                      child: Text('${it.amount}x', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    SizedBox(
                      width: 110,
                      child: Text(_brl(it.unitPrice), textAlign: TextAlign.right, style: const TextStyle(color: AppTheme.textMuted)),
                    ),
                    SizedBox(
                      width: 120,
                      child: Text(_brl(it.subtotal), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(color: AppTheme.inputBg, borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              const Expanded(
                child: Text('Total da comanda compartilhada', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              Text(_brl(group.sharedTotal), style: AppTheme.display(size: 20, color: AppTheme.textDark)),
            ],
          ),
        ),
      ],
    );
  }
}

class _BraceletComanda extends StatelessWidget {
  const _BraceletComanda({
    required this.bracelet,
    required this.scanned,
    required this.groupHasSharedOrders,
    required this.selected,
    required this.onToggle,
  });

  final CheckoutBracelet bracelet;
  final bool scanned;
  final bool groupHasSharedOrders;
  final bool selected;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final b = bracelet;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: EdgeInsets.zero,
      borderColor: selected ? AppTheme.primary : null,
      shadow: false,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          leading: Checkbox(
            value: b.isSettled ? true : selected,
            onChanged: b.isSettled ? null : (_) => onToggle(),
          ),
          title: _BraceletTitle(bracelet: b, scanned: scanned),
          subtitle: Text(
            _braceletSubtitle(b),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, color: AppTheme.textMuted),
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(_brl(b.pending), style: AppTheme.display(size: 20, color: b.isSettled ? AppTheme.textSubtle : AppTheme.textDark)),
              if (b.paid > 0)
                Text('pago ${_brl(b.paid)}', style: const TextStyle(fontSize: 12, color: AppTheme.success, fontWeight: FontWeight.w700)),
            ],
          ),
          children: [
            _BraceletBreakdown(bracelet: b, groupHasSharedOrders: groupHasSharedOrders),
          ],
        ),
      ),
    );
  }
}

class _PaymentPanel extends StatelessWidget {
  const _PaymentPanel({required this.controller, required this.cashController, required this.onPay});

  final CheckoutController controller;
  final TextEditingController cashController;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final group = c.group!;
    final scanned = c.scannedBracelet;
    final showScope = scanned != null && group.bracelets.length > 1;

    return AppCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Pagamento', style: AppTheme.display(size: 22, color: AppTheme.textDark)),
          const SizedBox(height: 14),
          Expanded(
            child: ListView(
              children: [
                if (showScope) ...[
                  const SectionLabel('O que pagar'),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _ScopeButton(
                          icon: Icons.person_rounded,
                          title: 'Só ${scanned.ownerName.trim().split(' ').first}',
                          value: scanned.isSettled ? 'Quitada' : _brl(scanned.pending),
                          selected: c.onlyScannedSelected,
                          onTap: scanned.isSettled
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  c.selectOnlyScanned();
                                },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ScopeButton(
                          icon: Icons.groups_rounded,
                          title: 'Grupo todo',
                          value: c.pendingBracelets.isEmpty ? 'Quitado' : _brl(group.totalPending),
                          selected: c.allPendingSelected,
                          onTap: c.pendingBracelets.isEmpty
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  c.selectAllPending();
                                },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                Row(
                  children: [
                    const Expanded(child: SectionLabel('Pulseiras a pagar')),
                    if (!showScope && c.pendingBracelets.length > 1)
                      TextButton(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          c.selectAllPending();
                        },
                        child: const Text('Selecionar todas'),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                for (final b in group.bracelets)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    controlAffinity: ListTileControlAffinity.leading,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    value: b.isSettled ? true : c.selected.contains(b.sessionId),
                    onChanged: b.isSettled
                        ? null
                        : (_) {
                            HapticFeedback.selectionClick();
                            c.toggleBracelet(b.sessionId);
                          },
                    title: Row(
                      children: [
                        Flexible(
                          child: Text(
                            b.ownerName,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (b.sessionId == scanned?.sessionId) ...[
                          const SizedBox(width: 6),
                          const Tooltip(
                            message: 'Pulseira lida agora',
                            child: Icon(Icons.nfc_rounded, size: 16, color: AppTheme.primary),
                          ),
                        ],
                      ],
                    ),
                    subtitle: Text('${b.braceletId} · ${b.isKid ? 'Infantil' : 'Adulto'}${b.isLeader ? ' · líder' : ''}', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                    secondary: b.isSettled
                        ? StatusPill(label: b.exited ? 'Encerrada' : 'Quitada', tone: AppTone.success)
                        : Text(_brl(b.pending), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
              ],
            ),
          ),
          const Divider(height: 24),
          const SectionLabel('Forma de pagamento'),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 3.2,
            children: [
              for (final m in PaymentMethod.values)
                _MethodButton(
                  method: m,
                  selected: c.method == m,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    if (m != PaymentMethod.dinheiro) cashController.clear();
                    c.setMethod(m);
                  },
                ),
            ],
          ),
          if (c.method == PaymentMethod.dinheiro) ...[
            const SizedBox(height: 14),
            TextField(
              controller: cashController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: c.setCashReceived,
              decoration: InputDecoration(
                hintText: 'Valor recebido',
                prefixText: 'R\$ ',
                errorText: cashController.text.isNotEmpty && !c.cashIsEnough ? 'Valor menor que o total' : null,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('Troco', style: TextStyle(fontWeight: FontWeight.w700, color: AppTheme.textMuted)),
                const Spacer(),
                Text(_brl(c.change), style: AppTheme.display(size: 18, color: AppTheme.success)),
              ],
            ),
          ],
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(color: AppTheme.accentSoft, borderRadius: BorderRadius.circular(18)),
            child: Row(
              children: [
                const Expanded(child: Text('Total a pagar', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                Text(_brl(c.selectedTotal), style: AppTheme.display(size: 28, color: AppTheme.textDark)),
              ],
            ),
          ),
          if (c.errorMessage != null) ...[
            const SizedBox(height: 12),
            HintBanner(text: c.errorMessage!, icon: Icons.error_outline_rounded, tone: AppTone.danger),
          ],
          const SizedBox(height: 14),
          if (c.exitReleased)
            const StatusPill(label: 'Saída liberada para as pulseiras quitadas', tone: AppTone.success),
          if (group.bracelets.any((b) => b.isSettled && !b.exited))
            TextButton.icon(
              onPressed: c.isLoading ? null : c.releaseExit,
              icon: const Icon(Icons.logout_rounded),
              label: const Text('Liberar saída das pulseiras quitadas'),
            ),
          AppButton(
            label: c.selectedTotal > 0 ? 'Confirmar ${_brl(c.selectedTotal)}' : 'Nada a pagar',
            icon: Icons.check_circle_outline_rounded,
            loading: c.isLoading,
            onPressed: c.canPay ? onPay : null,
          ),
        ],
      ),
    );
  }
}

/// Atalho do painel de pagamento: pagar só a pulseira lida ou o grupo todo.
class _ScopeButton extends StatelessWidget {
  const _ScopeButton({
    required this.icon,
    required this.title,
    required this.value,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = selected ? Colors.white : (enabled ? AppTheme.textDark : AppTheme.textSubtle);
    return Material(
      color: selected ? AppTheme.primary : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: selected ? AppTheme.primary : AppTheme.border, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                icon,
                size: 22,
                color: selected ? AppTheme.accent : (enabled ? AppTheme.primary : AppTheme.textSubtle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: fg),
                    ),
                    Text(value, style: AppTheme.display(size: 16, color: fg)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MethodButton extends StatelessWidget {
  const _MethodButton({required this.method, required this.selected, required this.onTap});

  final PaymentMethod method;
  final bool selected;
  final VoidCallback onTap;

  IconData get _icon {
    switch (method) {
      case PaymentMethod.pix:
        return Icons.qr_code_2_rounded;
      case PaymentMethod.credito:
        return Icons.credit_card_rounded;
      case PaymentMethod.debito:
        return Icons.payment_rounded;
      case PaymentMethod.dinheiro:
        return Icons.payments_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : AppTheme.textDark;
    return Material(
      color: selected ? AppTheme.primary : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: selected ? AppTheme.primary : AppTheme.border, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(_icon, size: 22, color: selected ? AppTheme.accent : AppTheme.primary),
            const SizedBox(width: 8),
            Text(method.label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: fg)),
          ],
        ),
      ),
    );
  }
}
