import 'package:dio/dio.dart';
import '../models/session_group_model.dart';
import '../models/session_model.dart';

class SessionsRepository {
  final Dio _dio;

  SessionsRepository(this._dio);


  /// Abre o grupo já com a pulseira do responsável.
  ///
  /// API: `POST /sessions/checkin/group` → `{ sessionGroup, session, message }`.
  /// A pulseira do responsável tem que ser NORMAL (a API recusa KID) e não pode
  /// existir outro grupo ativo com o mesmo CPF (409).
  Future<({SessionGroupModel group, SessionModel session})> initializeGroup({
    required String responsibleCpf,
    required String responsiblePhoneNumber,
    required String responsibleBraceletId,
    required String responsibleOwnerName,
  }) async {
    try {
      final response = await _dio.post(
        '/sessions/checkin/group',
        data: {
          'responsibleCpf': responsibleCpf,
          'responsiblePhoneNumber': responsiblePhoneNumber,
          'groupFirstSession': {
            'ownerName': responsibleOwnerName,
            'braceletId': responsibleBraceletId,
            'sessionType': 'NORMAL',
          },
        },
      );

      return (
        group: SessionGroupModel.fromJson(response.data['sessionGroup']),
        session: SessionModel.fromJson(response.data['session']),
      );
    } on DioException catch (e) {
      throw _handleError(e, 'Erro ao criar grupo do responsável.');
    }
  }


  Future<SessionModel> checkinBracelet({
    required String braceletId,
    required String ownerName,
    required String sessionGroupId,
    String sessionType = 'NORMAL',
  }) async {
    try {
      final response = await _dio.post(
        '/sessions/checkin',
        data: {
          'ownerName': ownerName,
          'braceletId': braceletId,
          'sessionGroupId': sessionGroupId,
          'sessionType': sessionType,
        },
      );


      final sessionData = response.data['session'];
      return SessionModel.fromJson(sessionData);
    } on DioException catch (e) {
      throw _handleError(e, 'Erro ao vincular pulseira.');
    }
  }


  Future<void> exitBracelet(String braceletId) async {
    try {
      await _dio.post('/sessions/$braceletId/exit');
    } on DioException catch (e) {
      throw _handleError(e, 'Saída não autorizada.');
    }
  }



  Future<String> paySession(String braceletId) async {
    try {
      final response = await _dio.post('/sessions/$braceletId/pay');

      return response.data['paidAmount'];
    } on DioException catch (e) {
      throw _handleError(e, 'Erro ao pagar sessão da pulseira.');
    }
  }


  Exception _handleError(DioException e, String defaultMessage) {
    if (e.response?.data != null && e.response?.data is Map) {
      final apiMessage = e.response?.data['message'];
      if (apiMessage != null && apiMessage.toString().isNotEmpty) {
        return Exception(apiMessage);
      }
    }
    return Exception(defaultMessage);
  }
}