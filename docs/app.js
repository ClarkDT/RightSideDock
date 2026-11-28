(function () {
  const html = document.documentElement;
  const langToggle = document.getElementById("langToggle");

  // Auto-detect browser language on first visit
  const browserLang = (navigator.language || "zh").toLowerCase();
  const initialLang = browserLang.startsWith("zh") ? "zh" : "en";
  applyLang(initialLang);

  function applyLang(lang) {
    html.setAttribute("data-lang", lang);
    html.setAttribute("lang", lang === "zh" ? "zh-CN" : "en");
    document.title =
      lang === "zh"
        ? "RightSideDock — macOS 侧边副 Dock"
        : "RightSideDock — A second floating Dock for macOS";
  }

  if (langToggle) {
    langToggle.addEventListener("click", function () {
      const current = html.getAttribute("data-lang") || "zh";
      applyLang(current === "zh" ? "en" : "zh");
    });
  }

  // Hero Light / Dark desktop screenshot toggle
  const shotLight = document.getElementById("heroShotLight");
  const shotDark = document.getElementById("heroShotDark");
  const shotBtns = document.querySelectorAll(".seg-btn[data-shot]");

  shotBtns.forEach(function (btn) {
    btn.addEventListener("click", function () {
      const mode = btn.getAttribute("data-shot");
      shotBtns.forEach(function (b) {
        b.setAttribute("aria-pressed", b === btn ? "true" : "false");
      });
      if (shotLight && shotDark) {
        shotLight.classList.toggle("shot-hidden", mode !== "light");
        shotLight.hidden = mode !== "light";
        shotDark.classList.toggle("shot-hidden", mode !== "dark");
        shotDark.hidden = mode !== "dark";
      }
      if (mode === "light" || mode === "dark") {
        html.setAttribute("data-theme", mode);
      }
    });
  });

  // Code block copy buttons
  document.querySelectorAll(".copy-btn[data-copy]").forEach(function (btn) {
    btn.addEventListener("click", function () {
      const text = btn.getAttribute("data-copy") || "";
      if (!navigator.clipboard) return;
      navigator.clipboard.writeText(text).then(function () {
        const lang = html.getAttribute("data-lang") || "zh";
        const zhSpan = btn.querySelector(".lang-zh");
        const enSpan = btn.querySelector(".lang-en");
        if (zhSpan) zhSpan.textContent = "已复制";
        if (enSpan) enSpan.textContent = "Copied";
        setTimeout(function () {
          if (zhSpan) zhSpan.textContent = "复制";
          if (enSpan) enSpan.textContent = "Copy";
        }, 1600);
        void lang;
      });
    });
  });
})();
