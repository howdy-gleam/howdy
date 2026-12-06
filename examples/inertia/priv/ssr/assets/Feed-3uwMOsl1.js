import { j as jsxRuntimeExports, L as Layout } from "./Layout-B6EpYBU0.js";
import { H as Head_default, I as InfiniteScroll_default } from "../app.js";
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
function Feed({ posts }) {
  return /* @__PURE__ */ jsxRuntimeExports.jsxs(Layout, { title: "Feed", children: [
    /* @__PURE__ */ jsxRuntimeExports.jsx(Head_default, { title: "Feed" }),
    /* @__PURE__ */ jsxRuntimeExports.jsx(InfiniteScroll_default, { data: "posts", loading: /* @__PURE__ */ jsxRuntimeExports.jsx("p", { children: "Loading more…" }), children: posts.data.map((post) => /* @__PURE__ */ jsxRuntimeExports.jsx("article", { className: "post", style: { minHeight: 80 }, children: post.title }, post.id)) })
  ] });
}
export {
  Feed as default
};
//# sourceMappingURL=Feed-3uwMOsl1.js.map
