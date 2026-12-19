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
