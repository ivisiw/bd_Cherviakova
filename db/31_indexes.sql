-- Лаба 5, пункты 3 и 4. Индексы под три медленных запроса и внешние ключи.
-- Создаются ПОСЛЕ загрузки данных.

-- Индекс на внешних ключах таблиц от 1000 строк.
--   tickets.show_id: уже есть индекс UNIQUE (show_id, seat_row, seat_number), он начинается с show_id;
--   shows.hall_id:   первая колонка составного индекса shows_hall_starts_idx;
--   shows.play_id:   индекса не было, создаём. Без него JOIN и удаление спектакля читали бы всю таблицу показов.
CREATE INDEX shows_play_idx ON shows (play_id);

-- Запрос 1: афиша зала за неделю, по времени.
-- Составной индекс: сначала колонка с «=» (hall_id), затем колонка диапазона и сортировки (starts_at).
CREATE INDEX shows_hall_starts_idx ON shows (hall_id, starts_at);

-- Запрос 2: билеты одного покупателя.
CREATE INDEX tickets_buyer_idx ON tickets (buyer_name);

-- Запрос 3: проданные билеты за период. Составной индекс: статус, затем дата.
CREATE INDEX tickets_status_sold_idx ON tickets (status, sold_at);

VACUUM (ANALYZE) shows;
VACUUM (ANALYZE) tickets;