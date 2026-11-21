import { prisma } from "@/lib/prisma.js";
import { DomainError } from "@/errors/DomainError.js";
import { NotFoundError } from "@/errors/NotFoundError.js";
import { PrismaBraceletsRepository } from "@/repositories/prisma-bracelets-repository.js";
import { PrismaSessionsRepository } from "@/repositories/prisma-sessions-repository.js";

type ExitInput = {
	braceletId: string;
	sessionId?: string;
};

export class ExitUseCase {
	async handle({ braceletId, sessionId }: ExitInput) {
		await prisma.$transaction(async (tx) => {
			const bracelets = new PrismaBraceletsRepository(tx);
			const sessions = new PrismaSessionsRepository(tx);
			const bracelet = await bracelets.findByUidRfid(braceletId);
			if (!bracelet) throw new NotFoundError("Pulseira não cadastrada");
			if (!bracelet.activeSession) {
				throw new NotFoundError(
					"Nenhuma sessão ativa foi encontrada nessa pulseira",
				);
			}
			if (sessionId && sessionId !== bracelet.activeSession.id) {
				throw new DomainError("A pulseira está vinculada a outra sessão", 409);
			}

			const group = bracelet.activeSession.group;
			const closedSession = bracelet.exit()!;
			await sessions.saveSession(closedSession);
			if (group.size === 1) {
				group.close();
				await sessions.saveGroup(group);
			}
		});
	}
}
