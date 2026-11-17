/// Tipo da sessão da pulseira, com o valor que a API espera em `sessionType`.
enum SessionType {
  normal('NORMAL', 'Adulto'),
  kid('KID', 'Infantil');

  const SessionType(this.apiValue, this.label);

  final String apiValue;
  final String label;

  bool get isKid => this == SessionType.kid;
}

/// Pulseira lida durante o check-in, ainda não enviada para a API.
class CheckinBraceletModel {
  final String braceletId;
  final SessionType type;

  /// Nome de quem vai usar a pulseira (`ownerName` da sessão na API).
  final String ownerName;

  /// A primeira pulseira do grupo é a do líder (responsável).
  final bool isLeader;

  const CheckinBraceletModel({
    required this.braceletId,
    required this.type,
    required this.ownerName,
    this.isLeader = false,
  });

  CheckinBraceletModel copyWith({SessionType? type, bool? isLeader}) {
    return CheckinBraceletModel(
      braceletId: braceletId,
      type: type ?? this.type,
      ownerName: ownerName,
      isLeader: isLeader ?? this.isLeader,
    );
  }
}
