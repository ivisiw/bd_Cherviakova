-- Для каждого показа строим карту зала один раз, включая неполный последний ряд.
CREATE OR REPLACE VIEW v_seat_rows AS
SELECT s.id AS show_id, layout.*
FROM shows s
JOIN halls h ON h.id = s.hall_id
CROSS JOIN LATERAL (
    WITH seat_map AS (
        SELECT r.seat_row,
               array_agg(n.num ORDER BY n.num) FILTER (WHERE t.id IS NULL) AS available,
               jsonb_agg(jsonb_build_object('number', n.num, 'available', t.id IS NULL)
                         ORDER BY n.num) AS seats,
               count(*) AS seat_count,
               count(*) FILTER (WHERE t.id IS NULL) AS free_count
        FROM generate_series(1, (h.capacity + 9) / 10) r(seat_row)
        CROSS JOIN LATERAL generate_series(1, least(10, h.capacity - (r.seat_row - 1) * 10)) n(num)
        LEFT JOIN tickets t ON t.show_id = s.id
            AND t.seat_row = r.seat_row AND t.seat_number = n.num
            AND t.status IN ('sold', 'reserved')
        GROUP BY r.seat_row
    )
    SELECT m.*, suggestion.nearest_row, suggestion.nearest_seat
    FROM seat_map m
    LEFT JOIN LATERAL (
        SELECT a.seat_row AS nearest_row, a.available[1] AS nearest_seat
        FROM seat_map a
        WHERE a.free_count > 0
        ORDER BY abs(a.seat_row - m.seat_row), a.seat_row
        LIMIT 1
    ) suggestion ON true
) layout
WHERE s.status = 'planned';

GRANT SELECT ON v_seat_rows TO app_writer;
NOTIFY pgrst, 'reload schema';
