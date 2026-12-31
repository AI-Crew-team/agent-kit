// Which tracked files are source, in which language, and which are left out of everything: generated files, dependency
// folders and layout.exclude.
import { ExcludeKind } from "./settings.mjs";
import { nameOf, parentOf, segmentsOf, within } from "./tree.mjs";
import { ENCODING, LINE_END, WORD_GAP } from "./shared/names.mjs";

export const Language = Object.freeze({
  TYPESCRIPT: "typescript", JAVASCRIPT: "javascript", VUE: "vue", ASTRO: "astro", SVELTE: "svelte", CSS: "css",
  HTML: "html", GO: "go", SWIFT: "swift", KOTLIN: "kotlin", JAVA: "java", CSHARP: "csharp", XAML: "xaml", RUST: "rust",
  PYTHON: "python", RUBY: "ruby", PERL: "perl", SHELL: "shell", POWERSHELL: "powershell", SQL: "sql",
  GRAPHQL: "graphql", PROTOBUF: "protobuf", C: "c", CPP: "cpp", OBJECTIVE_C: "objective-c", VALA: "vala",
  DART: "dart", PHP: "php", LUA: "lua", BLUEPRINT: "blueprint",
});

const EXTENSIONS = Object.freeze({
  [Language.TYPESCRIPT]: "ts tsx mts cts",
  [Language.JAVASCRIPT]: "js jsx mjs cjs",
  [Language.VUE]: "vue",
  [Language.ASTRO]: "astro",
  [Language.SVELTE]: "svelte",
  [Language.CSS]: "css scss sass less",
  [Language.HTML]: "html htm",
  [Language.GO]: "go",
  [Language.SWIFT]: "swift",
  [Language.KOTLIN]: "kt kts",
  [Language.JAVA]: "java",
  [Language.CSHARP]: "cs",
  [Language.XAML]: "xaml",
  [Language.RUST]: "rs",
  [Language.PYTHON]: "py pyi",
  [Language.RUBY]: "rb",
  [Language.PERL]: "pl pm",
  [Language.SHELL]: "sh bash zsh fish",
  [Language.POWERSHELL]: "ps1 psm1 psd1",
  [Language.SQL]: "sql",
  [Language.GRAPHQL]: "graphql gql",
  [Language.PROTOBUF]: "proto",
  [Language.C]: "c h",
  [Language.CPP]: "cpp cc cxx hpp hh",
  [Language.OBJECTIVE_C]: "m mm",
  [Language.VALA]: "vala vapi",
  [Language.DART]: "dart",
  [Language.PHP]: "php",
  [Language.LUA]: "lua",
  [Language.BLUEPRINT]: "blp",
});
const BY_EXTENSION = new Map(Object.entries(EXTENSIONS).flatMap(([language, all]) => all.split(WORD_GAP).map((ext) => [ext, language])));
// names that are data, text or images: never source, and their contents are not read
const DATA_EXTENSIONS = new Set(
  "json jsonc json5 yaml yml toml md mdx txt csv tsv xml png jpg jpeg gif webp avif svg ico icns pdf woff woff2 ttf otf mp3 mp4 webm wav zip gz lock sum mod snap".split(WORD_GAP),
);
const INTERPRETERS = [
  [/^(node|deno|bun)$/, Language.JAVASCRIPT],
  [/^(ts-node|tsx)$/, Language.TYPESCRIPT],
  [/^python[\d.]*$/, Language.PYTHON],
  [/^ruby$/, Language.RUBY],
  [/^perl$/, Language.PERL],
  [/^pwsh$/, Language.POWERSHELL],
  [/^swift$/, Language.SWIFT],
  [/^lua[\d.]*$/, Language.LUA],
  [/^php$/, Language.PHP],
];
const SHEBANG = "#!";
const ENV = "env";
const WORDS = /\s+/;
const ENV_ARGUMENT = /^-|=/;
const DOT = ".";
const HEADER_BYTES = 8192;
const HEADER_LINES = 10;
const GENERATED = [/Code generated\b.*DO NOT EDIT/, /@generated\b/, /automatically generated and should not be edited/i];
// what gqlgen (layout: follow-schema) writes above resolver files that hold hand-written bodies. Its newest versions break
// the sentence after "resolver", older ones after "implementations"
const RESOLVER_HEADER = /^\s*\/\/ This file will be automatically regenerated based on the schema, any resolver\b/;
const RESOLVER_NAME = /\.resolvers\.go$/;
const GENERATED_NAME = /\.g(\.i)?\.cs$/;
const DEPENDENCY_FOLDERS = new Set(["node_modules", ".venv"]);
const VENDOR = "vendor";
const VENDOR_LIST = "modules.txt";

