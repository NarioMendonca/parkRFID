import { Bracelet } from "@/entities/bracelet.js";
import { prisma } from "@/lib/prisma.js";
import { PrismaSessionsRepository, toSessionEntity } from "./prisma-sessions-repository.js";

import type { Prisma } from "../../generated/prisma/client.js";

export class PrismaBraceletsRepository {
	private sessionRepository: PrismaSessionsRepository;

	constructor(private db: Prisma.TransactionClient = prisma) {
		this.sessionRepository = new PrismaSessionsRepository(db);
	}

	async findByUidRfid(uid_rfid: string) {
		const braceletData = await this.db.bracelets.findFirst({
			where: {
				uid_rfid,
			},
		});
		if (!braceletData) {
			return null;
		}

		const bracelet = Bracelet.restore({
			id: braceletData.id,
			uidRfid: braceletData.uid_rfid,
			createdAt: braceletData.createdAt,
			activeSession: null,
		});

		const session = await this.sessionRepository.findActiveSessionByBraceletId(uid_rfid)
		if (!session) {
			return bracelet
		}
		
		const sessionGroup = await this.sessionRepository.findActiveSessionGroupById(session.sessionGroupId)
		if (!sessionGroup) {
			return bracelet
		}

		const braceleteWithSession = Bracelet.restore({
			id: braceletData.id,
			uidRfid: braceletData.uid_rfid,
			createdAt: braceletData.createdAt,
			activeSession: await toSessionEntity(session, sessionGroup),
		});
		return braceleteWithSession
	}

	async register(bracelet: Bracelet) {
		await this.db.bracelets.create({
			data: {
				id: bracelet.id,
				uid_rfid: bracelet.uidRfid,
				createdAt: bracelet.createdAt,
			},
		});
	}

	async remove(uid_rfid: string) {
		await this.db.bracelets.delete({
			where: {
				uid_rfid,
			},
		});
	}
}
