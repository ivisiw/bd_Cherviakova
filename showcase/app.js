const filters = document.querySelector("#show-filters");
const search = document.querySelector("#show-search");
const hallFilter = document.querySelector("#hall-filter");
const showList = document.querySelector("#show-list");
const showRows = document.querySelector("#show-rows");
const rowTemplate = document.querySelector("#show-row-template");
const showCount = document.querySelector("#show-count");
const message = document.querySelector("#show-message");
const retry = document.querySelector("#retry-shows");
const selectedTitle = document.querySelector("#selected-title");
const selectedDetails = document.querySelector("#selected-details");
const selectedPrice = document.querySelector("#selected-price");
const cardPrice = document.querySelector("#show-card-price");
const hallCapacity = document.querySelector("#hall-capacity");
const reportMessage = document.querySelector("#report-message");
const reportData = document.querySelector("#report-data");
const meter = document.querySelector("#occupancy-bar");
const takenSeats = document.querySelector("#taken-seats");
const freeSeats = document.querySelector("#free-seats");
const accessButton = document.querySelector("#cashier-access");
const accessLabel = document.querySelector("#cashier-access-label");
const accessDialog = document.querySelector("#cashier-dialog");
const authForm = document.querySelector("#cashier-auth-form");
const authPassword = document.querySelector("#cashier-password");
const authError = document.querySelector("#cashier-auth-error");
const authSubmit = document.querySelector("#cashier-submit");
const saleForm = document.querySelector("#sale-form");
const saleTitle = document.querySelector("#sale-title");
const saleFields = document.querySelector("#sale-fields");
const saleMessage = document.querySelector("#sale-message");
const rowInput = saleForm.elements.p_row;
const seatInput = saleForm.elements.p_seat;
const seatLimits = document.querySelector("#seat-limits");
const seatMap = document.querySelector("#seat-map");
const findSeat = document.querySelector("#find-seat");
const sellButton = saleForm.querySelector(".sell-button");
let seatRequest;
let seatRows = [];

const dates = new Intl.DateTimeFormat("ru-RU", {
    day: "numeric", month: "long", timeZone: "Europe/Moscow",
});
const times = new Intl.DateTimeFormat("ru-RU", {
    hour: "2-digit", minute: "2-digit", timeZone: "Europe/Moscow",
});
const numbers = new Intl.NumberFormat("ru-RU");
const prices = new Intl.NumberFormat("ru-RU", {
    style: "currency", currency: "RUB", minimumFractionDigits: 0, maximumFractionDigits: 2,
});
const plural = new Intl.PluralRules("ru-RU");
const showLabels = { one: "показ", few: "показа", many: "показов", other: "показа" };
const showColumns = "show_id,title,hall,starts_at,base_price,capacity,taken,free_seats";

let shows = [];
let selectedId;
let authRequest;
let loadRequest;
let searchTimer;
let cashierMode = false;
let salePending = false;

async function fetchShows(title, signal) {
    const pageSize = 100;
    const params = new URLSearchParams({
        select: showColumns,
        status: "eq.planned",
        order: "starts_at.asc,show_id.asc",
        limit: pageSize,
    });
    if (title) {
        const fragment = title.replace(/[.*+?^$(){}|[\]\\]/g, "\\$&");
        params.set("or", "(title.imatch." + JSON.stringify(fragment)
            + ",title_lexemes.plfts(russian)." + JSON.stringify(title) + ")");
    }
    const result = [];

    // PostgREST caps each response at 100 rows.
    while (true) {
        params.set("offset", result.length);
        const response = await fetch(`/api/v_show_card?${params}`, { signal });
        if (!response.ok) {
            throw new Error(`Афиша: HTTP ${response.status}`);
        }
        const page = await response.json();
        result.push(...page);
        if (page.length < pageSize) {
            return result;
        }
    }
}

async function refreshShow(showId) {
    const params = new URLSearchParams({ select: showColumns, show_id: `eq.${showId}` });
    const response = await fetch(`/api/v_show_card?${params}`, { cache: "no-store" });
    if (!response.ok) throw new Error(`Карточка показа: HTTP ${response.status}`);
    const [updated] = await response.json();
    if (!updated) throw new Error("Показ больше не доступен в афише");
    shows = shows.map(show => show.show_id === showId ? updated : show);
    renderShows();
}

