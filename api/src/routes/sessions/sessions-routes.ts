import type { FastifyInstance } from "fastify";
import { createSessionRoute } from "./create-session.route.js";
import { createSessionGroupRoute } from "./initialize-session-group.route.js";
import { exitRoute } from "./exit.route.js";
import { getSessionHistoryRoute } from "./get-session-history.route.js";
import { paySessionRoute } from "./pay-session.route.js";

import { getCheckoutGroupRoute } from "./get-checkout-group.route.js";
import { paySessionGroupRoute } from "./pay-session-group.route.js";

export async function sessionsRoutes(app: FastifyInstance) {
	app.register(createSessionRoute);
	app.register(createSessionGroupRoute);
	app.register(exitRoute);
	app.register(paySessionRoute);
	app.register(getSessionHistoryRoute);
	app.register(getCheckoutGroupRoute);
	app.register(paySessionGroupRoute);
}
