-- На тестовой базе с начальными данными, через psql от владельца.
\set ON_ERROR_STOP on
BEGIN;
DELETE FROM tickets WHERE show_id = 1;
UPDATE halls SET capacity = 23 WHERE id = (SELECT hall_id FROM shows WHERE id = 1);
SET LOCAL ROLE app_writer;
DO $$
DECLARE
    r record;
BEGIN
    FOR i IN 1..10 LOOP
        PERFORM buy_ticket(1, 2, i, ' Демо ');
    END LOOP;
    SELECT * INTO STRICT r FROM v_seat_rows WHERE show_id = 1 AND seat_row = 2;
    ASSERT r.free_count = 0 AND r.nearest_row = 1 AND r.nearest_seat = 1;
    SELECT * INTO STRICT r FROM v_seat_rows WHERE show_id = 1 AND seat_row = 3;
    ASSERT r.seat_count = 3 AND jsonb_array_length(r.seats) = 3;
    BEGIN
        PERFORM buy_ticket(1, 3, 1, '123');
        ASSERT false;
    EXCEPTION WHEN raise_exception THEN
        ASSERT SQLERRM LIKE 'Проверьте имя%';
    END;
    FOR i IN 1..10 LOOP
        PERFORM buy_ticket(1, 1, i, 'Демо');
    END LOOP;
    SELECT * INTO STRICT r FROM v_seat_rows WHERE show_id = 1 AND seat_row = 1;
    ASSERT r.nearest_row = 3 AND r.nearest_seat = 1;
    FOR i IN 1..3 LOOP
        PERFORM buy_ticket(1, 3, i, 'Демо');
    END LOOP;
    ASSERT (SELECT free_seats = 0 FROM v_show_card WHERE show_id = 1);
    ASSERT NOT EXISTS (SELECT FROM v_seat_rows WHERE show_id = 1
        AND (nearest_row IS NOT NULL OR nearest_seat IS NOT NULL OR free_count <> 0));
END $$;
ROLLBACK;
