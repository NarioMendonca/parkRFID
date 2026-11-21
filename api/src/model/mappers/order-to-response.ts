import { Decimal } from "decimal.js";
import type { Prisma } from "../../../generated/prisma/client.js";

export const orderDetails = {
	session: { select: { ownerName: true } },
	orderItem: { include: { menuItem: { select: { name: true } } } },
} satisfies Prisma.OrdersInclude;

export function orderToResponse(
	order: Prisma.OrdersGetPayload<{ include: typeof orderDetails }>,
) {
	let total = new Decimal(0);
	const items = order.orderItem.map((line) => {
		const subtotal = line.unitPrice.mul(line.amount);
		total = total.add(subtotal);
		return {
			menuItemId: line.menuItemId,
			name: line.menuItem.name,
			amount: line.amount,
			unitPrice: line.unitPrice.toFixed(2),
			subtotal: subtotal.toFixed(2),
		};
	});
	return {
		orderId: order.id,
		date: order.createdAt,
		sessionId: order.sessionId,
		ownerName: order.session.ownerName,
		createdFor: order.createdFor,
		tableNumber: order.tableNumber,
		total: total.toFixed(2),
		items,
	};
}
