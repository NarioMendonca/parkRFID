import { Decimal } from "decimal.js";
import { DomainError } from "@/errors/DomainError.js";
import { NotFoundError } from "@/errors/NotFoundError.js";
import { prisma } from "@/lib/prisma.js";
import { PrismaBraceletsRepository } from "@/repositories/prisma-bracelets-repository.js";
import { PrismaSessionsRepository } from "@/repositories/prisma-sessions-repository.js";
import type { Prisma } from "../../../generated/prisma/client.js";

type SelectedSession = {
	braceletId: string;
	sessionId: string;
	expectedAmount: string;
};
type CheckoutPayment = {
	groupId: string;
	sessions: SelectedSession[];
	method: "pix" | "credito" | "debito" | "dinheiro";
};

export class PaySessionUseCase {
	async handle(input: { braceletId: string }) {
		const paidAmount = await prisma.$transaction((tx) =>
			this.pay(tx, input.braceletId),
		);
		return { paidAmount };
	}

	async payGroup({ groupId, sessions, method }: CheckoutPayment) {
		return prisma.$transaction(async (tx) => {
			let paidAmount = new Decimal(0);
			for (const selected of sessions) {
				const amount = await this.pay(tx, selected.braceletId, {
					...selected,
					groupId,
					method,
				});
				paidAmount = paidAmount.add(amount.toDecimalPlaces(2));
			}
			return { paidAmount };
		});
	}

	private async pay(
		tx: Prisma.TransactionClient,
		braceletId: string,
		checkout?: SelectedSession & Pick<CheckoutPayment, "groupId" | "method">,
	) {
		const bracelet = await new PrismaBraceletsRepository(tx).findByUidRfid(
			braceletId,
		);
		if (!bracelet) throw new NotFoundError("Pulseira não cadastrada");
		const active = bracelet.activeSession;
		if (
			checkout &&
			(active?.id !== checkout.sessionId ||
				active.group.id !== checkout.groupId ||
				!active.total.toDecimalPlaces(2).equals(checkout.expectedAmount))
		) {
			throw new DomainError(
				"A comanda mudou. Consulte novamente antes de pagar.",
				409,
			);
		}
		const { session, payment } = bracelet.pay();
		await new PrismaSessionsRepository(tx).savePayment(
			session,
			payment,
			checkout?.method,
		);
		return payment.amount;
	}
}
