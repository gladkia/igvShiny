// Decode bed text with the REAL bundled igv.js FeatureParser, no browser.
// igv.js 3.8.4 exports no parser API, so the bundle is eval'd in a vm with
// a minimal document stub (its top level builds style elements) and one
// appended line exports the internal FeatureParser class (minified `Xa`,
// located by its `setDecoder` method). All parsing code runs unmodified.
// require(this)(<path of igv.min.js>) -> decode(config, text), a Promise of
// the feature array. The gwas format goes to igv.js's own gwas parser.
// .visible(features, chr) counts what the igv.js interval index returns for
// the whole chromosome: features parsed but missing there are never drawn.
// Command line: node helper-igv-decode.js <igv.min.js> <config json> <file>
// prints {features, visible}, visible being the count on chr1.
const fs = require('fs');
const vm = require('vm');

function loadParser(igvPath) {
   let src = fs.readFileSync(igvPath, 'utf8');

   // find the FeatureParser class by its distinctive setDecoder switch
   const anchor = src.indexOf('setDecoder(t){switch(t){case"broadpeak"');
   if (anchor < 0) throw new Error('FeatureParser not found in igv bundle');
   const classStart = src.lastIndexOf('class ', anchor);
   const className = src.slice(classStart + 6, src.indexOf('{', classStart))
      .trim();

   // the gwas parser and the feature index, found by strings only they hold
   const classWith = (text) => {
      const at = src.indexOf(text);
      if (at < 0) throw new Error(text + ' not found in igv bundle');
      const start = src.lastIndexOf('class ', at) + 6;
      return src.slice(start, src.indexOf('{', start)).trim();
   };
   const gwasName = classWith('must define chrCol, posCol, and valueCol');
   const cacheName = classWith('buildTreeMap(t){');

   const marker = 'return UF});';
   const idx = src.lastIndexOf(marker);
   if (idx < 0) throw new Error('export anchor not found in igv bundle');
   src = src.slice(0, idx) + 'UF.__FeatureParser=' + className + ';' +
      'UF.__GwasParser=' + gwasName + ';' +
      'UF.__FeatureCache=' + cacheName + ';' +
      src.slice(idx);

   const el = () => ({
      style: {}, appendChild() {}, addEventListener() {}, insertBefore() {},
      firstElementChild: { appendChild() {} }, childNodes: [],
      classList: { add() {} }, setAttribute() {}
   });
   const sandbox = {
      console, setTimeout, clearTimeout, TextDecoder, TextEncoder, URL,
      module: { exports: {} }, exports: {},
      document: {
         createElement: el, documentElement: el(), styleSheets: [],
         addEventListener() {}, getElementsByTagName: () => [],
         body: el(), head: el()
      }
   };
   sandbox.window = sandbox;
   sandbox.globalThis = sandbox;
   vm.createContext(sandbox);
   vm.runInContext(src, sandbox);
   return sandbox.module.exports;
}

async function decode(igv, config, text) {
   // igv.js line readers drop the "\r" of a CRLF ending, as written on Windows
   const lines = text.split('\n').map(l => l.endsWith('\r') ? l.slice(0, -1) : l);
   let i = 0;
   const reader = {
      nextLine: () => i < lines.length ? lines[i++] : undefined
   };
   const Parser = config.format === 'gwas' ? igv.__GwasParser
                                           : igv.__FeatureParser;
   const parser = new Parser(config);
   await parser.parseHeader(reader);
   i = 0;
   return parser.parseFeatures(reader);
}

module.exports = (igvPath) => {
   const igv = loadParser(igvPath);
   const run = (config, text) => decode(igv, config, text);
   run.visible = (features, chr) =>
      new igv.__FeatureCache(features).queryFeatures(chr, 0, 1e9).length;
   return run;
};

if (require.main === module) {
   const run = module.exports(process.argv[2]);
   run(JSON.parse(process.argv[3]), fs.readFileSync(process.argv[4], 'utf8'))
      .then((features) => console.log(JSON.stringify({
         features,
         visible: run.visible(features, 'chr1')
      })));
}
