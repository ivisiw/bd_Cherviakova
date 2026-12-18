-- Лаба 5. Частичный и покрывающий индексы.

-- Частичный: в индекс попадают только показы со статусом planned, поэтому он крошечный
-- и обновляется только при вставке и смене статуса planned.
CREATE INDEX shows_planned_idx ON shows (starts_at) WHERE status = 'planned';

-- Покрывающий: price и status лежат прямо в листьях индекса, поэтому выручка показа читается без обращения к таблице
-- Работает после VACUUM: он заполняет карту видимости.
CREATE INDEX tickets_show_price_idx ON tickets (show_id) INCLUDE (price, status);

VACUUM (ANALYZE) shows;
VACUUM (ANALYZE) tickets;