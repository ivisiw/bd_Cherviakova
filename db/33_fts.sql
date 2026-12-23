-- Лаба. Полнотекстовый поиск по описанию показа.
-- to_tsvector('russian', ...) приводит слова к основе («декорации», «декорация» -> «декорац»).
-- GIN строит обратный словарь «слово -> список строк», поэтому поиск не читает всю таблицу.
CREATE INDEX shows_description_fts_idx ON shows
    USING gin (to_tsvector('russian', coalesce(description, '')));

ANALYZE shows;