function showDetails(show) {
    if (selectedId !== show?.show_id) {
        saleForm.reset();
        saleMessage.hidden = true;
    }
    selectedId = show?.show_id;
    saleFields.disabled = salePending || Boolean(loadRequest) || !show;
    seatLimits.hidden = !show;
    for (const row of showRows.rows) {
        const selected = row.dataset.showId === String(selectedId);
        row.classList.toggle("current-show", selected);
        row.querySelector(".show-choice").setAttribute("aria-pressed", selected);
    }

    selectedTitle.textContent = show?.title ?? "Выберите показ";
    selectedDetails.textContent = "";
    selectedPrice.textContent = "";
    cardPrice.textContent = "";
    hallCapacity.textContent = "";
    reportData.hidden = !show;
    reportMessage.hidden = Boolean(show);
    loadSeatRows();
    if (!show) return;

    const starts = new Date(show.starts_at);
    selectedDetails.textContent = `${show.hall} · ${dates.format(starts)}, ${times.format(starts)}`;
    selectedPrice.textContent = prices.format(show.base_price);
    cardPrice.textContent = selectedPrice.textContent;
    hallCapacity.textContent = `${numbers.format(show.capacity)} мест`;
    takenSeats.textContent = numbers.format(show.taken);
    freeSeats.textContent = numbers.format(show.free_seats);
    meter.max = show.capacity;
    meter.value = show.taken;
    meter.setAttribute("aria-label", `Занято ${show.taken} из ${show.capacity}`);
}

async function loadSeatRows() {
    seatRequest?.abort();
    seatRows = [];
    seatMap.replaceChildren();
    seatInput.value = "";
    sellButton.disabled = findSeat.disabled = rowInput.disabled = true;
    if (!cashierMode || selectedId === undefined) return;
    const request = new AbortController();
    seatRequest = request;
    seatLimits.textContent = "Загружаем места…";
    try {
        const response = await fetch(`/api/v_seat_rows?show_id=eq.${selectedId}&order=seat_row.asc`, {
            signal: request.signal, cache: "no-store",
        });
        if (request.signal.aborted) return;
        if (response.status === 401) return setCashierMode(false);
        if (!response.ok) throw new Error();
        const rows = await response.json();
        if (request.signal.aborted) return;
        if (!rows.length) throw new Error();
        seatRows = rows;
        rowInput.min = rows[0].seat_row;
        rowInput.max = rows.at(-1).seat_row;
        rowInput.value ||= rowInput.min;
        rowInput.disabled = false;
        renderSeats();
    } catch {
        if (!request.signal.aborted) seatLimits.textContent = "Места не загрузились. Выберите показ ещё раз.";
    }
}

function renderSeats() {
    seatMap.replaceChildren();
    seatInput.value = "";
    sellButton.disabled = true;
    const current = seatRows.find(row => row.seat_row === rowInput.valueAsNumber);
    findSeat.disabled = current?.nearest_row == null;
    if (!current) {
        seatLimits.textContent = `Введите ряд от ${rowInput.min} до ${rowInput.max}`;
        return;
    }
    seatLimits.textContent = findSeat.disabled ? "Нет свободных мест" :
        current.free_count ? `Свободно в ряду: ${current.free_count} из ${current.seat_count}. Выберите место` : "В этом ряду все места заняты";
    for (const { number, available } of current.seats) {
        const button = document.createElement("button");
        button.type = "button";
        button.textContent = number;
        button.dataset.seat = number;
        button.disabled = !available;
        button.setAttribute("aria-label", `Место ${number}, ${button.disabled ? "занято" : "свободно"}`);
        button.setAttribute("aria-pressed", "false");
        button.addEventListener("click", () => {
            seatMap.querySelector('[aria-pressed=true]')?.setAttribute("aria-pressed", "false");
            button.setAttribute("aria-pressed", "true");
            seatInput.value = number;
            sellButton.disabled = false;
            seatLimits.textContent = `Выбрано: ряд ${current.seat_row}, место ${number}`;
        });
        seatMap.append(button);
    }
}

