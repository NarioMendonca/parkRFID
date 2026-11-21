import { prisma } from "@/lib/prisma.js";
import { NotFoundError } from "@/errors/NotFoundError.js";
import { SessionDTO } from "@/model/dtos/session-dto.js";
import { PrismaBraceletsRepository } from "@/repositories/prisma-bracelets-repository.js";
import { PrismaSessionsRepository } from "@/repositories/prisma-sessions-repository.js";

export type CreateSessionInput = {
	ownerName: string;
	sessionGroupId: string;
	braceletId: string;
	sessionType?: "NORMAL" | "KID";
};

export class CreateSessionUseCase {
	async handle({
		ownerName,
		braceletId,
		sessionGroupId,
		sessionType,
	}: CreateSessionInput): Promise<SessionDTO> {
		return prisma.$transaction(async (tx) => {
			const bracelets = new PrismaBraceletsRepository(tx);
			const sessions = new PrismaSessionsRepository(tx);
			const bracelet = await bracelets.findByUidRfid(braceletId);
			if (!bracelet) {
				throw new NotFoundError("Pulseira não cadastrada");
			}

			const sessionGroup =
				await sessions.findActiveSessionGroupById(sessionGroupId);
			if (!sessionGroup) {
				throw new NotFoundError(
					"Grupo de sessões não encontrado ou já encerrado",
				);
			}

			const session = bracelet.checkin(
				ownerName,
				sessionGroup,
				sessionType ?? "NORMAL",
			);

			await sessions.createSession(session);
			return {
				id: session.id,
				ownerName: ownerName,
				braceletId: session.braceletId,
				checkinDate: session.checkinDate,
				checkoutDate: session.checkoutDate,
				sessionType: session.sessionType,
				status: session.status,
				total: session.total,
				sessionGroupId: session.group.id,
			};
		});
	}
}
