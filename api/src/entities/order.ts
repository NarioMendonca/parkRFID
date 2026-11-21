import { randomUUID } from "node:crypto";
import { Decimal } from "decimal.js";
import { DomainError } from "@/errors/DomainError.js";
import { NotFoundError } from "@/errors/NotFoundError.js";
import type { MenuItem } from "./menu-item.js";
import type { Session } from "./session.js";

export type OrderItem = {
	menuItemId: string;
	amount: number;
};

// The unit price is kept so the order value doesn't change with the menu
export type OrderLine = OrderItem & {
	unitPrice: Decimal;
};

export type OrderCreatedFor = "SESSION" | "SESSION_GROUP";

type OrderProps = {
	ownerName: string;
	id: string;
	sessionId: string;
	createdAt: Date;
	items: OrderLine[];
	balance: Decimal;
	createdFor: OrderCreatedFor;
	tableNumber: string | null;
};

type PlaceOrderInput = {
	session: Session;
	items: OrderItem[];
	menuItems: MenuItem[];
	createdFor: OrderCreatedFor;
	tableNumber?: string;
};

export class Order {
	private constructor(private props: OrderProps) {}

	static place({
		session,
		items,
		menuItems,
		createdFor,
		tableNumber,
	}: PlaceOrderInput) {
		const menuItemsById = new Map(
			menuItems.map((menuItem) => [menuItem.id, menuItem]),
		);

		const lines = items.map((item) => {
			const menuItem = menuItemsById.get(item.menuItemId);
			if (!menuItem) {
				throw new NotFoundError(
					`O item do menu com Id ${item.menuItemId} é inválido`,
				);
			}

			if (!menuItem.isAvaliable) {
				throw new DomainError(`'${menuItem.name}' não está disponível`, 409);
			}

			return { ...item, unitPrice: menuItem.price };
		});

		const orderTotalBalance = lines.reduce(
			(balance, line) => balance.add(line.unitPrice.mul(line.amount)),
			new Decimal("0"),
		);

		return new Order({
			id: randomUUID(),
			sessionId: session.id,
			ownerName: session.ownerName,
			createdAt: new Date(),
			items: lines,
			balance: orderTotalBalance.toDecimalPlaces(2),
			createdFor,
			tableNumber: tableNumber ?? null,
		});
	}

	chargesFor(openSessions: Pick<Session, "id" | "total" | "sessionType">[]) {
		const author = openSessions.find((s) => s.id === this.sessionId);
		if (!author)
			throw new NotFoundError(
				"Nenhuma sessão ativa foi encontrada nessa pulseira",
			);
		if (this.createdFor === "SESSION")
			return [{ session: author, amount: this.balance }];

		const adults = openSessions.filter((s) => s.sessionType === "NORMAL");
		if (adults.length === 0) {
			throw new DomainError(
				"O grupo não tem sessões adultas ativas para dividir o pedido",
				409,
			);
		}
		// Sessions arrive in check-in order. Give each remaining cent to one adult.
		const cents = this.balance.mul(100);
		const base = cents.divToInt(adults.length);
		const remaining = cents.mod(adults.length).toNumber();
		return adults.map((session, index) => ({
			session,
			amount: base.add(index < remaining ? 1 : 0).div(100),
		}));
	}

	get ownerName() {
		return this.props.ownerName;
	}

	get id() {
		return this.props.id;
	}

	get sessionId() {
		return this.props.sessionId;
	}

	get createdAt() {
		return this.props.createdAt;
	}

	get items() {
		return this.props.items;
	}

	get balance(): Decimal {
		return this.props.balance;
	}

	get createdFor() {
		return this.props.createdFor;
	}

	get tableNumber() {
		return this.props.tableNumber;
	}
}
