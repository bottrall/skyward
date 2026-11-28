// The theme toggle and the search box. Without this script the page follows the
// system's theme and has no search, so both stay hidden until it runs.

const root = document.documentElement;

const savedTheme = () => {
  try {
    return localStorage.getItem("theme");
  } catch {
    return null;
  }
};

const toggle = document.querySelector(".theme-toggle");

if (toggle) {
  const label = () =>
    toggle.setAttribute("aria-label", root.dataset.theme === "dark" ? "Switch to light mode" : "Switch to dark mode");

  label();
  toggle.hidden = false;
  toggle.addEventListener("click", () => {
    root.dataset.theme = root.dataset.theme === "dark" ? "light" : "dark";
    try {
      localStorage.setItem("theme", root.dataset.theme);
    } catch {}
    label();
  });
  // Follows the system's theme until the reader picks one.
  matchMedia("(prefers-color-scheme: dark)").addEventListener("change", (event) => {
    if (savedTheme()) return;
    root.dataset.theme = event.matches ? "dark" : "light";
    label();
  });
}

const form = document.querySelector(".search");

if (form) {
  const input = form.querySelector("input");
  const list = form.querySelector(".results");
  let entries;

  const load = () => {
    entries ??= fetch(form.dataset.index)
      .then((response) => response.json())
      .catch(() => []);
    return entries;
  };

  const terms = (query) => query.toLowerCase().split(/\s+/).filter(Boolean);

  // A section matches when it holds every term; one whose heading or title holds
  // them ranks above one whose text alone does.
  const search = (all, query) => {
    const wanted = terms(query);
    return all
      .map((entry) => {
        const fields = [entry.heading ?? "", entry.title, entry.text].map((field) => field.toLowerCase());
        if (!wanted.every((term) => fields.some((field) => field.includes(term)))) return null;
        const score = wanted.reduce(
          (sum, term) => sum + [3, 2, 1].reduce((add, weight, i) => add + (fields[i].includes(term) ? weight : 0), 0),
          0,
        );
        return { entry, score };
      })
      .filter(Boolean)
      .sort((a, b) => b.score - a.score)
      .slice(0, 8)
      .map(({ entry }) => entry);
  };

  const snippet = (text, query) => {
    const at = Math.max(0, text.toLowerCase().indexOf(terms(query)[0]));
    const start = Math.max(0, at - 40);
    return `${start > 0 ? "…" : ""}${text.slice(start, start + 160)}`;
  };

  const item = (entry, query) => {
    const link = document.createElement("a");
    link.href = entry.url;
    const title = document.createElement("b");
    title.textContent = entry.heading ? `${entry.title} › ${entry.heading}` : entry.title;
    const text = document.createElement("small");
    text.textContent = snippet(entry.text, query);
    link.append(title, text);
    const li = document.createElement("li");
    li.append(link);
    return li;
  };

  const empty = () => {
    const li = document.createElement("li");
    li.className = "empty";
    li.textContent = "No section mentions that.";
    return li;
  };

  const show = async () => {
    const query = input.value.trim();
    if (!query) {
      list.hidden = true;
      return;
    }
    const results = search(await load(), query);
    if (query !== input.value.trim()) return;
    list.replaceChildren(...(results.length ? results.map((entry) => item(entry, query)) : [empty()]));
    list.hidden = false;
  };

  form.hidden = false;
  input.addEventListener("focus", load, { once: true });
  input.addEventListener("input", show);
  input.addEventListener("keydown", (event) => {
    if (event.key !== "Escape") return;
    input.value = "";
    list.hidden = true;
  });
  form.addEventListener("submit", (event) => {
    event.preventDefault();
    const first = list.querySelector("a");
    if (first) location.href = first.href;
  });
  document.addEventListener("click", (event) => {
    if (!form.contains(event.target)) list.hidden = true;
  });
}