function renderShows() {
    const visible = shows.filter(show => !hallFilter.value || show.hall === hallFilter.value);

    showRows.replaceChildren();
    for (const show of visible) {
        const row = rowTemplate.content.firstElementChild.cloneNode(true);
        const starts = new Date(show.starts_at);
        row.dataset.showId = show.show_id;
        const choice = row.querySelector(".show-choice");
        choice.disabled = salePending;
        choice.textContent = show.title;
        choice.setAttribute("aria-label", `${show.title}, ${dates.format(starts)}, ${times.format(starts)}, ${show.hall}`);
        row.querySelector(".show-hall").textContent = show.hall;
        row.querySelector("time").dateTime = show.starts_at;
        row.querySelector(".show-date").textContent = dates.format(starts);
        row.querySelector(".show-time").textContent = times.format(starts);
        row.querySelector(".availability").textContent = `${numbers.format(show.free_seats)} свободно`;
        row.querySelector(".show-price").textContent = prices.format(show.base_price);
        showRows.append(row);
    }

    showCount.textContent = `${numbers.format(visible.length)} ${showLabels[plural.select(visible.length)]}`;
    showList.hidden = visible.length === 0;
    message.hidden = visible.length > 0;
    message.textContent = search.value.trim() || hallFilter.value
        ? "По этим фильтрам показов нет."
        : "В афише пока нет плановых показов.";
    showDetails(visible.find(show => show.show_id === selectedId) ?? visible[0]);
}

function loadShows(delay = 0) {
    clearTimeout(searchTimer);
    loadRequest?.abort();
    const request = new AbortController();
    loadRequest = request;
    const title = search.value.trim();
    retry.hidden = true;
    message.hidden = false;
    message.textContent = "Загружаем афишу…";
    saleFields.disabled = true;
    if (delay) {
        searchTimer = setTimeout(() => loadProgram(title, request), delay);
    } else {
        loadProgram(title, request);
    }
}

async function loadProgram(title, request) {
    try {
        const result = await fetchShows(title, request.signal);
        if (loadRequest !== request) return;
        loadRequest = undefined;
        shows = result;
        if (!title && hallFilter.options.length === 1) {
            const halls = [...new Set(shows.map(show => show.hall))].sort((a, b) => a.localeCompare(b, "ru"));
            for (const hall of halls) hallFilter.add(new Option(hall, hall));
        }
        filters.disabled = false;
        renderShows();
    } catch (error) {
        if (loadRequest !== request) return;
        loadRequest = undefined;
        console.error(error);
        shows = [];
        renderShows();
        message.textContent = "Не удалось загрузить афишу.";
        retry.hidden = false;
    }
}

function setCashierMode(enabled = false) {
    cashierMode = enabled;
    saleForm.hidden = !enabled;
    loadSeatRows();
    cardPrice.hidden = enabled;
    saleTitle.textContent = enabled ? "Продажа билета" : "Карточка показа";
    accessLabel.textContent = enabled ? "Выйти из кассы" : "Доступ кассира";
    accessButton.classList.toggle("cashier-active", enabled);
    if (!enabled) {
        saleForm.reset();
        saleMessage.hidden = true;
    }
}

accessButton.addEventListener("click", async () => {
    if (!cashierMode) {
        accessDialog.showModal();
        return;
    }
    accessButton.disabled = true;
    try {
        const response = await fetch("/api/cashier/logout", { method: "POST" });
        if (!response.ok) throw new Error("Logout failed");
        setCashierMode();
    } catch {
        updateSaleMessage("error", "Не удалось выйти из кассы. Повторите попытку.");
    } finally {
        accessButton.disabled = false;
    }
});

document.querySelector("#cashier-cancel").addEventListener("click", () => accessDialog.close());

accessDialog.addEventListener("close", () => {
    authRequest?.abort();
    authForm.reset();
    authError.hidden = true;
});

