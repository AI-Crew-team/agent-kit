import noLiteralValues from "./no-literal-values.js";

const PLUGIN_NAME = "house";

export default {
  meta: { name: PLUGIN_NAME },
  rules: { "no-literal-values": noLiteralValues },
};
