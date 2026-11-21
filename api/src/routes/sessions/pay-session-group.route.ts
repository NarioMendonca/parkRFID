import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import z from "zod";
import { PaySessionUseCase } from "@/usecases/sessions/pay-session.js";

const paySession = new PaySessionUseCase();

export async function paySessionGroupRoute(app: FastifyInstance) {
	app.withTypeProvider<ZodTypeProvider>().post(
		"/group/:groupId/pay",
		{
			schema: {
				params: z.object({ groupId: z.string() }),
				body: z.object({
					method: z.enum(["pix", "credito", "debito", "dinheiro"]),
					sessions: z
						.array(
							z.object({
								sessionId: z.string().min(1),
								braceletId: z.string().min(1),
								expectedAmount: z.string().regex(/^\d+(\.\d{1,2})?$/),
							}),
						)
						.min(1),
				}),
				response: {
					200: z.object({ paidAmount: z.string() }),
					404: z.object({ message: z.string() }),
					409: z.object({ message: z.string() }),
				},
			},
		},
		async (request, reply) => {
			const { paidAmount } = await paySession.payGroup({
				...request.params,
				...request.body,
			});
			return reply.send({ paidAmount: paidAmount.toFixed(2) });
		},
	);
}
