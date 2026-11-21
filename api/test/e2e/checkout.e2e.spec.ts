import { describe, expect, it } from "vitest";
import { prisma } from "@/lib/prisma.js";
import { createTestApp } from "../helpers/app.js";
import {
	BRACELET_UID,
	createMenuItem,
	createSessionGroup,
	placeOrder,
	registerBracelet,
} from "../helpers/factories.js";

const app = await createTestApp();

async function openGroup() {
	await registerBracelet(app);
	const { sessionGroup, session } = (await createSessionGroup(app)).json();
	return { groupId: sessionGroup.id as string, leaderId: session.id as string };
}

async function join(
	groupId: string,
	ownerName: string,
	sessionType: "KID" | "NORMAL" = "NORMAL",
) {
	const braceletId = await registerBracelet(app, ownerName);
	const response = await app.inject({
		method: "POST",
		url: "/sessions/checkin",
		payload: { ownerName, braceletId, sessionType, sessionGroupId: groupId },
	});
	expect(response.statusCode).toBe(200);
	return response.json().session.id as string;
}

type Selection = {
	sessionId: string;
	braceletId: string;
	expectedAmount: string;
};

function pay(groupId: string, sessions: Selection[]) {
	return app.inject({
		method: "POST",
		url: `/sessions/group/${groupId}/pay`,
		payload: { method: "pix", sessions },
	});
}

