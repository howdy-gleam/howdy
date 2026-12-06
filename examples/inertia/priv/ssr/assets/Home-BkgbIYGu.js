import { j as jsxRuntimeExports, L as Layout } from "./Layout-B6EpYBU0.js";
import { r as reactExports, H as Head_default, a as router, D as Deferred_default } from "../app.js";
import "http";
import "node:cluster";
import "node:fs";
import "node:os";
import "node:path";
import "process";
import "util";
import "crypto";
import "async_hooks";
import "stream";
function Home({ greeting, server, stats }) {
  const [clicks, setClicks] = reactExports.useState(0);
  return /* @__PURE__ */ jsxRuntimeExports.jsxs(Layout, { title: greeting, children: [
    /* @__PURE__ */ jsxRuntimeExports.jsx(Head_default, { title: "Home" }),
    /* @__PURE__ */ jsxRuntimeExports.jsx("p", { children: "This page was rendered on the server, then React took it over in the browser." }),
    /* @__PURE__ */ jsxRuntimeExports.jsxs("button", { id: "clicks", onClick: () => setClicks(clicks + 1), children: [
      "Clicked ",
      clicks,
      " times"
    ] }),
    /* @__PURE__ */ jsxRuntimeExports.jsxs("p", { children: [
      /* @__PURE__ */ jsxRuntimeExports.jsx("span", { id: "server-name", children: server.name }),
      " has served this page",
      " ",
      /* @__PURE__ */ jsxRuntimeExports.jsx("span", { id: "visits", children: server.visits }),
      " times.",
      " ",
      /* @__PURE__ */ jsxRuntimeExports.jsx("button", { id: "recount", onClick: () => router.reload({ only: ["server.visits"] }), children: "Count again" })
    ] }),
    /* @__PURE__ */ jsxRuntimeExports.jsx(Deferred_default, { data: "stats", fallback: /* @__PURE__ */ jsxRuntimeExports.jsx("p", { id: "stats", children: "Counting contacts…" }), children: /* @__PURE__ */ jsxRuntimeExports.jsxs("p", { id: "stats", children: [
      stats?.contacts,
      " contacts saved"
    ] }) })
  ] });
}
export {
  Home as default
};
//# sourceMappingURL=Home-BkgbIYGu.js.map
