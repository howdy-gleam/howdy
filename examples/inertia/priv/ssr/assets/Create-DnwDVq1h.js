import { j as jsxRuntimeExports, L as Layout } from "./Layout-B6EpYBU0.js";
import { u as useForm, H as Head_default } from "../app.js";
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
function Create() {
  const form = useForm("post", "/contacts", { name: "", email: "" });
  const submit = (event) => {
    event.preventDefault();
    form.submit();
  };
  return /* @__PURE__ */ jsxRuntimeExports.jsxs(Layout, { title: "New contact", children: [
    /* @__PURE__ */ jsxRuntimeExports.jsx(Head_default, { title: "New contact" }),
    /* @__PURE__ */ jsxRuntimeExports.jsxs("form", { onSubmit: submit, children: [
      /* @__PURE__ */ jsxRuntimeExports.jsxs("label", { children: [
        "Name",
        " ",
        /* @__PURE__ */ jsxRuntimeExports.jsx(
          "input",
          {
            id: "name",
            value: form.data.name,
            onChange: (e) => form.setData("name", e.target.value),
            onBlur: () => form.validate("name")
          }
        )
      ] }),
      form.errors.name && /* @__PURE__ */ jsxRuntimeExports.jsx("p", { id: "name-error", children: form.errors.name }),
      /* @__PURE__ */ jsxRuntimeExports.jsxs("label", { children: [
        "Email",
        " ",
        /* @__PURE__ */ jsxRuntimeExports.jsx(
          "input",
          {
            id: "email",
            value: form.data.email,
            onChange: (e) => form.setData("email", e.target.value),
            onBlur: () => form.validate("email")
          }
        )
      ] }),
      form.errors.email && /* @__PURE__ */ jsxRuntimeExports.jsx("p", { id: "email-error", children: form.errors.email }),
      form.valid("email") && /* @__PURE__ */ jsxRuntimeExports.jsx("p", { id: "email-ok", children: "Looks good" }),
      /* @__PURE__ */ jsxRuntimeExports.jsx("button", { id: "save", type: "submit", disabled: form.processing, children: "Save" })
    ] })
  ] });
}
export {
  Create as default
};
//# sourceMappingURL=Create-DnwDVq1h.js.map
