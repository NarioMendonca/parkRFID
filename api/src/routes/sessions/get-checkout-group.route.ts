import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import z from "zod";
import { getCheckoutGroup } from "@/usecases/sessions/readModel/get-checkout-group.js";
import { OrderDetailsSchema } from "../schemas/orders/order-details.schema.js";
import { SessionSchema } from "../schemas/session.schema.js";
import { SessionGroupSchema } from "../schemas/initialize-session-group.schema.js";

export async function getCheckoutGroupRoute(app: FastifyInstance) {
	app.withTypeProvider<ZodTypeProvider>().get(
		"/group/:braceletId",
		{
			schema: {
				params: z.object({ braceletId: z.string() }),
				response: {
					200: z.object({
						sessionGroup: SessionGroupSchema,
						sessions: z.array(
							SessionSchema.extend({ paid: z.string(), isLeader: z.boolean() }),
						),
						orders: z.array(
							OrderDetailsSchema.extend({
								shares: z.array(
									z.object({ sessionId: z.string(), amount: z.string() }),
								),
							}),
						),
					}),
					404: z.object({ message: z.string() }),
				},
			},
		},
		async (request, reply) =>
			reply.send(await getCheckoutGroup(request.params.braceletId)),
	);
}
