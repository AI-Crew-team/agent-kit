// Is a constant named after its own value (`n10 = 10`, `port8080 = 8080`, `ten = 10`)?
const SMALL = Object.freeze([
  "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen",
  "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
]);
const TENS = Object.freeze(["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]);
const TEN = 10;
const TEENS = 20;
const HUNDRED = 100;
const THOUSAND = 1000;
const MILLION = 1000000;
const WORD_HUNDRED = "hundred";
const WORD_THOUSAND = "thousand";
const EMPTY = "";
const UNDERSCORES = /_/g;
const ENDS_IN_DIGIT = /\d$/;

// The English spelling of a number as a name would hold it, such as "twentyfive".
function words(n) {
  if (!Number.isInteger(n) || n < 0 || n >= MILLION) return EMPTY;
  if (n < TEENS) return SMALL[n];
  const rest = (step) => (n % step ? words(n % step) : EMPTY);
  if (n < HUNDRED) return TENS[Math.floor(n / TEN)] + rest(TEN);
  if (n < THOUSAND) return SMALL[Math.floor(n / HUNDRED)] + WORD_HUNDRED + rest(HUNDRED);
  return words(Math.floor(n / THOUSAND)) + WORD_THOUSAND + rest(THOUSAND);
}

export function namedAfter(name, value) {
  const digits = String(value);
  if (name.endsWith(digits)) return !ENDS_IN_DIGIT.test(name.slice(0, -digits.length));
  const spelled = name.replace(UNDERSCORES, EMPTY).toLowerCase();
  if ((value === HUNDRED && spelled === WORD_HUNDRED) || (value === THOUSAND && spelled === WORD_THOUSAND)) return true;
  return spelled !== EMPTY && spelled === words(value);
}
