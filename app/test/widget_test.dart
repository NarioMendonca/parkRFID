import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rfidparque/core/api/api_client.dart';
import 'package:rfidparque/main.dart';

void main() {
  testWidgets('mostra titular, autor e parcela e libera as sessões depois de pagar', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final requests = <RequestOptions>[];
    final interceptor = InterceptorsWrapper(
      onRequest: (request, handler) {
        if (request.path.startsWith('/sessions/')) requests.add(request);
        final data = switch (request.path) {
          '/reports/sessions' => {'activeSessions': 2, 'sessionsCreatedToday': 2},
          '/reports/consumption/today' => {'date': '2026-11-20', 'total': '10.01'},
          '/sessions/group/B' => {
            'sessionGroup': {
              'id': 'grupo',
              'responsibleCpf': '12345678901',
              'responsiblePhoneNumber': '11999999999',
            },
            'sessions': [
              for (final (uid, nome, saldo) in [('A', 'Ana', '5.01'), ('B', 'Bruno', '5.00')])
                {
                  'id': 's$uid',
                  'braceletId': uid,
                  'ownerName': nome,
                  'sessionType': 'NORMAL',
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
                  {
                    'menuItemId': 'i',
                    'name': 'Suco',
                    'amount': 1,
                    'unitPrice': '10.01',
                    'subtotal': '10.01',
                  },
                ],
                'shares': [
                  {'sessionId': 'sA', 'amount': '5.01'},
                  {'sessionId': 'sB', 'amount': '5.00'},
                ],
              },
            ],
          },
          '/sessions/group/grupo/pay' => {'paidAmount': '10.01'},
          '/sessions/A/exit' || '/sessions/B/exit' => {'message': 'Exit authorized'},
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
    await tester.enterText(find.byType(TextField), 'b');
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();

    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('Bruno'), findsOneWidget);
    expect(find.text('Suco'), findsOneWidget);
    expect(find.text('1x'), findsOneWidget);
    await tester.tap(find.text('Por pulseira'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ExpansionTile, 'Ana'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pedido de Bruno'), findsOneWidget);
    expect(find.text('Parcela de Ana · R\$ 5,01'), findsOneWidget);

    await tester.tap(find.text('Confirmar R\$ 10,01'));
    await tester.pumpAndSettle();
    expect(find.text('Pagamento confirmado'), findsOneWidget);
    expect(requests[1].data, {
      'method': 'pix',
      'sessions': [
        {'sessionId': 'sA', 'braceletId': 'A', 'expectedAmount': '5.01'},
        {'sessionId': 'sB', 'braceletId': 'B', 'expectedAmount': '5.00'},
      ],
    });
    await tester.tap(find.text('Liberar saída'));
    await tester.pumpAndSettle();
    expect(find.text('Saída liberada para as pulseiras quitadas'), findsOneWidget);
    expect(requests.skip(2).map((r) => r.queryParameters['sessionId']), ['sA', 'sB']);
  });
}
