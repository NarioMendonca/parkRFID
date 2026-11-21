import { NotFoundError } from "@/errors/NotFoundError.js";
import { prisma } from "@/lib/prisma.js";
import {
	orderDetails,
	orderToResponse,
} from "@/model/mappers/order-to-response.js";

export async function getSessionHistory(sessionId: string) {
	const [session, orders] = await prisma.$transaction([
		prisma.sessions.findUnique({
			where: { id: sessionId },
			include: { payment: true },
		}),
		prisma.orders.findMany({
			where: { OR: [{ sessionId }, { shares: { some: { sessionId } } }] },
			include: { ...orderDetails, shares: { where: { sessionId } } },
		}),
	]);
	if (!session) throw new NotFoundError("Sessão não encontrada");

	const events = [
		{ type: "CHECKIN" as const, date: session.checkinDate },
		...orders.map((order) => {
			const details = orderToResponse(order);
			const chargedAmount =
				order.createdFor === "SESSION"
					? details.total
					: (order.shares[0]?.amount.toFixed(2) ?? "0.00");
			return { type: "ORDER" as const, ...details, chargedAmount };
		}),
		...session.payment.map((payment) => ({
			type: "PAYMENT" as const,
			date: payment.createdAt,
			paymentId: payment.id,
			amount: payment.amount.toFixed(2),
		})),
		...(session.checkoutDate
			? [{ type: "CHECKOUT" as const, date: session.checkoutDate }]
			: []),
	];
	events.sort((a, b) => a.date.getTime() - b.date.getTime());
	return { session, events };
}
