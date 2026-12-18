-- Лаба 5. EXPLAIN ANALYZE до и после индексов.
-- Запуск: py -m dbcheck run demo/lab5.sql --sql
-- «До»: индекс удаляется внутри BEGIN ... ROLLBACK, после ROLLBACK он на месте.
-- Если на таблице есть другой подходящий индекс, в блоке «до» удаляются они все.

-- 1. Сколько строк в таблицах (пункт 1 чек-листа)
-- expect: rows 1
SELECT (SELECT count(*) FROM shows) AS shows, (SELECT count(*) FROM tickets) AS tickets;

-- ============================================================
-- Запрос 1: афиша Камерного зала за неделю по времени
-- ============================================================

-- 2. Запрос 1 ДО индекса
-- Другой подходящий индекс (UNIQUE (id, play_id, starts_at, ends_at)) принадлежит ограничению и его не удалить,
-- поэтому внутри транзакции запрещаем индексные планы; SET LOCAL отменяется вместе с ROLLBACK.
-- expect: plan seq
BEGIN;
DROP INDEX shows_hall_starts_idx;
SET LOCAL enable_indexscan = off;
SET LOCAL enable_bitmapscan = off;
SET LOCAL enable_indexonlyscan = off;
EXPLAIN ANALYZE
SELECT id, play_id, starts_at FROM shows
WHERE hall_id = 2 AND starts_at >= '2026-03-01' AND starts_at < '2026-03-08'
ORDER BY starts_at;
ROLLBACK;

-- 3. Запрос 1 ПОСЛЕ составного индекса (hall_id, starts_at)
-- expect: plan shows_hall_starts_idx
EXPLAIN ANALYZE
SELECT id, play_id, starts_at FROM shows
WHERE hall_id = 2 AND starts_at >= '2026-03-01' AND starts_at < '2026-03-08'
ORDER BY starts_at;

-- ============================================================
-- Запрос 2: билеты одного покупателя
-- ============================================================

-- 4. Запрос 2 ДО индекса
-- expect: plan seq
BEGIN;
DROP INDEX tickets_buyer_idx;
EXPLAIN ANALYZE SELECT * FROM tickets WHERE buyer_name = 'Покупатель 123';
ROLLBACK;

-- 5. Запрос 2 ПОСЛЕ индекса (buyer_name)
-- expect: plan tickets_buyer_idx
EXPLAIN ANALYZE SELECT * FROM tickets WHERE buyer_name = 'Покупатель 123';

-- ============================================================
-- Запрос 3: проданные билеты за неделю
-- ============================================================

-- 6. Запрос 3 ДО индекса
-- expect: plan seq
BEGIN;
DROP INDEX tickets_status_sold_idx;
EXPLAIN ANALYZE
SELECT count(*), sum(price) FROM tickets
WHERE status = 'sold' AND sold_at >= '2026-03-01' AND sold_at < '2026-03-08';
ROLLBACK;

-- 7. Запрос 3 ПОСЛЕ составного индекса (status, sold_at)
-- expect: plan tickets_status_sold_idx
EXPLAIN ANALYZE
SELECT count(*), sum(price) FROM tickets
WHERE status = 'sold' AND sold_at >= '2026-03-01' AND sold_at < '2026-03-08';

-- ============================================================
-- 5: индекс есть, но база его не использует
-- ============================================================

-- 8. Низкая селективность: статус «sold» у 88 % билетов, читать почти всю таблицу по индексу дороже, чем подряд
-- expect: plan seq
EXPLAIN ANALYZE SELECT * FROM tickets WHERE status = 'sold';

-- 9. Шаблон начинается с «%»: B-дерево по такому условию искать не умеет
-- expect: plan seq
EXPLAIN ANALYZE SELECT * FROM tickets WHERE buyer_name LIKE '%ь 123';

-- ============================================================
-- Частичный и покрывающий индексы
-- ============================================================

-- 10. Ближайшие показы афиши ДО частичного индекса
-- expect: plan seq
BEGIN;
DROP INDEX shows_planned_idx;
EXPLAIN ANALYZE SELECT id, starts_at FROM shows WHERE status = 'planned' ORDER BY starts_at LIMIT 5;
ROLLBACK;

-- 11. То же ПОСЛЕ частичного индекса
-- expect: plan shows_planned_idx
EXPLAIN ANALYZE SELECT id, starts_at FROM shows WHERE status = 'planned' ORDER BY starts_at LIMIT 5;

-- 12. Покрывающий индекс: выручка показа 100 читается только из индекса, в таблицу не заходим
-- expect: plan only
EXPLAIN ANALYZE SELECT sum(price) FROM tickets WHERE show_id = 100 AND status = 'sold';

-- ============================================================
-- Полнотекстовый поиск
-- ============================================================

-- 13. Поиск подстроки через ILIKE: индекса под него нет, читается вся таблица
-- expect: plan seq
EXPLAIN ANALYZE
SELECT count(*) FROM shows
WHERE description ILIKE '%декорации%' AND description ILIKE '%музыка%';

-- 14. Тот же смысл через полнотекстовый поиск: GIN-индекс по to_tsvector('russian', ...)
-- expect: plan shows_description_fts_idx
EXPLAIN ANALYZE
SELECT count(*) FROM shows
WHERE to_tsvector('russian', coalesce(description, '')) @@ websearch_to_tsquery('russian', 'декорации музыка');

-- ============================================================
-- 6: цена индексов
-- ============================================================

-- 15. Размер таблицы shows, всех её индексов и каждого индекса отдельно
-- expect: rows >= 3
SELECT 'таблица shows' AS object, pg_size_pretty(pg_table_size('shows')) AS size
UNION ALL
SELECT 'все индексы shows', pg_size_pretty(pg_indexes_size('shows'))
UNION ALL
SELECT indexrelid::regclass::text, pg_size_pretty(pg_relation_size(indexrelid))
FROM pg_index WHERE indrelid = 'shows'::regclass;

-- 16. То же для tickets
-- expect: rows >= 3
SELECT 'таблица tickets' AS object, pg_size_pretty(pg_table_size('tickets')) AS size
UNION ALL
SELECT 'все индексы tickets', pg_size_pretty(pg_indexes_size('tickets'))
UNION ALL
SELECT indexrelid::regclass::text, pg_size_pretty(pg_relation_size(indexrelid))
FROM pg_index WHERE indrelid = 'tickets'::regclass;
