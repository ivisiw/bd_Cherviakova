-- Лаба 5, пункт 1. Большие данные: 100 000 показов и 320 000 билетов.

-- одинаковые «случайные» данные при каждом пересоздании базы
SELECT setseed(0.5);

-- Триггеры отключаем. UNIQUE, CHECK и EXCLUDE продолжают работать.
SET session_replication_role = replica;

-- Колонка для ★★ (полнотекстовый поиск): краткое описание показа. У 14 исходных показов она пустая (NULL).
ALTER TABLE shows ADD COLUMN IF NOT EXISTS description text;

-- 1) Показы: в каждом зале слоты по 4 часа подряд с 2011-01-01. Все в прошлом, статус done.
WITH vocab AS (
    SELECT
        ARRAY['Классическая постановка', 'Современная трактовка', 'Камерная версия', 'Масштабная постановка',
              'Лёгкая комедия', 'Тёплая семейная история', 'Строгая драма', 'Яркий дебют режиссёра',
              'Долгожданная премьера', 'Вечер для всей семьи', 'Спектакль-эксперимент', 'Проверенный временем хит'] AS openers,
        ARRAY['впечатляют декорации', 'поражают костюмы', 'выразительный свет', 'живой оркестр', 'сильные монологи',
              'остроумные диалоги', 'неожиданный финал', 'длинный антракт', 'уютный буфет', 'красивый хор',
              'эффектные танцы', 'динамичный первый акт', 'затянутый второй акт', 'тонкий юмор', 'острая сатира',
              'трогательная любовь', 'мощный конфликт', 'яркие характеры', 'живые эмоции', 'смелые находки',
              'тихие паузы', 'быстрый темп', 'точные детали', 'богатая музыка', 'лаконичная сцена'] AS middles,
        ARRAY['зал аплодирует стоя', 'артисты играют на одном дыхании', 'стоит увидеть дважды', 'публика смеётся и плачет',
              'режиссёр попал в точку', 'музыка запоминается надолго', 'зрители расходятся с улыбкой',
              'вечер получился тёплым', 'после финала долгие овации', 'хочется прийти ещё раз',
              'билеты стоит взять заранее', 'отлично подходит для подростков'] AS closers
), slots AS (
    SELECT g,
           1 + g % 3 AS hall_id,
           timestamptz '2011-01-01 10:00+03' + (g / 3) * interval '4 hours' AS starts_at
    FROM generate_series(0, 99999) AS g
), pick AS (
    SELECT s.*,
           (ARRAY(SELECT DISTINCT play_id FROM shows ORDER BY play_id))
            [1 + floor(random() * (SELECT count(DISTINCT play_id) FROM shows))::int] AS play_id,
           round((500 + random() * 2000)::numeric, 2)   AS price,
           v.openers[1 + floor(random() * array_length(v.openers, 1))::int] || ': '
        || v.middles[1 + floor(random() * array_length(v.middles, 1))::int] || ', '
        || v.closers[1 + floor(random() * array_length(v.closers, 1))::int] || '.' AS description
    FROM slots s
    CROSS JOIN vocab v
)
INSERT INTO shows (play_id, hall_id, starts_at, ends_at, base_price, status, description)
SELECT pk.play_id, pk.hall_id, pk.starts_at,
       pk.starts_at + p.duration_min * interval '1 minute',
       pk.price, 'done', pk.description
FROM pick pk
JOIN plays p ON p.id = pk.play_id
ORDER BY pk.starts_at, pk.hall_id;

-- 2) Билеты: на каждый 25-й сгенерированный показ по 80 мест = 4000 показов * 80 = 320 000 билетов.
--    80 мест не превышают вместимость ни одного зала.
--    Покупателей 5000 разных: поиск по имени избирательный.
INSERT INTO tickets (show_id, seat_row, seat_number, price, buyer_name, status, sold_at)
SELECT s.id,
       (n - 1) / 10 + 1,
       (n - 1) % 10 + 1,
       round(s.base_price * CASE WHEN n <= 20 THEN 1.5 WHEN n <= 50 THEN 1.0 ELSE 0.7 END, 2),
       'Покупатель ' || (1 + floor(random() * 5000)::int),
       CASE WHEN n % 17 = 0 THEN 'returned'
            WHEN n % 9  = 0 THEN 'reserved'
            ELSE 'sold' END,
       s.starts_at - (1 + floor(random() * 30)::int) * interval '1 day'
                   - floor(random() * 600)::int * interval '1 minute'
FROM shows s
CROSS JOIN generate_series(1, 80) AS n
WHERE s.status = 'done' AND s.id % 25 = 0;

RESET session_replication_role;

REFRESH MATERIALIZED VIEW mv_monthly_revenue;

VACUUM (ANALYZE) shows;
VACUUM (ANALYZE) tickets;