describe("checkout", () => {
	it("divide os centavos entre os adultos presentes, registra o autor e mantém os itens uma única vez", async () => {
		const { groupId, leaderId } = await openGroup();
		const adultId = await join(groupId, "Ana");
		const kidId = await join(groupId, "Bia", "KID");
		const item = await createMenuItem(app, { price: "10.01" });
		const lines = [{ menuItemId: item.id, amount: 1 }];
		await placeOrder(app, "Bia", lines, "SESSION_GROUP");
		await placeOrder(app, "Bia", lines);
		await join(groupId, "Eva");

		const response = await app.inject({ url: "/sessions/group/Bia" });
		expect(response.statusCode).toBe(200);
		const { sessionGroup, sessions, orders } = response.json();
		expect(sessionGroup).toMatchObject({
			id: groupId,
			responsibleCpf: "12345678901",
			responsiblePhoneNumber: "11999999999",
		});
		expect(sessions).toMatchObject([
			{ id: leaderId, total: "5.01", isLeader: true },
			{ id: adultId, ownerName: "Ana", total: "5" },
			{ id: kidId, ownerName: "Bia", total: "10.01" },
			{ ownerName: "Eva", total: "0" },
		]);
		expect(orders).toHaveLength(2);
		expect(orders[0]).toMatchObject({
			createdFor: "SESSION_GROUP",
			sessionId: kidId,
			ownerName: "Bia",
			total: "10.01",
			items: [{ menuItemId: item.id, amount: 1, unitPrice: "10.01" }],
		});
		expect(orders[0].shares).toHaveLength(2);
		expect(orders[0].shares).toEqual(
			expect.arrayContaining([
				{ sessionId: leaderId, amount: "5.01" },
				{ sessionId: adultId, amount: "5.00" },
			]),
		);
		const history = await app.inject({ url: `/sessions/${adultId}/history` });
		expect(history.json().events).toMatchObject([
			{ type: "CHECKIN" },
			{
				type: "ORDER",
				ownerName: "Bia",
				total: "10.01",
				chargedAmount: "5.00",
			},
		]);
		const kidHistory = await app.inject({ url: `/sessions/${kidId}/history` });
		expect(kidHistory.json().events).toMatchObject([
			{ type: "CHECKIN" },
			{ type: "ORDER", chargedAmount: "0.00" },
			{ type: "ORDER", chargedAmount: "10.01" },
		]);
	});

	it("quita só a seleção, rejeita saldos desatualizados e permite fechar o restante do grupo depois", async () => {
		const { groupId, leaderId } = await openGroup();
		const adultId = await join(groupId, "Ana");
		const item = await createMenuItem(app, { price: "0.30" });
		const lines = [{ menuItemId: item.id, amount: 1 }];
		await placeOrder(app, "Ana", lines, "SESSION_GROUP");
		const leader = {
			sessionId: leaderId,
			braceletId: BRACELET_UID,
			expectedAmount: "0.15",
		};
		const ana = {
			sessionId: adultId,
			braceletId: "Ana",
			expectedAmount: "0.15",
		};

		expect(
			(await pay(groupId, [leader, { ...ana, expectedAmount: "0.10" }]))
				.statusCode,
		).toBe(409);
		expect(await prisma.payments.count()).toBe(0);
		expect((await pay(groupId, [ana])).json()).toEqual({ paidAmount: "0.15" });
		expect((await pay(groupId, [ana])).statusCode).toBe(409);
		expect(await prisma.payments.findFirst()).toMatchObject({
			method: "pix",
			sessionId: adultId,
		});
		expect(
			(
				await prisma.sessionsGroup.findUniqueOrThrow({ where: { id: groupId } })
			).balance.toString(),
		).toBe("0.15");
		expect(
			(
				await app.inject({
					method: "POST",
					url: `/sessions/${BRACELET_UID}/exit`,
				})
			).statusCode,
		).toBe(409);
		expect(
			(
				await app.inject({
					method: "POST",
					url: `/sessions/Ana/exit?sessionId=${adultId}`,
				})
			).statusCode,
		).toBe(200);
		expect((await app.inject({ url: "/sessions/group/Ana" })).statusCode).toBe(
			404,
		);

		await placeOrder(app, BRACELET_UID, lines, "SESSION_GROUP");
		const { sessions } = (
			await app.inject({ url: `/sessions/group/${BRACELET_UID}` })
		).json();
		expect(sessions).toMatchObject([
			{ total: "0.45", paid: "0.00" },
			{ total: "0", paid: "0.15", status: "CLOSED" },
		]);

		// A reassigned UID must never settle or close the new owner's account.
		const nextGroup = await createSessionGroup(app, "Ana", "10987654321");
		expect(nextGroup.statusCode).toBe(200);
		expect((await pay(groupId, [ana])).statusCode).toBe(409);
		expect(
			(
				await app.inject({
					method: "POST",
					url: `/sessions/Ana/exit?sessionId=${adultId}`,
				})
			).statusCode,
		).toBe(409);

		expect(
			(await pay(groupId, [{ ...leader, expectedAmount: "0.45" }])).json(),
		).toEqual({ paidAmount: "0.45" });
		expect(
			(
				await app.inject({
					method: "POST",
					url: `/sessions/${BRACELET_UID}/exit`,
				})
			).statusCode,
		).toBe(200);
		const closed = await prisma.sessionsGroup.findUniqueOrThrow({
			where: { id: groupId },
		});
		expect(closed.status).toBe("CLOSED");
		expect(closed.balance.toString()).toBe("0");
	});

	it("mantém os totais ao lançar pedidos simultâneos e registra uma quitação por sessão", async () => {
		const { groupId, leaderId } = await openGroup();
		const adultId = await join(groupId, "Ana");
		const item = await createMenuItem(app, { price: "0.03" });
		const lines = [{ menuItemId: item.id, amount: 1 }];
		await Promise.all([
			placeOrder(app, "Ana", lines, "SESSION_GROUP"),
			placeOrder(app, BRACELET_UID, lines, "SESSION_GROUP"),
		]);
		const selection = [
			{ braceletId: BRACELET_UID, sessionId: leaderId, expectedAmount: "0.04" },
			{ braceletId: "Ana", sessionId: adultId, expectedAmount: "0.02" },
		];
		const payments = await Promise.all([
			pay(groupId, selection),
			pay(groupId, selection),
		]);
		expect(payments.map((r) => r.statusCode).sort()).toEqual([200, 409]);
		expect(payments.find((r) => r.statusCode === 200)?.json()).toEqual({
			paidAmount: "0.06",
		});
		expect(await prisma.payments.count()).toBe(2);
		expect(
			(
				await prisma.sessionsGroup.findUniqueOrThrow({ where: { id: groupId } })
			).balance.toString(),
		).toBe("0");
	});

	it("rejeita o rateio sem adulto ativo e a leitura de uma pulseira sem sessão", async () => {
		const { groupId } = await openGroup();
		await join(groupId, "Bia", "KID");
		await app.inject({ method: "POST", url: `/sessions/${BRACELET_UID}/exit` });
		const item = await createMenuItem(app);
		const response = await app.inject({
			method: "POST",
			url: "/orders",
			payload: {
				braceletId: "Bia",
				createdFor: "SESSION_GROUP",
				items: [{ menuItemId: item.id, amount: 1 }],
			},
		});
		expect(response.statusCode).toBe(409);
		expect(await prisma.orders.count()).toBe(0);
		expect(
			(await app.inject({ url: "/sessions/group/sem-sessao" })).statusCode,
		).toBe(404);
	});
});
