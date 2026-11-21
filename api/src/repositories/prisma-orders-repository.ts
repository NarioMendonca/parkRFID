import type { Order } from "@/entities/order.js";
import type { Session } from "@/entities/session.js";
import { NotFoundError } from "@/errors/NotFoundError.js";
import { prisma } from "@/lib/prisma.js";

export class PrismaOrdersRepository {
	async createOrder(
		order: Order,
		session: Session,
		options: { enqueuePrint?: boolean } = {},
	) {
		await prisma.$transaction(async (tx) => {
			const shared = order.createdFor === "SESSION_GROUP";
			const group = await tx.sessionsGroup.findUnique({
				where: { id: session.group.id, status: "OPEN" },
				include: {
					session: {
						where: { status: "OPEN", ...(shared ? {} : { id: session.id }) },
						orderBy: [{ checkinDate: "asc" }, { id: "asc" }],
						select: { id: true, sessionType: true, total: true },
					},
				},
			});
			if (!group)
				throw new NotFoundError(
					"Grupo de sessões não encontrado ou já encerrado",
				);
			const charges = order.chargesFor(group.session);
			const shares = charges.map(({ session, amount }) => ({
				sessionId: session.id,
				amount,
			}));

			await tx.orders.create({
				data: {
					id: order.id,
					sessionId: session.id,
					sessionGroupId: group.id,
					createdAt: order.createdAt,
					createdFor: order.createdFor,
					tableNumber: order.tableNumber,
					orderItem: { createMany: { data: order.items } },
					...(shared ? { shares: { createMany: { data: shares } } } : {}),
					...(options.enqueuePrint ? { printJob: { create: {} } } : {}),
				},
			});
			for (const { session: recipient, amount } of charges) {
				await tx.sessions.update({
					where: { id: recipient.id },
					data: { total: recipient.total.add(amount) },
				});
			}
			if (shared) {
				await tx.sessionsGroup.update({
					where: { id: group.id },
					data: { balance: group.balance.add(order.balance) },
				});
			}
		});
	}
}
