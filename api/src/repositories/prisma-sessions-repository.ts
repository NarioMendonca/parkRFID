import { Decimal } from "decimal.js";
import type { Payment } from "@/entities/payment.js";
import { Session } from "@/entities/session.js";
import { SessionGroup } from "@/entities/session-group.js";
import { prisma } from "@/lib/prisma.js";
import type { Prisma, Sessions } from "../../generated/prisma/client.js";

export async function toSessionEntity(session: Sessions, group: SessionGroup) {
	return Session.restore({
		...session,
		total: new Decimal(session.total.toString()),
		group
	});
}

export class PrismaSessionsRepository {
	constructor(private db: Prisma.TransactionClient = prisma) {}

	async findActiveSessionByBraceletId(braceletId: string) {
		const session = await this.db.sessions.findFirst({
			where: {
				braceletId,
				status: "OPEN"
			},
		});

		return session;
	}

	async findActiveSessionGroupById(id: string) {
		const sessionGroup = await this.db.sessionsGroup.findFirst({
			where: {
				id,
				status: "OPEN"
			},
			include: {
				_count: {
					select: {
						session: {
							where: {
								status: 'OPEN'
							}
						}
					}
				}
			}
		});

		if (!sessionGroup) {
			return null;
		}

		const sessionsCount = sessionGroup._count.session

		return SessionGroup.restore({
			...sessionGroup,
			balance: new Decimal(sessionGroup.balance.toString()),
			size: sessionsCount,
		});
	}

	async findActiveSessionGroupByCpf(cpf: string) {
		const sessionGroup = await this.db.sessionsGroup.findFirst({
			where: {
				responsibleCpf: cpf,
				status: "OPEN"
			}
		})

		return sessionGroup
	}


	async createSessionGroup(sessionGroup: SessionGroup) {
		const createdSessionGroup = await this.db.sessionsGroup.create({
			data: {
				id: sessionGroup.id,
				responsibleCpf: sessionGroup.responsibleCpf,
				responsiblePhoneNumber: sessionGroup.responsiblePhoneNumber,
				balance: sessionGroup.balance,
				checkoutDt: sessionGroup.checkoutDt,
				createdAt: sessionGroup.createdAt,
				status: sessionGroup.status
			},
		});

		return createdSessionGroup
	}

	async deleteSessionGroup(id: string) {
		await this.db.sessionsGroup.delete({
			where: {
				id
			}
		})
	}

	async createSession(session: Session) {
		await this.db.sessions.create({
			data: {
				id: session.id,
				ownerName: session.ownerName,
				braceletId: session.braceletId,
				checkinDate: session.checkinDate,
				checkoutDate: session.checkoutDate,
				status: session.status,
				total: session.total,
				sessionType: session.sessionType,
				sessionGroupId: session.group.id,
			},
		});
	}

	async saveSession(session: Session) {
		await this.db.sessions.update({
			where: {
				id: session.id,
			},
			data: {
				checkoutDate: session.checkoutDate,
				status: session.status,
				total: session.total,
			},
		});
	}

	async saveGroup(sessionGroup: SessionGroup) {
		await this.db.sessionsGroup.update({
			where: {
				id: sessionGroup.id,
			},
			data: {
				balance: sessionGroup.balance,
				checkoutDt: sessionGroup.checkoutDt,
				status: sessionGroup.status
			}
		})
	}

	// Called inside the payment transaction. Only the unpaid shared portion
	// reduces the group's balance; personal consumption belongs to the session.
	async savePayment(session: Session, payment: Payment, method?: string) {
		const shares = await this.db.orderShares.findMany({
			where: { sessionId: session.id, paid: false },
			select: { amount: true },
		});
		if (shares.length > 0) {
			const amount = shares.reduce((sum, share) => sum.add(share.amount), new Decimal(0));
			await this.db.orderShares.updateMany({
				where: { sessionId: session.id, paid: false },
				data: { paid: true },
			});
			await this.db.sessionsGroup.update({
				where: { id: session.group.id },
				data: { balance: session.group.balance.minus(amount) },
			});
		}
		await this.db.sessions.update({
			where: { id: session.id },
			data: { total: session.total },
		});
		await this.db.payments.create({
			data: {
				id: payment.id,
				sessionId: payment.sessionId,
				amount: payment.amount,
				createdAt: payment.createdAt,
				paymentTo: payment.paymentTo,
				method,
			},
		});
	}
}
