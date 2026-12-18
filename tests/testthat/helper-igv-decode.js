// Decode bed text with the REAL bundled igv.js FeatureParser, no browser.
// igv.js 3.8.4 exports no parser API, so the bundle is eval'd in a vm with
// a minimal document stub (its top level builds style elements) and one
// appended line exports the internal FeatureParser class (minified `Xa`,
// located by its `setDecoder` method). All parsing code runs unmodified.
// require(this)(<path of igv.min.js>) -> decode(config, text), a Promise of
// the feature array.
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

   const marker = 'return UF});';
   const idx = src.lastIndexOf(marker);
   if (idx < 0) throw new Error('export anchor not found in igv bundle');
   src = src.slice(0, idx) + 'UF.__FeatureParser=' + className + ';' +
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
   return sandbox.module.exports.__FeatureParser;
}

async function decode(FeatureParser, config, text) {
   // igv.js line readers drop the "\r" of a CRLF ending, as written on Windows
   const lines = text.split('\n').map(l => l.endsWith('\r') ? l.slice(0, -1) : l);
   let i = 0;
   const reader = {
      nextLine: async () => i < lines.length ? lines[i++] : undefined
   };
   const parser = new FeatureParser(config);
   await parser.parseHeader(reader);
   i = 0;
   return parser.parseFeatures(reader);
}

module.exports = (igvPath) => {
   const FeatureParser = loadParser(igvPath);
   return (config, text) => decode(FeatureParser, config, text);
};
