// The words of a message are a constant with a {name} where a value goes.

const PLACEHOLDER = /\{(\w+)\}/g;

// one pass: a value that holds braces is printed as it is
export const fill = (template, values) => template.replace(PLACEHOLDER, (_, name) => values[name]);
