import { j as jsxRuntimeExports, L as Layout } from "./Layout-B6EpYBU0.js";
import { H as Head_default } from "../app.js";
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
const titles = {
  403: "Not allowed",
  404: "Page not found",
  429: "Too many requests",
  500: "Something went wrong",
  503: "Back soon"
};
function Error({ status }) {
  const title = titles[status] ?? "Something went wrong";
  return /* @__PURE__ */ jsxRuntimeExports.jsxs(Layout, { title, children: [
    /* @__PURE__ */ jsxRuntimeExports.jsx(Head_default, { title }),
    /* @__PURE__ */ jsxRuntimeExports.jsxs("p", { id: "status", children: [
      "Error ",
      status
    ] })
  ] });
}
export {
  Error as default
};
//# sourceMappingURL=Error-BPu1fjVA.js.map
