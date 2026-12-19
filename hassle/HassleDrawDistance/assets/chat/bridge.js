(function () {
    window.hassleDrawDistanceChat = {
        accepts: function (line) {
            return /^\/(fd|dist|sky|colormod|hudedit)(\s|$)/i.test(line.trim());
        },
        submit: function (line) {
            if (/^\/hudedit(?:\s|$)/i.test(line.trim())) {
                if (typeof window.hassleHudOpenEditor === "function") window.hassleHudOpenEditor();
                return;
            }
            console.error("[HDDCMD] " + line.trim());
        }
    };

    var style = document.createElement("style");
    style.textContent = ".hud-aim__arrow { visibility: hidden !important; }";
    (document.head || document.documentElement).appendChild(style);
    console.error("[HDDREADY]");
}());

/* The panel is an image layer over the game's live HUD. Values and weapon state
   remain owned by Gameface, while the loader only changes the presentation. */
(function () {
    "use strict";

    var css = document.createElement("style");
    css.textContent = [
        ".hassle-hud-custom{color:var(--hassle-text)!important;font-family:var(--hassle-font)!important;font-variant-numeric:tabular-nums;overflow:visible!important}",
        ".hassle-hud-custom *{font-variant-numeric:tabular-nums}",
        ".hassle-hud-panel-image{position:absolute;display:block;z-index:0;pointer-events:none;max-width:none;max-height:none;object-fit:fill}",
        ".hassle-hud-logo{position:absolute;display:block;z-index:3;pointer-events:none;max-width:none;max-height:none;object-fit:contain}",
        ".hassle-hud-native-weapon-hidden{display:none!important;visibility:hidden!important}",
        ".hassle-hud-editor{position:fixed;inset:0;z-index:2147483647;background:#05070acc;color:#eef6ff;font:14px Arial,sans-serif;pointer-events:auto}",
        ".hassle-hud-editor[hidden]{display:none!important}",
        ".hassle-hud-panel{position:absolute;right:24px;top:24px;width:400px;max-height:calc(100vh - 48px);overflow:auto;padding:16px;background:#151b24f2;border:1px solid #55b9ff99;border-radius:10px;box-shadow:0 14px 60px #000b}",
        ".hassle-hud-panel header{display:flex;justify-content:space-between;align-items:center;font-size:17px;margin-bottom:12px}",
        ".hassle-hud-panel button{margin:3px;padding:7px 9px;border:1px solid #496174;background:#202c39;color:#eef6ff;border-radius:5px;cursor:pointer}",
        ".hassle-hud-panel button:hover{border-color:#55b9ff}",
        ".hassle-hud-fields{display:grid;grid-template-columns:1fr 1fr;gap:8px;margin:10px 0}",
        ".hassle-hud-fields label{display:flex;flex-direction:column;gap:3px;color:#b9c9d8}",
        ".hassle-hud-fields input{max-width:160px}",
        ".hassle-file{display:inline-block;padding:5px 8px;margin:3px 0;border:1px dashed #557084;color:#b9c9d8;cursor:pointer}",
        ".hassle-file input{display:none}",
        ".hassle-hud-actions{display:flex;flex-wrap:wrap;gap:3px}",
        ".hassle-hud-current{color:#9db0c0}",
        ".hassle-hud-current strong{color:#55b9ff}",
        ".hassle-hud-preview{position:relative;width:400px;height:240px;margin:8px 0;border:1px solid #496174;background:#0b1016;overflow:hidden;cursor:move}",
        ".hassle-hud-preview img[data-preview-panel]{position:absolute;left:0;top:0;width:400px;height:180px;pointer-events:none}",
        ".hassle-hud-preview img[data-preview-logo]{position:absolute;left:0;top:188px;width:100px;pointer-events:none}",
        ".hassle-hud-preview [data-preview-metric]{position:absolute;z-index:2;min-width:54px;padding:2px 4px;color:#eef6ff;background:#0d1720aa;pointer-events:auto;cursor:move}",
        ".hassle-hud-preview-actions{display:flex;flex-wrap:wrap;gap:4px}",
        ".hassle-hud-preview-actions button{font-size:12px}",
        ".hassle-hud-hint{margin:5px 0;color:#9db0c0;font-size:12px}",
        ".hassle-hud-weapon-table{max-height:180px;overflow:auto;margin:8px 0;border:1px solid #334653;background:#0b1016}",
        ".hassle-hud-weapon-row{display:grid;grid-template-columns:38px 1fr 72px;gap:6px;padding:3px 6px;border-bottom:1px solid #1d2a34;font-size:12px}",
        ".hassle-hud-weapon-row b{color:#55b9ff;font-weight:normal}",
        ".hassle-hud-weapon-row .missing{color:#9db0c0}"
    ].join("");
    (document.head || document.documentElement).appendChild(css);

    var theme = document.createElement("link");
    theme.rel = "stylesheet";
    theme.href = "./hud/graphite.css";
    (document.head || document.documentElement).appendChild(theme);

    var KEY = "hassle.hud.settings.v2";
    var defaults = {
        enabled: true,
        panelX: 0,
        panelY: 0,
        panelScale: 1,
        logo: "",
        logoX: 0,
        logoY: 188,
        logoScale: 1,
        logoOpacity: 1,
        accent: "#55b9ff",
        text: "#eef6ff",
        font: "Inter, Arial, sans-serif",
        metrics: {},
        panels: {},
        folderLoaded: false,
        weaponMap: {}
    };
    var WEAPON_MAP = {
        "0": "0", "3": "3", "6": "6", "22": "22", "23": "23", "24": "24",
        "26": "26", "27": "27", "29": "29", "30": "30", "31": "31", "34": "34", "46": "46"
    };
    var WEAPON_NAMES = {
        0: "Пустые руки", 1: "Кастет", 2: "Клюшка для гольфа", 3: "Дубинка", 4: "Нож", 5: "Бита",
        6: "Лопата", 7: "Кий", 8: "Катана", 9: "Бензопила", 10: "Фаллоимитатор 1", 11: "Фаллоимитатор 2",
        12: "Вибратор 1", 13: "Вибратор 2", 14: "Цветы", 15: "Трость", 16: "Граната", 17: "Слезоточивый газ",
        18: "Коктейль Молотова", 19: "Ракета автомобиля", 20: "Сигнальная ракета Hydra", 21: "Джетпак",
        22: "9mm", 23: "Silenced 9mm", 24: "Desert Eagle", 25: "Дробовик", 26: "Обрез", 27: "Combat Shotgun",
        28: "Micro SMG", 29: "MP5", 30: "AK-47", 31: "M4", 32: "Tec-9", 33: "Винтовка", 34: "Снайперская винтовка",
        35: "Ракетница", 36: "Heat-Seeking RPG", 37: "Огнемёт", 38: "Minigun", 39: "Satchel Charge",
        40: "Detonator", 41: "Баллончик", 42: "Огнетушитель", 43: "Камера", 44: "Ночное видение",
        45: "Тепловизор", 46: "Парашют"
    };
    var BUNDLED_PANELS = {};
    Object.keys(WEAPON_MAP).forEach(function (id) {
        BUNDLED_PANELS[id] = "./hud/panels/" + WEAPON_MAP[id] + ".png";
    });
    var metricSelectors = [
        "[class*=money]", "[class*=balance]", "[class*=health]", "[class*=armor]",
        "[class*=ammo]", "[class*=weapon]", "[data-health]", "[data-armor]", "[data-ammo]"
    ];
    var editor, previewId = "0", lastHud, currentId = "", applying = false, applyTimer;

    function cloneDefaults() {
        return {
            enabled: defaults.enabled,
            panelX: defaults.panelX,
            panelY: defaults.panelY,
            panelScale: defaults.panelScale,
            logo: defaults.logo,
            logoX: defaults.logoX,
            logoY: defaults.logoY,
            logoScale: defaults.logoScale,
            logoOpacity: defaults.logoOpacity,
            accent: defaults.accent,
            text: defaults.text,
            font: defaults.font,
            metrics: {},
            panels: {},
            folderLoaded: defaults.folderLoaded,
            weaponMap: {}
        };
    }

    function mergeState(value) {
        var result = cloneDefaults();
        if (!value || typeof value !== "object") return result;
        Object.keys(result).forEach(function (key) {
            if (value[key] !== undefined) result[key] = value[key];
        });
        result.metrics = value.metrics && typeof value.metrics === "object" ? value.metrics : {};
        result.panels = value.panels && typeof value.panels === "object" ? value.panels : {};
        result.weaponMap = value.weaponMap && typeof value.weaponMap === "object" ? value.weaponMap : {};
        if (value.base && !result.panels["0"]) result.panels["0"] = value.base;
        if (value.weapons && typeof value.weapons === "object") {
            Object.keys(value.weapons).forEach(function (id) {
                if (typeof value.weapons[id] === "string") result.panels[id] = value.weapons[id];
            });
        }
        return result;
    }

    function loadState() {
        try {
            var saved = localStorage.getItem(KEY) || localStorage.getItem("hassle.hud.settings.v1") || "{}";
            return mergeState(JSON.parse(saved));
        }
        catch (e) { return cloneDefaults(); }
    }

    var state = loadState();

    function save() {
        try { localStorage.setItem(KEY, JSON.stringify(state)); }
        catch (e) { console.error("[HDDHUD] settings could not be saved"); }
        apply();
        renderPreview();
    }

    function number(value, fallback, minimum, maximum) {
        var parsed = Number(value);
        if (!isFinite(parsed)) parsed = fallback;
        if (minimum !== undefined) parsed = Math.max(minimum, parsed);
        if (maximum !== undefined) parsed = Math.min(maximum, parsed);
        return parsed;
    }

    function parentWith(node, className) {
        while (node && node !== document) {
            if (node.classList && node.classList.contains(className)) return node;
            node = node.parentNode;
        }
        return null;
    }

    function candidates() {
        var all = Array.prototype.slice.call(document.querySelectorAll("body *"));
        return all.filter(function (node) {
            if (parentWith(node, "hassle-hud-editor") || parentWith(node, "hmc-root")) return false;
            var rect = node.getBoundingClientRect(), style = getComputedStyle(node), text = (node.textContent || "").trim();
            return node !== document.body && rect.width > 160 && rect.height > 60 && rect.top < innerHeight * .55 &&
                rect.right > innerWidth * .55 && (style.position === "fixed" || style.position === "absolute") && text.length > 0;
        }).sort(function (left, right) {
            var a = left.getBoundingClientRect(), b = right.getBoundingClientRect();
            return b.width * b.height - a.width * a.height;
        });
    }

    function hudNode() {
        var marked = document.querySelector("[data-hassle-hud]");
        if (marked && document.documentElement.contains(marked)) return marked;
        return document.querySelector("[data-hud-root], [data-game-hud]") || candidates()[0];
    }

    function normaliseWeaponId(value) {
        if (value === undefined || value === null) return "";
        var text = String(value).trim(), lower = text.toLowerCase();
        if (!text || /^(empty|none|unarmed|hands?|fists?)$/.test(lower)) return "0";
        if (/^\d+$/.test(text)) return String(parseInt(text, 10));
        var match = text.match(/(?:^|[^0-9])(\d{1,3})(?:[^0-9]|$)/);
        return match ? String(parseInt(match[1], 10)) : "";
    }

    function currentWeapon() {
        var hud = hudNode(), roots = [hud, document.body], selectors = [
            "[data-weapon-id]", "[data-weapon]", "[data-current-weapon]", "[data-weaponid]"
        ];
        for (var rootIndex = 0; rootIndex < roots.length; rootIndex++) {
            var root = roots[rootIndex];
            if (!root) continue;
            for (var selectorIndex = 0; selectorIndex < selectors.length; selectorIndex++) {
                var tagged = root.querySelector(selectors[selectorIndex]);
                var value = tagged && (tagged.getAttribute("data-weapon-id") || tagged.getAttribute("data-weapon") ||
                    tagged.getAttribute("data-current-weapon") || tagged.getAttribute("data-weaponid"));
                var id = normaliseWeaponId(value);
                if (id) return id;
            }
        }
        if (hud) {
            var weaponNodes = hud.querySelectorAll("[id*=weapon], [class*=weapon], [id*=ammo], [class*=ammo]");
            for (var i = 0; i < weaponNodes.length; i++) {
                var node = weaponNodes[i], attrs = ["data-id", "data-value", "aria-label", "title", "alt"];
                for (var j = 0; j < attrs.length; j++) {
                    var candidate = normaliseWeaponId(node.getAttribute(attrs[j]));
                    if (candidate) return candidate;
                }
                var image = node.querySelector("img:not(.hassle-hud-panel-image):not(.hassle-hud-logo)");
                var imageId = image && normaliseWeaponId((image.getAttribute("src") || "").replace(/\.png.*$/i, ""));
                if (imageId) return imageId;
            }
        }
        return "0";
    }

    function imageUrl(file, done) {
        if (!file || !/^image\/png$/i.test(file.type || "image/png")) return;
        var reader = new FileReader();
        reader.onload = function () { done(String(reader.result || "")); };
        reader.onerror = function () { console.error("[HDDHUD] PNG could not be read"); };
        reader.readAsDataURL(file);
    }

    function panelIdFor(id) {
        var mapped = state.weaponMap[id] || WEAPON_MAP[id] || id;
        return String(mapped).replace(/\.png$/i, "");
    }

    function panelUrl(id) {
        var panelId = panelIdFor(id);
        if (state.folderLoaded) return state.panels[panelId] || "";
        return state.panels[panelId] || BUNDLED_PANELS[panelId] || "";
    }

    function rememberNative(hud) {
        if (hud.__hassleNativeStyle) return;
        var style = hud.style;
        hud.__hassleNativeStyle = {
            position: style.position,
            overflow: style.overflow,
            background: style.background,
            backgroundImage: style.backgroundImage,
            backgroundColor: style.backgroundColor,
            boxShadow: style.boxShadow,
            color: style.color,
            fontFamily: style.fontFamily
        };
    }

    function restoreMetrics(hud) {
        Array.prototype.forEach.call(hud.querySelectorAll("[data-hassle-metric]"), function (node) {
            var original = node.__hassleMetricStyle;
            if (!original) return;
            Object.keys(original).forEach(function (key) { node.style[key] = original[key]; });
        });
    }

    function restoreNative(hud) {
        if (!hud) return;
        var original = hud.__hassleNativeStyle;
        if (original) Object.keys(original).forEach(function (key) { hud.style[key] = original[key]; });
        hud.classList.remove("hassle-hud-custom");
        var panel = hud.querySelector(".hassle-hud-panel-image");
        if (panel && panel.parentNode) panel.parentNode.removeChild(panel);
        var logo = hud.querySelector(".hassle-hud-logo");
        if (logo && logo.parentNode) logo.parentNode.removeChild(logo);
        Array.prototype.forEach.call(hud.querySelectorAll(".hassle-hud-native-weapon-hidden"), function (node) {
            node.classList.remove("hassle-hud-native-weapon-hidden");
            if (node.__hassleNativeWeaponStyle) {
                node.style.display = node.__hassleNativeWeaponStyle.display;
                node.style.visibility = node.__hassleNativeWeaponStyle.visibility;
            }
        });
        restoreMetrics(hud);
    }

    function markMetrics(hud) {
        if (!hud) return [];
        var nodes = Array.prototype.slice.call(hud.querySelectorAll(metricSelectors.join(","))).filter(function (node) {
            return !parentWith(node, "hassle-hud-panel-image") && node.children.length === 0 && (node.textContent || "").trim();
        });
        if (!nodes.length) nodes = Array.prototype.slice.call(hud.querySelectorAll("span,div,p")).filter(function (node) {
            return node.children.length === 0 && (node.textContent || "").trim();
        });
        nodes.slice(0, 8).forEach(function (node, index) {
            if (!node.__hassleMetricStyle) node.__hassleMetricStyle = {
                position: node.style.position,
                left: node.style.left,
                top: node.style.top,
                minWidth: node.style.minWidth,
                zIndex: node.style.zIndex
            };
            node.setAttribute("data-hassle-metric", String(index));
        });
        return nodes.slice(0, 8);
    }

    function hideNativeWeaponIcon(hud) {
        var nodes = hud.querySelectorAll("img,svg,[data-weapon-icon],[class*=weapon-icon],[class*=weapon__icon],[id*=weapon-icon]");
        Array.prototype.forEach.call(nodes, function (node) {
            if (node.classList.contains("hassle-hud-panel-image") || node.classList.contains("hassle-hud-logo")) return;
            var description = ((node.className || "") + " " + (node.id || "") + " " +
                (node.getAttribute("src") || "") + " " + (node.getAttribute("alt") || "")).toLowerCase();
            if (node.hasAttribute("data-weapon-icon") || /weapon|gun|ammo/.test(description)) {
                if (!node.__hassleNativeWeaponStyle) node.__hassleNativeWeaponStyle = {
                    display: node.style.display,
                    visibility: node.style.visibility
                };
                node.classList.add("hassle-hud-native-weapon-hidden");
            }
        });
    }

    function applyMetrics(nodes) {
        nodes.forEach(function (node, index) {
            var value = state.metrics[index] || {};
            node.style.position = "relative";
            node.style.left = number(value.x, 0) + "px";
            node.style.top = number(value.y, 0) + "px";
            node.style.minWidth = number(value.width, 72, 0, 1000) + "px";
            node.style.zIndex = "2";
            node.style.fontVariantNumeric = "tabular-nums";
        });
    }

    function apply() {
        if (applying) return;
        applying = true;
        try {
            var hud = hudNode();
            if (lastHud && lastHud !== hud) restoreNative(lastHud);
            if (!hud) return;
            lastHud = hud;
            rememberNative(hud);
            var id = currentWeapon();
            currentId = id;
            var url = state.enabled ? panelUrl(id) : "";
            if (!url) {
                restoreNative(hud);
                updateCurrentLabel();
                return;
            }
            hud.setAttribute("data-hassle-hud", "1");
            hud.classList.add("hassle-hud-custom");
            hud.style.setProperty("--hassle-accent", state.accent);
            hud.style.setProperty("--hassle-text", state.text);
            hud.style.setProperty("--hassle-font", state.font);
            if (getComputedStyle(hud).position === "static") hud.style.position = "relative";
            hud.style.overflow = "visible";
            hud.style.background = "transparent";
            var panel = hud.querySelector(".hassle-hud-panel-image") || document.createElement("img");
            panel.className = "hassle-hud-panel-image";
            panel.alt = "";
            panel.src = url;
            panel.style.left = number(state.panelX, 0) + "px";
            panel.style.top = number(state.panelY, 0) + "px";
            panel.style.width = number(state.panelScale, 1, .25, 4) * 400 + "px";
            panel.style.height = number(state.panelScale, 1, .25, 4) * 180 + "px";
            if (!panel.parentNode) hud.appendChild(panel);
            var logo = hud.querySelector(".hassle-hud-logo") || document.createElement("img");
            logo.className = "hassle-hud-logo";
            logo.alt = "";
            if (state.logo) logo.src = state.logo;
            logo.style.left = number(state.logoX, 0) + "px";
            logo.style.top = number(state.logoY, 188) + "px";
            logo.style.width = number(state.logoScale, 1, .1, 5) * 100 + "px";
            logo.style.opacity = number(state.logoOpacity, 1, 0, 1);
            if (state.logo && !logo.parentNode) hud.appendChild(logo);
            if (!state.logo && logo.parentNode) logo.parentNode.removeChild(logo);
            hideNativeWeaponIcon(hud);
            applyMetrics(markMetrics(hud));
            updateCurrentLabel();
        } finally {
            applying = false;
        }
    }

    function updateCurrentLabel() {
        if (!editor) return;
        var label = editor.querySelector("[data-current-id]");
        if (label) label.textContent = currentId || "unknown";
    }

    function renderPreview() {
        if (!editor) return;
        var image = editor.querySelector("[data-preview-panel]");
        if (image) image.src = panelUrl(previewId) || "";
        var logo = editor.querySelector("[data-preview-logo]");
        if (logo) {
            logo.src = state.logo || "";
            logo.style.left = number(state.logoX, 0) + "px";
            logo.style.top = number(state.logoY, 188) + "px";
            logo.style.width = number(state.logoScale, 1, .1, 5) * 100 + "px";
            logo.style.opacity = number(state.logoOpacity, 1, 0, 1);
        }
        var preview = editor.querySelector("[data-preview]");
        if (!preview) return;
        preview.style.transform = "translate(" + number(state.panelX, 0) + "px," + number(state.panelY, 0) + "px) scale(" + number(state.panelScale, 1, .25, 4) + ")";
        Array.prototype.forEach.call(preview.querySelectorAll("[data-preview-metric]"), function (node) {
            var value = state.metrics[node.getAttribute("data-preview-metric")] || {};
            node.style.left = number(value.x, 30) + "px";
            node.style.top = number(value.y, 35) + "px";
        });
        renderWeaponTable();
    }

    function renderWeaponTable() {
        if (!editor) return;
        var table = editor.querySelector("[data-weapon-table]");
        if (!table) return;
        table.innerHTML = "";
        Object.keys(WEAPON_NAMES).sort(function (a, b) { return Number(a) - Number(b); }).forEach(function (id) {
            var row = document.createElement("div");
            row.className = "hassle-hud-weapon-row";
            var idCell = document.createElement("b");
            var nameCell = document.createElement("span");
            var fileCell = document.createElement("span");
            var available = !!panelUrl(id);
            idCell.textContent = id;
            nameCell.textContent = WEAPON_NAMES[id];
            fileCell.textContent = available ? (panelIdFor(id) + ".png") : "штатный HUD";
            if (!available) fileCell.className = "missing";
            row.appendChild(idCell);
            row.appendChild(nameCell);
            row.appendChild(fileCell);
            table.appendChild(row);
        });
    }

    function scheduleApply() {
        if (applyTimer) return;
        applyTimer = setTimeout(function () { applyTimer = null; apply(); }, 100);
    }

    function readFolder(files) {
        var list = Array.prototype.filter.call(files || [], function (file) { return /\.png$/i.test(file.name || ""); });
        if (!list.length) return;
        var panels = {}, logo = "", pending = list.length;
        list.forEach(function (file) {
            imageUrl(file, function (url) {
                var name = String(file.name || "");
                var id = name.match(/^(\d+)\.png$/i);
                if (id) panels[String(parseInt(id[1], 10))] = url;
                if (/^logo\.png$/i.test(name)) logo = url;
                pending -= 1;
                if (pending) return;
                state.panels = panels;
                state.folderLoaded = true;
                state.logo = logo;
                state.enabled = true;
                save();
            });
        });
    }

    function fileControl(label, accept, onChange, directory) {
        var wrap = document.createElement("label");
        wrap.className = "hassle-file";
        wrap.appendChild(document.createTextNode(label));
        var input = document.createElement("input");
        input.type = "file";
        input.accept = accept;
        if (directory) {
            input.multiple = true;
            input.setAttribute("webkitdirectory", "");
            input.setAttribute("directory", "");
        }
        input.onchange = function () { onChange(directory ? input.files : input.files[0]); };
        wrap.appendChild(input);
        return wrap;
    }

    function bindNumber(selector, key, minimum, maximum) {
        var input = editor.querySelector(selector);
        if (!input) return;
        input.value = state[key];
        input.oninput = function (event) {
            state[key] = number(event.target.value, defaults[key], minimum, maximum);
            state.enabled = true;
            apply();
            renderPreview();
        };
    }

    function enablePreviewDrag() {
        var preview = editor.querySelector("[data-preview]"), drag;
        if (!preview) return;
        preview.addEventListener("pointerdown", function (event) {
            var metric = event.target.getAttribute("data-preview-metric") !== null ? event.target : null;
            var logo = event.target.getAttribute("data-preview-logo") !== null ? event.target : null;
            if (metric) drag = { type: "metric", key: metric.getAttribute("data-preview-metric"), x: event.clientX, y: event.clientY,
                x0: number((state.metrics[metric.getAttribute("data-preview-metric")] || {}).x, 30),
                y0: number((state.metrics[metric.getAttribute("data-preview-metric")] || {}).y, 35) };
            else if (logo) drag = { type: "logo", x: event.clientX, y: event.clientY, x0: state.logoX, y0: state.logoY };
            else if (event.target === preview || event.target === preview.querySelector("[data-preview-panel]")) {
                drag = { type: "panel", x: event.clientX, y: event.clientY, x0: state.panelX, y0: state.panelY };
            }
            if (drag) event.preventDefault();
        });
        window.addEventListener("pointermove", function (event) {
            if (!drag) return;
            var dx = event.clientX - drag.x, dy = event.clientY - drag.y;
            if (drag.type === "panel") { state.panelX = drag.x0 + dx; state.panelY = drag.y0 + dy; }
            if (drag.type === "logo") { state.logoX = drag.x0 + dx; state.logoY = drag.y0 + dy; }
            if (drag.type === "metric") {
                state.metrics[drag.key] = state.metrics[drag.key] || {};
                state.metrics[drag.key].x = drag.x0 + dx;
                state.metrics[drag.key].y = drag.y0 + dy;
            }
            state.enabled = true;
            apply();
            renderPreview();
        });
        window.addEventListener("pointerup", function () { drag = null; });
    }

    function open() {
        if (editor) { editor.hidden = false; updateCurrentLabel(); renderPreview(); return; }
        markMetrics(hudNode());
        previewId = currentId && panelUrl(currentId) ? panelIdFor(currentId) : "0";
        editor = document.createElement("div");
        editor.className = "hassle-hud-editor";
        editor.innerHTML = "<div class=hassle-hud-panel><header><b>HUD-конструктор</b><button data-close>×</button></header>" +
            "<p class=hassle-hud-current>Текущее оружие: <strong data-current-id>определяется…</strong></p>" +
            "<div class=hassle-hud-preview data-preview><img data-preview-panel alt=''><img data-preview-logo alt=''>" +
            "<span data-preview-metric='0'>HP 100</span><span data-preview-metric='1'>ARM 100</span><span data-preview-metric='2'>AMMO 30</span></div>" +
            "<div class=hassle-hud-preview-actions><button data-preview-id='0'>0.png</button><button data-preview-id='3'>3.png</button></div>" +
            "<p class=hassle-hud-hint>Перетаскивайте панель, лого и показатели в предпросмотре.</p>" +
            "<p class=hassle-hud-hint>Папка: HassleDrawDistance/assets/hud/panels · панели: ID.png · лого: logo.png.</p>" +
            "<div class=hassle-hud-weapon-table data-weapon-table></div>" +
            "<div class=hassle-hud-fields><label>Цвет акцента <input data-accent type=color></label><label>Цвет текста <input data-text type=color></label>" +
            "<label>Шрифт <input data-font></label><label>Масштаб панели <input data-scale type=range min=.25 max=4 step=.05></label>" +
            "<label>X панели <input data-panel-x type=number></label><label>Y панели <input data-panel-y type=number></label>" +
            "<label>X лого <input data-logo-x type=number></label><label>Y лого <input data-logo-y type=number></label>" +
            "<label>Масштаб лого <input data-logo-scale type=range min=.1 max=5 step=.05></label><label>Прозрачность лого <input data-logo-opacity type=range min=0 max=1 step=.05></label></div>" +
            "<div class=hassle-hud-actions><button data-refresh>Обновить PNG из папки</button><button data-save>Сохранить</button><button data-cancel>Отмена</button><button data-reset>Вернуть штатный HUD</button></div></div>";
        document.body.appendChild(editor);
        editor.querySelector("[data-accent]").value = state.accent;
        editor.querySelector("[data-text]").value = state.text;
        editor.querySelector("[data-font]").value = state.font;
        editor.querySelector("[data-scale]").value = state.panelScale;
        editor.querySelector("[data-logo-scale]").value = state.logoScale;
        editor.querySelector("[data-logo-opacity]").value = state.logoOpacity;
        editor.appendChild(fileControl("Выбрать папку с PNG", "image/png", readFolder, true));
        editor.appendChild(fileControl("Выбрать logo.png", "image/png", function (file) {
            imageUrl(file, function (url) { state.logo = url; state.enabled = true; apply(); renderPreview(); });
        }));
        editor.querySelector("[data-close]").onclick = function () { editor.hidden = true; };
        editor.querySelector("[data-refresh]").onclick = function () {
            var input = editor.querySelector(".hassle-file input[webkitdirectory]");
            if (input) input.click();
        };
        editor.querySelector("[data-cancel]").onclick = function () { state = loadState(); editor.hidden = true; apply(); };
        editor.querySelector("[data-save]").onclick = function () { state.enabled = true; save(); editor.hidden = true; };
        editor.querySelector("[data-reset]").onclick = function () {
            state = cloneDefaults();
            state.enabled = false;
            save();
            editor.hidden = true;
        };
        editor.querySelector("[data-accent]").oninput = function (event) { state.accent = event.target.value; apply(); };
        editor.querySelector("[data-text]").oninput = function (event) { state.text = event.target.value; apply(); };
        editor.querySelector("[data-font]").onchange = function (event) { state.font = event.target.value; apply(); };
        bindNumber("[data-scale]", "panelScale", .25, 4);
        bindNumber("[data-panel-x]", "panelX", -2000, 2000);
        bindNumber("[data-panel-y]", "panelY", -2000, 2000);
        bindNumber("[data-logo-x]", "logoX", -2000, 2000);
        bindNumber("[data-logo-y]", "logoY", -2000, 2000);
        bindNumber("[data-logo-scale]", "logoScale", .1, 5);
        bindNumber("[data-logo-opacity]", "logoOpacity", 0, 1);
        Array.prototype.forEach.call(editor.querySelectorAll("[data-preview-id]"), function (button) {
            button.onclick = function () { previewId = panelIdFor(button.getAttribute("data-preview-id")); renderPreview(); };
        });
        enablePreviewDrag();
        apply();
        updateCurrentLabel();
        renderPreview();
    }

    window.hassleHudOpenEditor = open;
    window.hassleHudLoader = {
        open: open,
        refresh: readFolder,
        currentWeapon: currentWeapon,
        weaponMap: WEAPON_MAP
    };
    window.addEventListener("HassleHudOpenEditor", open);
    document.addEventListener("DOMContentLoaded", function () {
        setTimeout(function () { apply(); }, 50);
        if (typeof MutationObserver === "function" && document.body) {
            var observer = new MutationObserver(function () { scheduleApply(); });
            observer.observe(document.body, { childList: true, subtree: true, characterData: true, attributes: true,
                attributeFilter: ["data-weapon-id", "data-weapon", "data-current-weapon", "data-weaponid", "src", "class"] });
        }
    });
    setInterval(apply, 500);
}());
