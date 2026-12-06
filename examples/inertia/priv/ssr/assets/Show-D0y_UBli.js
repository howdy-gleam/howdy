import { j as jsxRuntimeExports, L as Layout } from "./Layout-B6EpYBU0.js";
import { H as Head_default, a as router } from "../app.js";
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
const statuses = ["placed", "packed", "shipped"];
function Show({ id, status, you, viewers }) {
  const set = (status2) => router.post(`/orders/${id}/status`, { status: status2 }, { preserveScroll: true });
  return /* @__PURE__ */ jsxRuntimeExports.jsxs(Layout, { title: `Order ${id}`, children: [
    /* @__PURE__ */ jsxRuntimeExports.jsx(Head_default, { title: `Order ${id}` }),
    /* @__PURE__ */ jsxRuntimeExports.jsxs("p", { children: [
      "Status: ",
      /* @__PURE__ */ jsxRuntimeExports.jsx("output", { id: "status", children: status })
    ] }),
    /* @__PURE__ */ jsxRuntimeExports.jsx("p", { children: "Open this page in two tabs: a change in one shows in the other." }),
    statuses.map((s) => /* @__PURE__ */ jsxRuntimeExports.jsxs("button", { id: `set-${s}`, disabled: s === status, onClick: () => set(s), children: [
      "Mark ",
      s
    ] }, s)),
    /* @__PURE__ */ jsxRuntimeExports.jsxs("p", { children: [
      "Viewing now:",
      " ",
      /* @__PURE__ */ jsxRuntimeExports.jsx("output", { id: "viewers", children: viewers.map((viewer) => viewer.name === you ? `${viewer.name} (you)` : viewer.name).join(", ") })
    ] })
  ] });
}
export {
  Show as default
};
//# sourceMappingURL=Show-D0y_UBli.js.map
