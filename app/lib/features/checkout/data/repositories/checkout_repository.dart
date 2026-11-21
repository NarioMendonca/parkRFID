import 'package:dio/dio.dart';

import '../models/checkout_models.dart';

class CheckoutRepository {
  final Dio _dio;

  CheckoutRepository(this._dio);

  Future<CheckoutGroup> fetchGroupByBracelet(String uid) async {
    try {
      final response = await _dio.get('/sessions/group/${Uri.encodeComponent(uid)}');
      return CheckoutGroup.fromJson(response.data);
    } on DioException catch (e) {
      throw _handleError(e, 'Não foi possível consultar a comanda.');
    }
  }

  Future<double> pay(String groupId, List<CheckoutBracelet> sessions, PaymentMethod method) async {
    try {
      final response = await _dio.post(
        '/sessions/group/$groupId/pay',
        data: {
          'method': method.name,
          'sessions': [
            for (final b in sessions)
              {
                'sessionId': b.sessionId,
                'braceletId': b.braceletId,
                'expectedAmount': b.pending.toStringAsFixed(2),
              },
          ],
        },
      );
      return double.parse(response.data['paidAmount']);
    } on DioException catch (e) {
      throw _handleError(
        e,
        'Não foi possível confirmar o pagamento. Consulte a comanda novamente.',
      );
    }
  }

  Future<void> exitBracelet(CheckoutBracelet bracelet) async {
    try {
      await _dio.post(
        '/sessions/${Uri.encodeComponent(bracelet.braceletId)}/exit',
        data: const {},
        queryParameters: {'sessionId': bracelet.sessionId},
      );
    } on DioException catch (e) {
      throw _handleError(e, 'Não foi possível liberar a saída.');
    }
  }

  Exception _handleError(DioException e, String defaultMessage) {
    final data = e.response?.data;
    return Exception(data is Map && data['message'] is String ? data['message'] : defaultMessage);
  }
}
