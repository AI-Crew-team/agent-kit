// Fake Vue compiler for the scaffold suites, which download nothing: no .vue file has a template, so there is no finding.
module.exports = {
  parse: () => ({ descriptor: { template: null }, errors: [] }),
  babelParse: () => ({}),
};
