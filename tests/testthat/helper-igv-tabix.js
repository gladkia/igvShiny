// Drive the REAL bundled igv.js tabix feature path offline, no browser.
// The feature-source class (minified `Zc` in 3.8.4, located by its
// loadFeaturesWithIndex method) is exported by one appended line, as in
// helper-igv-decode.js. XMLHttpRequest is stubbed over the fixture files
// with proper 206 Range semantics, mimicking serveLocalFile()'s handler;
// the urls carry the session/<token>/dataobj/<name>?w=...&nonce=... shape
// that handler is reached under.
//
// node helper-igv-tabix.js <igv.min.js> <bgzipped.gff3> <tbi>
// prints JSON: indexed, tabix, features (chr/start/end/name), dataRequests,
// allDataRanged.
const fs = require('fs');
const vm = require('vm');

function run(igvPath, dataPath, indexPath) {
   let src = fs.readFileSync(igvPath, 'utf8');
   const anchor = src.indexOf('async loadFeaturesWithIndex(');
   if (anchor < 0) throw new Error('feature source not found in igv bundle');
   const classStart = src.lastIndexOf('class ', anchor);
   const className = src.slice(classStart + 6, src.indexOf('{', classStart))
      .trim();
   const marker = 'return UF});';
   const idx = src.lastIndexOf(marker);
   if (idx < 0) throw new Error('export anchor not found in igv bundle');
   src = src.slice(0, idx) + 'UF.__FeatureSource=' + className + ';' +
      src.slice(idx);

   const el = () => ({
      style: {}, appendChild() {}, addEventListener() {}, insertBefore() {},
      firstElementChild: { appendChild() {} }, childNodes: [],
      classList: { add() {} }, setAttribute() {}
   });

   const dataURL =
      'http://127.0.0.1:1234/session/tok/dataobj/genes.gff3.gz?w=0&nonce=1';
   const indexURL =
      'http://127.0.0.1:1234/session/tok/dataobj/genes.gff3.gz.tbi?w=0&nonce=2';
   const files = {};
   files[dataURL] = fs.readFileSync(dataPath);
   files[indexURL] = fs.readFileSync(indexPath);
   const requests = [];

   function makeXHR() {
      return {
         status: 0, responseType: '', response: null, _headers: {},
         open(method, url) { this._url = url; },
         setRequestHeader(k, v) { this._headers[k] = v; },
         getResponseHeader() { return null; },
         abort() {},
         send() {
            const buf = files[this._url];
            const range = this._headers['Range'] || null;
            if (buf) requests.push({ url: this._url, range: range });
            if (!buf) {
               // igv.js probes a remote url-mappings table on first load;
               // offline it must simply 404, which igv.js tolerates
               this.status = 404;
               this.onload();
               return;
            }
            let body = buf, status = 200;
            if (range) {
               const m = /^bytes=(\d+)-(\d*)$/.exec(range);
               const start = parseInt(m[1], 10);
               const end = m[2]
                  ? Math.min(parseInt(m[2], 10), buf.length - 1)
                  : buf.length - 1;
               body = buf.subarray(start, end + 1);
               status = 206;
            }
            this.status = status;
            this.response = this.responseType === 'arraybuffer'
               ? body.buffer.slice(body.byteOffset,
                                   body.byteOffset + body.byteLength)
               : body.toString('utf8');
            this.onload();
         }
      };
   }

   const sandbox = {
      // igv.js probes a remote url-mappings table on first load and logs
      // the offline failure; keep it off stdout, which carries the JSON
      console: { log() {}, warn() {}, error() {} },
      setTimeout, clearTimeout, TextDecoder, TextEncoder, URL,
      XMLHttpRequest: makeXHR,
      File: class File {},
      alert: (m) => { throw new Error('unexpected alert: ' + m); },
      atob: (t) => Buffer.from(t, 'base64').toString('binary'),
      module: { exports: {} }, exports: {},
      document: {
         createElement: el, documentElement: el(), styleSheets: [],
         addEventListener() {}, getElementsByTagName: () => [],
         body: el(), head: el()
      },
      navigator: { userAgent: 'node' }
   };
   sandbox.window = sandbox;
   sandbox.globalThis = sandbox;
   vm.createContext(sandbox);
   vm.runInContext(src, sandbox);
   const FeatureSource = sandbox.module.exports.__FeatureSource;

   const config = {
      type: 'annotation', format: 'gff3', name: 'GENES',
      url: dataURL, indexURL: indexURL
   };
   const source = new FeatureSource(config, {});
   return source.readFeatures('chr1', 4900, 5300).then((feats) => {
      const dataRequests = requests.filter((r) => r.url === dataURL);
      return {
         indexed: source.indexed === true,
         tabix: source.index.tabix === true,
         features: feats.map((f) => ({
            chr: f.chr, start: f.start, end: f.end,
            name: f.getAttributeValue('Name')
         })),
         dataRequests: dataRequests.length,
         allDataRanged: dataRequests.length > 0 &&
            dataRequests.every((r) => r.range !== null)
      };
   });
}

if (require.main === module) {
   run(process.argv[2], process.argv[3], process.argv[4])
      .then((res) => {
         process.stdout.write(JSON.stringify(res, null, 2) + '\n');
      })
      .catch((err) => {
         process.stderr.write(String(err && err.stack ? err.stack : err) +
                              '\n');
         process.exit(1);
      });
}

module.exports = { run };
