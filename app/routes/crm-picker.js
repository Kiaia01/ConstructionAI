"use strict";

for (const panel of document.querySelectorAll("[data-inline-picker]")) {
    const lookup = panel.querySelector("[data-picker-search]");
    const search = lookup.elements.lookup;
    const form = panel.querySelector(".picker-results");
    const list = panel.querySelector("[data-picker-options]");
    const count = panel.querySelector("[data-picker-count]");
    const tray = panel.querySelector("[data-picker-selected]");
    const hidden = panel.querySelector("[data-picker-hidden]");
    const save = form.querySelector("button[type=submit], button[name=association]");
    const selected = new Map();
    let timer;
    let request;

    function syncSelection() {
        const visible = new Set();
        for (const choice of list.querySelectorAll("input[name=related]")) {
            choice.checked = selected.has(choice.value);
            visible.add(choice.value);
        }
        hidden.replaceChildren();
        tray.replaceChildren();
        for (const [id, name] of selected) {
            if (!visible.has(id)) {
                const input = document.createElement("input");
                input.type = "hidden";
                input.name = "related";
                input.value = id;
                hidden.append(input);
            }
            const button = document.createElement("button");
            button.type = "button";
            button.className = "selection-chip";
            button.textContent = name + " ×";
            button.setAttribute("aria-label", "Deselect " + name);
            button.addEventListener("click", () => {
                selected.delete(id);
                syncSelection();
                search.focus();
            });
            tray.append(button);
        }
        tray.hidden = selected.size === 0;
        save.disabled = selected.size === 0;
    }

    function captureChoice(event) {
        const choice = event.target;
        if (choice.name !== "related") return;
        if (choice.type === "radio") selected.clear();
        if (choice.checked && selected.size >= 50) {
            choice.checked = false;
            count.textContent = "Save the current selection before adding more than 50 records.";
            return;
        }
        if (choice.checked) {
            selected.set(choice.value, choice.dataset.name);
        } else {
            selected.delete(choice.value);
        }
        syncSelection();
    }

    async function searchRecords() {
        request?.abort();
        const controller = new AbortController();
        request = controller;
        const url = new URL(lookup.action);
        url.search = new URLSearchParams(new FormData(lookup)).toString();
        list.setAttribute("aria-busy", "true");
        try {
            const response = await fetch(url, {signal: controller.signal});
            if (!response.ok) throw new Error("Search failed");
            const next = new DOMParser().parseFromString(await response.text(), "text/html");
            const nextPanel = next.getElementById(panel.id);
            if (!nextPanel) throw new Error("Picker unavailable");
            const nextList = nextPanel.querySelector("[data-picker-options]");
            list.replaceChildren(...nextList.children);
            list.scrollTop = 0;
            count.textContent = nextPanel.querySelector("[data-picker-count]").textContent;
            syncSelection();
        } catch (error) {
            if (error.name !== "AbortError") count.textContent = "Search is unavailable. Try again or reload the page.";
        } finally {
            if (request === controller) list.removeAttribute("aria-busy");
        }
    }

    list.addEventListener("change", captureChoice);
    lookup.addEventListener("submit", (event) => {
        event.preventDefault();
        clearTimeout(timer);
        searchRecords();
    });
    search.addEventListener("input", () => {
        clearTimeout(timer);
        timer = setTimeout(searchRecords, 220);
    });
    syncSelection();
}