authForm.addEventListener("submit", async event => {
    event.preventDefault();
    authError.hidden = true;
    authSubmit.disabled = true;
    const request = new AbortController();
    authRequest = request;
    try {
        const response = await fetch("/api/cashier/login", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ password: authPassword.value }),
            signal: request.signal,
        });
        if (!accessDialog.open || request.signal.aborted) return;
        if (response.status === 204) {
            setCashierMode(true);
            accessDialog.close();
            return;
        }
        const messages = {
            401: "Неверный пароль кассира.",
            429: "Слишком много попыток. Подождите и попробуйте снова.",
        };
        authError.textContent = messages[response.status] ?? "Доступ кассира сейчас недоступен.";
        authError.hidden = false;
    } catch {
        if (!accessDialog.open || request.signal.aborted) return;
        authError.textContent = "Не удалось проверить доступ кассира.";
        authError.hidden = false;
    } finally {
        authRequest = undefined;
        authSubmit.disabled = false;
    }
});

function updateSaleMessage(state, text) {
    saleMessage.dataset.state = state;
    saleMessage.textContent = text;
    saleMessage.hidden = false;
}

function setSalePending(pending) {
    salePending = pending;
    saleFields.disabled = pending || selectedId === undefined;
    accessButton.disabled = pending;
    filters.disabled = pending || shows.length === 0;
    for (const choice of showRows.querySelectorAll(".show-choice")) {
        choice.disabled = pending;
    }
}

saleForm.addEventListener("submit", async event => {
    event.preventDefault();
    if (!cashierMode || salePending || loadRequest || selectedId === undefined) return;

    if (!seatInput.value || !saleForm.reportValidity()) return;

    const showId = selectedId;
    const fields = new FormData(saleForm);
    const purchase = {
        p_show: showId,
        p_row: Number(fields.get("p_row")),
        p_seat: Number(fields.get("p_seat")),
        p_buyer: fields.get("p_buyer"),
    };

    setSalePending(true);
    updateSaleMessage("pending", "Оформляем билет…");

    try {
        const response = await fetch("/api/rpc/buy_ticket", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(purchase),
        });
        if (response.status === 401) {
            setCashierMode();
            accessDialog.showModal();
            authError.textContent = "Доступ кассира нужно подтвердить снова.";
            authError.hidden = false;
            return;
        }

        const result = await response.json().catch(() => null);
        if (!response.ok) {
            if (response.status >= 500) throw new Error(`Продажа: HTTP ${response.status}`);
            updateSaleMessage("error", result?.code === "P0001" ? result.message : "База отклонила продажу.");
            await refreshShow(showId).catch(() => loadSeatRows());
            return;
        }
        if (!Number.isInteger(result)) throw new Error("Не получен номер билета");

        const confirmation = `Билет №${result} продан. Ряд ${purchase.p_row}, место ${purchase.p_seat}.`;
        saleForm.reset();
        rowInput.value = purchase.p_row;
        sellButton.disabled = true;
        try {
            await refreshShow(showId);
            updateSaleMessage("success", confirmation);
        } catch {
            loadSeatRows();
            updateSaleMessage("warning", `${confirmation} Не удалось обновить занятость. Перезагрузите страницу для проверки.`);
        }
    } catch {
        updateSaleMessage("warning", "Не удалось подтвердить результат продажи. Проверьте занятость перед повторной попыткой.");
    } finally {
        setSalePending(false);
    }
});

showRows.addEventListener("click", event => {
    if (salePending) return;
    const row = event.target.closest("tr");
    if (!row) return;
    const show = shows.find(item => String(item.show_id) === row.dataset.showId);
    if (!show) return;

    showDetails(show);
    if (window.matchMedia("(max-width: 790px)").matches) selectedTitle.focus();
});
search.addEventListener("input", () => loadShows(search.value.trim() ? 300 : 0));
hallFilter.addEventListener("change", renderShows);
rowInput.addEventListener("input", renderSeats);
findSeat.addEventListener("click", () => {
    const current = seatRows.find(row => row.seat_row === rowInput.valueAsNumber);
    rowInput.value = current.nearest_row;
    renderSeats();
    seatMap.querySelector(`[data-seat="${current.nearest_seat}"]`).click();
});
retry.addEventListener("click", () => loadShows());
loadShows();

fetch("/api/cashier/access", { cache: "no-store" })
    .then(response => {
        if (response.status === 204 && !accessDialog.open) setCashierMode(true);
    })
    .catch(() => {});
