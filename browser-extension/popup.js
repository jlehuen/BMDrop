const API_BASE = "http://127.0.0.1:48321";

document.addEventListener("DOMContentLoaded", async () => {
  const titleEl = document.getElementById("title");
  const urlEl = document.getElementById("url");
  const colEl = document.getElementById("collection");
  const tagsEl = document.getElementById("tags");
  const noteEl = document.getElementById("note");
  const saveBtn = document.getElementById("save-btn");
  const statusEl = document.getElementById("status");

  try {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    if (tab) {
      urlEl.value = tab.url || "";
      titleEl.value = (tab.title || "").replace(/\s*-\s*YouTube\s*$/i, "").trim();
    }
  } catch {
    // Ignore
  }

  function formatCollectionLabel(col) {
    const depth = Number.isInteger(col.depth) && col.depth > 0 ? col.depth : 0;
    if (depth === 0) return col.name;
    return `${"\u00A0\u00A0".repeat(depth)}↳ ${col.name}`;
  }

  // Load live collections from BMDrop local API if running
  try {
    const resp = await fetch(`${API_BASE}/api/meta`);
    if (resp.ok) {
      const meta = await resp.json();
      for (const col of (meta.collections || [])) {
        const opt = document.createElement("option");
        opt.value = col.id;
        opt.textContent = formatCollectionLabel(col);
        colEl.appendChild(opt);
      }
    }
  } catch {
    // BMDrop not running; fallback to Unsorted + URL scheme on save
  }

  async function submit() {
    const url = urlEl.value.trim();
    if (!url) return;

    const payload = {
      url,
      title: titleEl.value.trim() || null,
      collectionId: colEl.value || null,
      tags: tagsEl.value.split(",").map(s => s.trim()).filter(Boolean),
      note: noteEl.value.trim()
    };

    try {
      const resp = await fetch(`${API_BASE}/api/bookmarks`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload)
      });
      if (resp.ok) {
        statusEl.style.display = "block";
        setTimeout(() => window.close(), 650);
        return;
      }
    } catch {
      // Fallback to URL scheme
    }

    const params = new URLSearchParams();
    params.set("url", payload.url);
    if (payload.title) params.set("title", payload.title);
    if (payload.collectionId) params.set("collection", payload.collectionId);
    if (payload.tags.length > 0) params.set("tags", payload.tags.join(","));
    if (payload.note) params.set("note", payload.note);

    // URLSearchParams encode les espaces en « + » : on les remet en %20
    // (un vrai « + » est déjà encodé en %2B).
    window.location.href = `bmdrop://add?${params.toString().replace(/\+/g, "%20")}`;
    statusEl.style.display = "block";
    setTimeout(() => window.close(), 700);
  }

  saveBtn.addEventListener("click", submit);
  tagsEl.addEventListener("keydown", (e) => {
    if (e.key === "Enter") submit();
  });
});
