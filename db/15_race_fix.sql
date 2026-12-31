-- Лаба 4. Гонки при продаже последнего места.
--
-- Проблема: проверка «есть ли место» и запись билета идут отдельными шагами.
-- Две сессии одновременно видят «свободно одно место», и обе его продают:
-- триггер tickets_check_capacity не видит незафиксированный билет соседней сессии.
--
-- Исправление: buy_ticket первым делом блокирует строку показа (SELECT ... FOR UPDATE).
-- Блокируем не tickets, а общую строку, за которую спорят обе сессии: сам показ.
-- Вторая сессия ждёт COMMIT первой; её следующий запрос (free_seats) уже видит проданное место.
-- Показы блокируются независимо: продажи на разные показы друг друга не ждут.
CREATE OR REPLACE FUNCTION buy_ticket(p_show integer, p_row integer, p_seat integer, p_buyer text)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    c_seats_per_row CONSTANT integer := 10;
    v_status text;
    v_price  numeric(10,2);
    v_capacity integer;
    v_id     integer;
BEGIN
    -- очередь на показ: вторая транзакция ждёт здесь
    SELECT s.status, s.base_price, h.capacity INTO v_status, v_price, v_capacity
    FROM shows s JOIN halls h ON h.id = s.hall_id
    WHERE s.id = p_show
    FOR UPDATE OF s;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Показ % не найден', p_show;
    END IF;
    IF v_status <> 'planned' THEN
        RAISE EXCEPTION 'Билеты на показ % не продаются (статус: %)', p_show, v_status;
    END IF;

    -- считаем после блокировки: видны уже зафиксированные билеты
    IF free_seats(p_show) <= 0 THEN
        RAISE EXCEPTION 'На показ % нет мест', p_show;
    END IF;

    -- Учебные данные нумеруют места рядами по десять.
    IF p_row IS NULL OR p_row < 1 OR p_seat IS NULL
       OR p_seat NOT BETWEEN 1 AND c_seats_per_row
       OR (p_row::bigint - 1) * c_seats_per_row + p_seat > v_capacity THEN
        RAISE EXCEPTION 'Место (ряд %, номер %) вне зала на показ %',
            p_row, p_seat, p_show;
    END IF;

    p_buyer := btrim(p_buyer);
    IF p_buyer IS NULL OR char_length(p_buyer) NOT BETWEEN 1 AND 100
       OR p_buyer COLLATE "C" !~ '^[A-Za-zА-Яа-яЁё]+([ ''’-][A-Za-zА-Яа-яЁё]+)*$' THEN
        RAISE EXCEPTION 'Проверьте имя покупателя. До 100 символов, русские и английские буквы, одиночные пробелы, дефисы и апострофы между частями имени.';
    END IF;

    INSERT INTO tickets (show_id, seat_row, seat_number, price, buyer_name, status, sold_at)
    VALUES (p_show, p_row, p_seat, v_price, p_buyer, 'sold', now())
    ON CONFLICT (show_id, seat_row, seat_number) DO UPDATE
        SET price      = EXCLUDED.price,
            buyer_name = EXCLUDED.buyer_name,
            status     = 'sold',
            sold_at    = now()
        WHERE tickets.status = 'returned'
    RETURNING id INTO v_id;

    IF v_id IS NULL THEN
        RAISE EXCEPTION 'Место (ряд %, номер %) на показ % уже занято', p_row, p_seat, p_show;
    END IF;

    RETURN v_id;
END $$;
