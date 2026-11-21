BEGIN TRANSACTION;
CREATE TABLE "OrderShares" (
    "orderId" TEXT NOT NULL REFERENCES "Orders"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
    "sessionId" TEXT NOT NULL REFERENCES "Sessions"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
    "amount" DECIMAL NOT NULL,
    "paid" BOOLEAN NOT NULL DEFAULT false,
    PRIMARY KEY ("orderId", "sessionId")
);
CREATE INDEX "OrderShares_sessionId_paid_idx" ON "OrderShares"("sessionId", "paid");
ALTER TABLE "Payments" ADD COLUMN "method" TEXT;

-- Before checkout, shared orders were charged only to the group. Transfer open
-- groups' outstanding orders to adults present at purchase whose visits are still open.
-- Abort atomically if an old balance would have no adult to receive it.
CREATE TEMP TABLE checkout_migration_check (
    ok INTEGER CONSTRAINT unallocated_legacy_order_requires_reconciliation CHECK (ok = 1)
);
INSERT INTO checkout_migration_check
SELECT EXISTS (SELECT 1 FROM Sessions s WHERE s.sessionGroupId = o.sessionGroupId
               AND s.status = 'OPEN' AND s.sessionType = 'NORMAL' AND s.checkinDate <= o.createdAt)
FROM Orders o JOIN SessionsGroup g ON g.id = o.sessionGroupId
WHERE g.status = 'OPEN' AND o.createdFor = 'SESSION_GROUP';
DROP TABLE checkout_migration_check;

WITH order_totals AS (
    SELECT o.id, o.sessionGroupId, o.createdAt, CAST(ROUND(SUM(i.amount * i.unitPrice) * 100) AS INTEGER) AS cents
    FROM Orders o JOIN OrderItems i ON i.orderId = o.id
    JOIN SessionsGroup g ON g.id = o.sessionGroupId
    WHERE o.createdFor = 'SESSION_GROUP' AND g.status = 'OPEN'
    GROUP BY o.id
), recipients AS (
    SELECT o.id, o.cents, s.id AS sessionId,
           COUNT(*) OVER (PARTITION BY o.id) AS adults,
           ROW_NUMBER() OVER (PARTITION BY o.id ORDER BY s.checkinDate, s.id) AS position
    FROM order_totals o JOIN Sessions s ON s.sessionGroupId = o.sessionGroupId
    WHERE s.status = 'OPEN' AND s.sessionType = 'NORMAL' AND s.checkinDate <= o.createdAt
)
INSERT INTO OrderShares (orderId, sessionId, amount)
SELECT id, sessionId, (cents / adults + (position <= cents % adults)) / 100.0 FROM recipients;

UPDATE Sessions SET total = ROUND(total + (
    SELECT SUM(amount) FROM OrderShares WHERE sessionId = Sessions.id
), 2) WHERE id IN (SELECT sessionId FROM OrderShares);
UPDATE SessionsGroup SET balance = (
    SELECT ROUND(SUM(sh.amount), 2) FROM OrderShares sh JOIN Sessions s ON s.id = sh.sessionId
    WHERE s.sessionGroupId = SessionsGroup.id
) WHERE id IN (SELECT s.sessionGroupId FROM OrderShares sh JOIN Sessions s ON s.id = sh.sessionId);
COMMIT;
