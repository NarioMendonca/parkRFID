import z from "zod";

export const OrderDetailsSchema = z.object({
	orderId: z.string(),
	date: z.date(),
	sessionId: z.string(),
	ownerName: z.string(),
	createdFor: z.enum(["SESSION", "SESSION_GROUP"]),
	tableNumber: z.string().nullable(),
	total: z.string(),
	items: z.array(
		z.object({
			menuItemId: z.string(),
			name: z.string(),
			amount: z.number(),
			unitPrice: z.string(),
			subtotal: z.string(),
		}),
	),
});
