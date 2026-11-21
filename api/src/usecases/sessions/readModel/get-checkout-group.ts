import { Decimal } from "decimal.js";
import { NotFoundError } from "@/errors/NotFoundError.js";
import { prisma } from "@/lib/prisma.js";
import {
	orderDetails,
	orderToResponse,
} from "@/model/mappers/order-to-response.js";
import { sessionGroupToResponse } from "@/model/mappers/session-group-to-response.js";
import { sessionToResponse } from "@/model/mappers/session-to-response.js";

export async function getCheckoutGroup(braceletId: string) {
	const group = await prisma.sessionsGroup.findFirst({
		where: {
			status: "OPEN",
			session: { some: { braceletId, status: "OPEN" } },
		},
		include: {
			session: {
				orderBy: [{ checkinDate: "asc" }, { id: "asc" }],
				include: { payment: { select: { amount: true } } },
			},
			order: {
				orderBy: [{ createdAt: "asc" }, { id: "asc" }],
				include: {
					...orderDetails,
					shares: { select: { sessionId: true, amount: true } },
				},
			},
		},
	});
	if (!group)
		throw new NotFoundError(
			"Nenhuma sessão ativa foi encontrada nessa pulseira",
		);

	const leader = group.session.find((s) => s.sessionType === "NORMAL");
	return {
		sessionGroup: sessionGroupToResponse(group),
		sessions: group.session.map((session) => ({
			...sessionToResponse(session),
			isLeader: session.id === leader?.id,
			paid: session.payment
				.reduce((sum, p) => sum.add(p.amount), new Decimal(0))
				.toFixed(2),
		})),
		orders: group.order.map((order) => ({
			...orderToResponse(order),
			shares: order.shares.map((share) => ({
				sessionId: share.sessionId,
				amount: share.amount.toFixed(2),
			})),
		})),
	};
}