function extensionOf(path) {
  const name = nameOf(path);
  const dot = name.lastIndexOf(DOT);
  return dot > 0 ? name.slice(dot + 1).toLowerCase() : "";
}

// the language a shebang line names; an interpreter the list lacks still makes a script
function shebangLanguage(content) {
  if (!content.subarray(0, SHEBANG.length).equals(Buffer.from(SHEBANG))) return null;
  const line = content.toString(ENCODING, SHEBANG.length, HEADER_BYTES).split(LINE_END, 1)[0].trim();
  const words = line.split(WORDS);
  let program = nameOf(words.shift() ?? "");
  if (program === ENV) program = nameOf(words.find((word) => !ENV_ARGUMENT.test(word)) ?? "");
  return INTERPRETERS.find(([pattern]) => pattern.test(program))?.[1] ?? Language.SHELL;
}

const headerOf = (content) => content.toString(ENCODING, 0, HEADER_BYTES).split(LINE_END, HEADER_LINES);

function isGenerated(path, content) {
  return GENERATED_NAME.test(path) || headerOf(content).some((line) => GENERATED.some((marker) => marker.test(line)));
}

// gqlgen chose the file and its folder, a person wrote the bodies: source like any other, but not counted for size
const isLaidOut = (path, content) => RESOLVER_NAME.test(path) && headerOf(content).some((line) => RESOLVER_HEADER.test(line));

// node_modules, .venv, and a Go vendor folder that lists its modules
function dependencyFilter(entries) {
  const vendors = new Set(
    entries.map((entry) => entry.path)
      .filter((path) => nameOf(path) === VENDOR_LIST && nameOf(parentOf(path)) === VENDOR)
      .map(parentOf),
  );
  return (path) => segmentsOf(parentOf(path)).some((segment) => DEPENDENCY_FOLDERS.has(segment))
    || [...vendors].some((vendor) => within(path, vendor));
}

// snapshot: the entries of the index or of a commit, with their contents on demand.
// Returns the source files, the other tracked files, the programs each exclusion hides, and the unclassified files.
export function classify(snapshot, exclude) {
  const inDependencies = dependencyFilter(snapshot.entries);
  const tracked = snapshot.entries.filter((entry) => !inDependencies(entry.path));
  const exclusionOf = (path) => exclude.find((entry) => within(path, entry.path));
  const needsContent = (entry) => !DATA_EXTENSIONS.has(extensionOf(entry.path)) && exclusionOf(entry.path)?.kind !== ExcludeKind.VENDORED;
  const contents = snapshot.read(tracked.filter(needsContent).map((entry) => entry.sha));
  const sources = [];
  const kept = [];
  const hidden = new Map();
  const unclassified = [];
  for (const entry of tracked) {
    const content = contents.get(entry.sha);
    const exclusion = exclusionOf(entry.path);
    if (exclusion) {
      const program = entry.executable || (content !== undefined && shebangLanguage(content) !== null);
      if (program && exclusion.kind !== ExcludeKind.VENDORED) hidden.set(exclusion.path, [...(hidden.get(exclusion.path) ?? []), entry.path]);
      continue;
    }
    kept.push(entry.path);
    const extension = extensionOf(entry.path);
    let language = BY_EXTENSION.get(extension);
    if (!language && content !== undefined) {
      language = shebangLanguage(content);
      if (!language && !extension && entry.executable) unclassified.push(entry.path);
    }
    if (language && !(content && isGenerated(entry.path, content))) {
      sources.push({ path: entry.path, language, laidOut: Boolean(content && isLaidOut(entry.path, content)) });
    }
  }
  return { sources, kept, hidden, unclassified };
}
