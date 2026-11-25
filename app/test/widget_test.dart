import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rfidparque/core/api/api_client.dart';
import 'package:rfidparque/main.dart';

/// Grupo com Ana (líder), Bruno e uma criança (Caio). Bruno pediu um suco de
/// R$ 10,01 para o grupo (dividido entre os dois adultos) e uma água só para ele.
Map<String, dynamic> _grupo() => {
  'sessionGroup': {
    'id': 'grupo',
    'responsibleCpf': '12345678901',
    'responsiblePhoneNumber': '11999999999',
  },
  'sessions': [
    for (final (uid, nome, saldo, tipo) in [
      ('A', 'Ana', '5.01', 'NORMAL'),
      ('B', 'Bruno', '9.00', 'NORMAL'),
      ('C', 'Caio', '0.00', 'KID'),
    ])
      {
        'id': 's$uid',
        'braceletId': uid,
        'ownerName': nome,
        'sessionType': tipo,
        'isLeader': uid == 'A',
        'checkinDate': '2026-11-20T09:00:00Z',
        'status': 'OPEN',
        'total': saldo,
        'paid': '0.00',
      },
  ],
  'orders': [
    {
      'orderId': 'p',
      'sessionId': 'sB',
      'ownerName': 'Bruno',
      'createdFor': 'SESSION_GROUP',
      'date': '2026-11-20T10:00:00Z',
      'total': '10.01',
      'items': [
        {'menuItemId': 'i', 'name': 'Suco', 'amount': 1, 'unitPrice': '10.01', 'subtotal': '10.01'},
      ],
      'shares': [
        {'sessionId': 'sA', 'amount': '5.01'},
        {'sessionId': 'sB', 'amount': '5.00'},
      ],
    },
    {
      'orderId': 'q',
      'sessionId': 'sB',
      'ownerName': 'Bruno',
      'createdFor': 'SESSION',
      'date': '2026-11-20T10:30:00Z',
      'total': '4.00',
      'items': [
        {'menuItemId': 'j', 'name': 'Água', 'amount': 2, 'unitPrice': '2.00', 'subtotal': '4.00'},
      ],
      'shares': [],
    },
  ],
};

/// Abre o checkout lendo a pulseira [uid] e devolve as chamadas feitas para /sessions.
Future<List<RequestOptions>> _abrirCheckout(WidgetTester tester, String uid) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1440, 900);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final requests = <RequestOptions>[];
  final interceptor = InterceptorsWrapper(
    onRequest: (request, handler) {
      if (request.path.startsWith('/sessions/')) requests.add(request);
      final data = switch (request.path) {
        '/reports/sessions' => {'activeSessions': 3, 'sessionsCreatedToday': 3},
        '/reports/consumption/today' => {'date': '2026-11-20', 'total': '14.01'},
        '/sessions/group/A' || '/sessions/group/B' => _grupo(),
        '/sessions/group/grupo/pay' => {
          'paidAmount': ((request.data['sessions'] as List).fold<int>(
                    0,
                    (sum, s) => sum + (double.parse(s['expectedAmount']) * 100).round(),
                  ) /
                  100)
              .toStringAsFixed(2),
        },
        '/sessions/A/exit' || '/sessions/B/exit' || '/sessions/C/exit' => {'message': 'Exit authorized'},
        _ => throw StateError('Rota inesperada: ${request.path}'),
      };
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: data));
    },
  );
  ApiClient.dio.interceptors.add(interceptor);
  addTearDown(() => ApiClient.dio.interceptors.remove(interceptor));

  await tester.pumpWidget(const MyApp());
  await tester.pumpAndSettle();
  await tester.tap(find.text('Checkout'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), uid.toLowerCase());
  await tester.tap(find.text('Buscar'));
  await tester.pumpAndSettle();
  return requests;
}

void main() {
  testWidgets('abre no checkout da pulseira lida, separa grupo e próprio e paga só ela', (tester) async {
    final requests = await _abrirCheckout(tester, 'B');

    // Aba da pulseira lida, com o consumo próprio separado da parcela do grupo.
    expect(find.text('Pedidos de Bruno'), findsOneWidget);
    expect(find.text('Água'), findsOneWidget);
    expect(find.text('Parcela da comanda compartilhada'), findsWidgets);
    expect(find.textContaining('Pedido de Bruno'), findsOneWidget);
    expect(find.text('Total a pagar de Bruno'), findsOneWidget);
    expect(
      find.textContaining('Outra pulseira do grupo tem R\$ 5,01 pendentes', skipOffstage: false),
      findsOneWidget,
    );

    // Já vem pronta para pagar só a própria pulseira.
    await tester.tap(find.text('Confirmar R\$ 9,00'));
    await tester.pumpAndSettle();
    expect(find.text('Pagamento confirmado'), findsOneWidget);
    expect(requests[1].data, {
      'method': 'pix',
      'sessions': [
        {'sessionId': 'sB', 'braceletId': 'B', 'expectedAmount': '9.00'},
      ],
    });
    expect(find.textContaining('Ainda há R\$ 5,01 pendentes em 1 pulseira(s)'), findsOneWidget);
  });

  testWidgets('comanda compartilhada mostra só os pedidos do grupo e a divisão; paga o grupo todo', (
    tester,
  ) async {
    final requests = await _abrirCheckout(tester, 'B');

    await tester.tap(find.text('Comanda compartilhada'));
    await tester.pumpAndSettle();
    expect(find.text('Suco'), findsOneWidget);
    expect(find.text('Água'), findsNothing);
    expect(find.text('Quanto sai para cada um'), findsOneWidget);
    expect(find.text('R\$ 10,01 dividido igualmente entre 2 adultos.'), findsOneWidget);
    expect(find.text('Pulseiras infantis não entram na divisão.'), findsOneWidget);

    await tester.tap(find.text('Por pulseira'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ExpansionTile, 'Ana'));
    await tester.pumpAndSettle();
    expect(find.text('Pedidos de Ana'), findsOneWidget);
    expect(find.text('Nenhum pedido próprio.'), findsOneWidget);
    expect(find.text('R\$ 10,01 ÷ 2 = R\$ 5,01', findRichText: true), findsOneWidget);

    await tester.tap(find.text('Grupo todo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar R\$ 14,01'));
    await tester.pumpAndSettle();
    expect(find.text('Pagamento confirmado'), findsOneWidget);
    expect(requests[1].data, {
      'method': 'pix',
      'sessions': [
        {'sessionId': 'sA', 'braceletId': 'A', 'expectedAmount': '5.01'},
        {'sessionId': 'sB', 'braceletId': 'B', 'expectedAmount': '9.00'},
      ],
    });
    await tester.tap(find.text('Liberar saída'));
    await tester.pumpAndSettle();
    expect(find.text('Saída liberada para as pulseiras quitadas'), findsOneWidget);
    expect(requests.skip(2).map((r) => r.queryParameters['sessionId']), ['sA', 'sB', 'sC']);
  });
}
