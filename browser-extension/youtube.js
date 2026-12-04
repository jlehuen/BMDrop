(() => {
  "use strict";

  const API_BASE = "http://127.0.0.1:48321";

  const BOOKMARK_SVG = `
    <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
      <path d="M6 3a2 2 0 0 0-2 2v16l8-4.5L20 21V5a2 2 0 0 0-2-2H6z"/>
    </svg>
  `;

  function cleanYouTubeURL(rawUrl) {
    try {
      const u = new URL(rawUrl);
      u.searchParams.delete("si");
      u.searchParams.delete("feature");
      return u.toString();
    } catch {
      return rawUrl;
    }
  }

  function getCurrentVideoTitle() {
    const h1 =
      document.querySelector("ytd-watch-metadata h1 yt-formatted-string") ||
      document.querySelector("h1.ytd-watch-metadata") ||
      document.querySelector("ytd-reel-player-header-renderer h2");
    if (h1 && h1.textContent && h1.textContent.trim()) {
      return h1.textContent.trim();
    }
    return document.title.replace(/\s*-\s*YouTube\s*$/i, "").trim();
  }

  async function fetchLocalMeta() {
    try {
      const resp = await fetch(`${API_BASE}/api/meta`, { method: "GET" });
      if (!resp.ok) return null;
      return await resp.json();
    } catch {
      return null;
    }
  }

  async function saveBookmarkPayload(payload) {
    // 1. Try direct loopback HTTP save (instant, no focus switch)
    try {
      const resp = await fetch(`${API_BASE}/api/bookmarks`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload)
      });
      if (resp.ok) return true;
    } catch {
      // Fallback below when BMDrop.app is not running yet
    }

    // 2. Fallback to bmdrop://add URL scheme
    const params = new URLSearchParams();
    params.set("url", payload.url);
    if (payload.title) params.set("title", payload.title);
    if (payload.collectionId) params.set("collection", payload.collectionId);
    if (payload.tags && payload.tags.length > 0) params.set("tags", payload.tags.join(","));
    if (payload.note) params.set("note", payload.note);

    const link = document.createElement("a");
    // URLSearchParams encode les espaces en « + » : on les remet en %20
    // (un vrai « + » est déjà encodé en %2B).
    link.href = `bmdrop://add?${params.toString().replace(/\+/g, "%20")}`;
    link.style.display = "none";
    document.body.appendChild(link);
    link.click();
    link.remove();
    return true;
  }

  function markButtonSaved(buttonEl, defaultLabel) {
    if (!buttonEl) return;
    buttonEl.classList.add("bmdrop-saved");
    const labelSpan = buttonEl.querySelector(".bmdrop-label");
    if (labelSpan) labelSpan.textContent = "Enregistré ✓";
    setTimeout(() => {
      buttonEl.classList.remove("bmdrop-saved");
      if (labelSpan) labelSpan.textContent = defaultLabel;
    }, 2400);
  }

  function closePopover() {
    const existing = document.getElementById("bmdrop-popover");
    if (existing) existing.remove();
  }

  async function openQuickSavePopover(anchorEl, rawUrl, defaultLabel) {
    closePopover();
    const url = cleanYouTubeURL(rawUrl);
    const title = getCurrentVideoTitle();
    const meta = await fetchLocalMeta();

    const pop = document.createElement("div");
    pop.id = "bmdrop-popover";

    const collections = (meta && meta.collections) ? meta.collections : [];
    const suggestedTags = (meta && meta.tags) ? meta.tags.slice(0, 8) : [];

    const formatCollectionLabel = (c) => {
      const depth = Number.isInteger(c.depth) && c.depth > 0 ? c.depth : 0;
      if (depth === 0) return c.name;
      return `${"\u00A0\u00A0".repeat(depth)}↳ ${c.name}`;
    };

    const optionsHTML = [
      `<option value="">Non triés</option>`,
      ...collections.map(c => `<option value="${escapeAttr(c.id)}">${escapeHTML(formatCollectionLabel(c))}</option>`)
    ].join("");

    const chipsHTML = suggestedTags.length > 0
      ? `<div class="bmdrop-tag-chips">${suggestedTags.map(t =>
          `<button type="button" class="bmdrop-tag-chip" data-tag="${escapeAttr(t)}">#${escapeHTML(t)}</button>`
        ).join("")}</div>`
      : "";

    pop.innerHTML = `
      <div class="bmdrop-pop-header">
        <span>Enregistrer dans BMDrop</span>
        <button type="button" class="bmdrop-pop-close" title="Fermer">×</button>
      </div>
      <label>Titre</label>
      <input type="text" id="bmdrop-pop-title" value="${escapeAttr(title)}" />
      <label>Collection</label>
      <select id="bmdrop-pop-col">${optionsHTML}</select>
      <label>Tags (séparés par des virgules)</label>
      <input type="text" id="bmdrop-pop-tags" placeholder="youtube, tuto, musique…" />
      ${chipsHTML}
      <label>Note (optionnelle)</label>
      <textarea id="bmdrop-pop-note" rows="2" placeholder="Ajouter une note…"></textarea>
      <div class="bmdrop-pop-actions">
        <button type="button" class="bmdrop-btn-cancel">Annuler</button>
        <button type="button" class="bmdrop-btn-save">Enregistrer</button>
      </div>
    `;

    document.body.appendChild(pop);

    // Position nicely near anchor button
    const rect = anchorEl.getBoundingClientRect();
    const popW = 340;
    const popH = pop.offsetHeight || 310;
    let left = Math.min(window.innerWidth - popW - 16, Math.max(16, rect.left));
    let top = rect.bottom + 10;
    if (top + popH > window.innerHeight - 16) {
      top = Math.max(16, rect.top - popH - 10);
    }
    pop.style.left = `${left}px`;
    pop.style.top = `${top}px`;

    const tagsInput = pop.querySelector("#bmdrop-pop-tags");
    pop.querySelectorAll(".bmdrop-tag-chip").forEach(chip => {
      chip.addEventListener("click", () => {
        const tag = chip.getAttribute("data-tag");
        const current = tagsInput.value.split(",").map(s => s.trim()).filter(Boolean);
        if (!current.includes(tag)) {
          current.push(tag);
          tagsInput.value = current.join(", ");
        }
      });
    });

    const submit = async () => {
      const payload = {
        url,
        title: pop.querySelector("#bmdrop-pop-title").value.trim() || title,
        collectionId: pop.querySelector("#bmdrop-pop-col").value || null,
        tags: tagsInput.value.split(",").map(s => s.trim()).filter(Boolean),
        note: pop.querySelector("#bmdrop-pop-note").value.trim()
      };
      await saveBookmarkPayload(payload);
      closePopover();
      markButtonSaved(anchorEl, defaultLabel);
    };

    pop.querySelector(".bmdrop-pop-close").addEventListener("click", closePopover);
    pop.querySelector(".bmdrop-btn-cancel").addEventListener("click", closePopover);
    pop.querySelector(".bmdrop-btn-save").addEventListener("click", submit);
    tagsInput.addEventListener("keydown", (e) => {
      if (e.key === "Enter") { e.preventDefault(); submit(); }
      if (e.key === "Escape") closePopover();
    });

    const onOutsideClick = (e) => {
      if (!pop.contains(e.target) && e.target !== anchorEl && !anchorEl.contains(e.target)) {
        closePopover();
        document.removeEventListener("mousedown", onOutsideClick, true);
      }
    };
    setTimeout(() => document.addEventListener("mousedown", onOutsideClick, true), 50);
  }

  function escapeHTML(str) {
    return String(str).replace(/[&<>"']/g, m => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;" }[m]));
  }

  function escapeAttr(str) {
    return escapeHTML(str);
  }

  function injectActionBarButton() {
    if (!location.pathname.startsWith("/watch")) return;

    const actionsContainer =
      document.querySelector("ytd-watch-metadata #top-level-buttons-computed") ||
      document.querySelector("#actions-inner #top-level-buttons-computed");

    if (!actionsContainer) return;
    if (actionsContainer.querySelector(".bmdrop-yt-action-btn")) return;

    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "bmdrop-yt-action-btn";
    btn.title = "Enregistrer cette vidéo dans BMDrop";
    btn.innerHTML = `${BOOKMARK_SVG}<span class="bmdrop-label">BMDrop</span>`;

    btn.addEventListener("click", (e) => {
      e.preventDefault();
      e.stopPropagation();
      openQuickSavePopover(btn, location.href, "BMDrop");
    });

    actionsContainer.appendChild(btn);
  }

  function injectShareModalButton() {
    const sharePanel = document.querySelector("ytd-unified-share-panel-renderer");
    if (!sharePanel) return;

    const copyBar =
      sharePanel.querySelector("yt-copy-link-renderer #bar") ||
      sharePanel.querySelector("yt-copy-link-renderer");
    if (!copyBar || !copyBar.parentElement) return;
    if (sharePanel.querySelector(".bmdrop-share-modal-bar")) return;

    const container = document.createElement("div");
    container.className = "bmdrop-share-modal-bar";
    container.innerHTML = `
      <div class="bmdrop-share-modal-info">
        ${BOOKMARK_SVG}
        <span>Enregistrer localement dans <strong>BMDrop</strong></span>
      </div>
      <button type="button" class="bmdrop-share-modal-btn">
        <span class="bmdrop-label">Ajouter à BMDrop</span>
      </button>
    `;

    const btn = container.querySelector(".bmdrop-share-modal-btn");
    btn.addEventListener("click", (e) => {
      e.preventDefault();
      e.stopPropagation();
      const inputEl = sharePanel.querySelector("input#share-url");
      const targetUrl = (inputEl && inputEl.value) ? inputEl.value : location.href;
      openQuickSavePopover(btn, targetUrl, "Ajouter à BMDrop");
    });

    copyBar.parentElement.insertAdjacentElement("afterend", container);
  }

  function tick() {
    injectActionBarButton();
    injectShareModalButton();
  }

  const observer = new MutationObserver(() => tick());
  observer.observe(document.documentElement, { childList: true, subtree: true });
  window.addEventListener("yt-navigate-finish", () => {
    closePopover();
    tick();
  });
  tick();
})();
