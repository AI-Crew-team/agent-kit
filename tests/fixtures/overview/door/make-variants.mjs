// Writes one tour json per door variant of doors.json, each in its own folder under <out>, from a base tour json.
// "nokey" is the base without any door key (a tour run without --handoff).
// usage: node make-variants.mjs <base tour.json> <doors.json> <out dir>
import fs from "node:fs";
import { join } from "node:path";

const ARGS_SKIP = 2;
const ENCODING = "utf8";
const TOUR_FILE = "overview-1.json";
const NO_KEY = "nokey";

const [base, doors, out] = process.argv.slice(ARGS_SKIP);
const report = JSON.parse(fs.readFileSync(base, ENCODING));
const variants = JSON.parse(fs.readFileSync(doors, ENCODING));
const write = (name, r) => { fs.mkdirSync(join(out, name), { recursive: true }); fs.writeFileSync(join(out, name, TOUR_FILE), JSON.stringify(r)); };
for (const [name, door] of Object.entries(variants)) write(name, { ...report, door });
const nokey = { ...report }; delete nokey.door;
write(NO_KEY, nokey);
