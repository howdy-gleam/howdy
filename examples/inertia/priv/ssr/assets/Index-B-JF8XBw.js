import { j as jsxRuntimeExports, L as Layout } from "./Layout-B6EpYBU0.js";
import { H as Head_default, L as Link_default } from "../app.js";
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
function Index({ contacts }) {
  return /* @__PURE__ */ jsxRuntimeExports.jsxs(Layout, { title: "Contacts", children: [
    /* @__PURE__ */ jsxRuntimeExports.jsx(Head_default, { title: "Contacts" }),
    /* @__PURE__ */ jsxRuntimeExports.jsx("ul", { id: "contacts", children: contacts.map((c, i) => /* @__PURE__ */ jsxRuntimeExports.jsxs("li", { children: [
      c.name,
      " <",
      c.email,
      ">"
    ] }, i)) }),
    /* @__PURE__ */ jsxRuntimeExports.jsx(Link_default, { href: "/contacts/new", children: "New contact" })
  ] });
}
export {
  Index as default
};
//# sourceMappingURL=Index-B-JF8XBw.js.map
