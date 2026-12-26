// Headless Node.js harness for exercising inst/htmlwidgets/igvShiny.js runtime behavior
// Evaluates widget factory against stubbed Shiny, igv, and DOM environments.

const fs = require('fs');

function runHarness(jsPath, scenario) {
   const src = fs.readFileSync(jsPath, 'utf8');
   const handlers = {};
   const inputs = [];
   const removed = [];
   const loaded = [];
   const configs = [];
   const warnings = [];
   const errors = [];
   let factory;
   let pend = [];

   // Minimal mock DOM element with basic child and querySelector support
   function makeElement(id) {
      const children = [];
      const nodesByClass = {};
      return {
         id: id,
         shadowRoot: null,
         style: {},
         className: '',
         get firstChild() { return children[0] || null; },
         removeChild(child) {
            const idx = children.indexOf(child);
            if (idx !== -1) children.splice(idx, 1);
            else children.shift();
         },
         appendChild(child) { children.push(child); },
         get children() { return children; },
         set innerHTML(html) {
            this._html = html;
            const matches = html.matchAll(/class=['"]([^'"]+)['"]/g);
            for (const m of matches) {
               for (const cls of m[1].split(/\s+/)) {
                  if (!nodesByClass[cls]) {
                     nodesByClass[cls] = { className: cls, textContent: '' };
                  }
               }
            }
         },
         get innerHTML() {
            return this._html || '';
         },
         querySelector(sel) {
            const cls = sel.replace(/^\./, '');
            return nodesByClass[cls] || null;
         }
      };
   }

   const el = makeElement('igv1');

   global.window = global;
   global.console = Object.assign({}, console, {
      log: () => {},
      warn: (...args) => { warnings.push(args.map(String).join(' ')); },
      error: (...args) => { errors.push(args.map(String).join(' ')); }
   });
   global.$ = () => ({ children: () => ({ remove() {} }) });
   global.document = {
      getElementById: (id) => (id === 'igv1' ? el : null),
      createElement: (tag) => {
         const node = makeElement('');
         node.tagName = tag.toUpperCase();
         return node;
      }
   };
   global.Shiny = {
      addCustomMessageHandler: (n, f) => {
         handlers[n] = f;
         // igvR's shim replays messages buffered before registration at once
         if (scenario === 'early-region-request' && n === 'getGenomicRegion') {
            f({ elementID: 'igv1', requestId: 1 });
         }
      },
      setInputValue: (k, v) => { inputs.push({ key: k, value: v }); }
   };
   global.HTMLWidgets = {
      widget: (w) => { factory = w.factory; },
      shinyMode: true
   };
   global.igv = {
      createBrowser: () => new Promise((res, rej) => pend.push({ res, rej })),
      removeBrowser: (b) => removed.push(b.g || b)
   };

   const mkBrowser = (g) => {
      const b = {
         g,
         loadTrack: (c) => { configs.push(c); loaded.push(g + ':' + c.name); },
         // keep the registered event handlers so scenarios can fire them
         // (igv.js calls the first trackclick handler and uses its return)
         handlers: {},
         on: (name, fn) => { b.handlers[name] = fn; },
         trackViews: []
      };
      return b;
   };

   eval(src);

   const w = factory(el, 500, 300);
   const opts = (g) => ({
      genomeName: g,
      stockGenome: true,
      dataMode: 'stock',
      initialLocus: 'chr1',
      moduleNS: '',
      tracks: []
   });
   const tick = () => new Promise((r) => setTimeout(r, 0));

   return (async () => {
      const results = {};

      if (!scenario || scenario === 'stale-render') {
         // Scenario 1: Stale render disposal
         w.renderValue(opts('a'));
         w.renderValue(opts('b'));
         pend[0].res({ g: 'a', on() {} });
         pend[1].res({ g: 'b', on() {} });
         await tick();
         results.staleRender = {
            removed: removed.slice(),
            activeBrowser: el.igvBrowser ? el.igvBrowser.g : null
         };
      }

      if (!scenario || scenario === 'queue-rerender') {
         // Scenario 2: Queued calls for superseded render are discarded, new ones kept
         loaded.length = 0;
         pend.length = 0;
         w.renderValue(opts('hg38'));
         handlers.loadBedGraphTrack({ elementID: 'igv1', trackName: 'forHg38', tbl: {} });
         w.renderValue(opts('mm10'));
         handlers.loadBedGraphTrack({ elementID: 'igv1', trackName: 'forMm10', tbl: {} });
         pend[1].res(mkBrowser('mm10'));
         await tick();
         results.queueRerender = {
            loaded: loaded.slice()
         };
      }

      if (!scenario || scenario === 'queue-fail') {
         // Scenario 3: Calls after createBrowser failure are dropped immediately, not queued
         loaded.length = 0;
         pend.length = 0;
         w.renderValue(opts('hg38'));
         pend[0].rej(new Error('host down'));
         await tick();
         handlers.loadBedGraphTrack({ elementID: 'igv1', trackName: 'afterFail', tbl: {} });
         const pendingAfterFail = typeof igvPendingMessages !== 'undefined' && igvPendingMessages['igv1']
            ? igvPendingMessages['igv1'].length
            : 0;
         w.renderValue(opts('mm10'));
         pend[1].res(mkBrowser('mm10'));
         await tick();
         results.queueFail = {
            pendingAfterFail: pendingAfterFail,
            loaded: loaded.slice()
         };
      }

      if (!scenario || scenario === 'queue-startup') {
         // Scenario 4: Early calls before the first renderValue are preserved (#185)
         const elFresh = makeElement('igv2');
         const prevGetEl = global.document.getElementById;
         global.document.getElementById = (id) => (id === 'igv2' ? elFresh : prevGetEl(id));
         const wFresh = factory(elFresh, 500, 300);
         pend.length = 0;
         loaded.length = 0;

         handlers.loadBedGraphTrack({ elementID: 'igv2', trackName: 'earlyStartup', tbl: {} });
         wFresh.renderValue(opts('ribo'));
         pend[0].res(mkBrowser('ribo'));
         await tick();
         results.queueStartup = {
            loaded: loaded.slice()
         };
         global.document.getElementById = prevGetEl;
      }

      if (!scenario || scenario === 'stale-rejection') {
         pend.length = 0;
         loaded.length = 0;
         inputs.length = 0;
         w.renderValue(opts('hg38'));
         w.renderValue(opts('mm10'));
         pend[1].res(mkBrowser('mm10'));
         await tick();
         pend[0].rej(new Error('superseded genome failed'));
         await tick();
         handlers.loadBedGraphTrack({ elementID: 'igv1', trackName: 'afterOldError', tbl: {} });
         results.staleRejection = {
            status: el.igvStatus,
            activeBrowser: el.igvBrowser ? el.igvBrowser.g : null,
            loaded: loaded.slice(),
            hasBanner: !!el.firstChild,
            errorEvents: inputs.filter((i) => i.key === 'igvError')
         };
      }

      if (!scenario || scenario === 'widget-replacement') {
         results.widgetReplacement = [];
         for (const outcome of ['resolve', 'reject']) {
            for (const oldFirst of [true, false]) {
               pend.length = 0;
               loaded.length = 0;
               removed.length = 0;
               inputs.length = 0;
               const id = 'replacement';
               let currentEl = makeElement(id);
               const prevGetEl = global.document.getElementById;
               global.document.getElementById = (key) => key === id ? currentEl : prevGetEl(key);
               const oldWidget = factory(currentEl, 500, 300);
               oldWidget.renderValue(opts('hg38'));
               handlers.loadBedGraphTrack({ elementID: id, trackName: 'forHg38', tbl: {} });

               // A new DOM element means a new htmlwidgets factory, even with the same output ID.
               currentEl = makeElement(id);
               const newWidget = factory(currentEl, 500, 300);
               handlers.loadBedGraphTrack({ elementID: id, trackName: 'replacementStartup', tbl: {} });
               newWidget.renderValue(opts('mm10'));
               handlers.loadBedGraphTrack({ elementID: id, trackName: 'forMm10', tbl: {} });

               const finishOld = () => outcome === 'resolve'
                  ? pend[0].res(mkBrowser('hg38'))
                  : pend[0].rej(new Error('removed genome failed'));
               if (oldFirst) {
                  finishOld();
                  await tick();
               }
               pend[1].res(mkBrowser('mm10'));
               await tick();
               if (!oldFirst) {
                  finishOld();
                  await tick();
               }
               handlers.loadBedGraphTrack({ elementID: id, trackName: 'afterOld', tbl: {} });
               results.widgetReplacement.push({
                  outcome, oldFirst,
                  status: currentEl.igvStatus,
                  activeBrowser: currentEl.igvBrowser ? currentEl.igvBrowser.g : null,
                  loaded: loaded.slice(),
                  removed: removed.slice(),
                  hasBanner: !!currentEl.firstChild,
                  readyEvents: inputs.filter((i) => i.key === 'igvReady').map((i) => i.value),
                  errorEvents: inputs.filter((i) => i.key === 'igvError')
               });
               global.document.getElementById = prevGetEl;
            }
         }
      }

      if (!scenario || scenario === 'startup-without-container') {
         pend.length = 0;
         loaded.length = 0;
         const id = 'notYetMounted';
         handlers.loadBedGraphTrack({ elementID: id, trackName: 'beforeContainer', tbl: {} });
         const mounted = makeElement(id);
         const prevGetEl = global.document.getElementById;
         global.document.getElementById = (key) => key === id ? mounted : prevGetEl(key);
         factory(mounted, 500, 300).renderValue(opts('ribo'));
         pend[0].res(mkBrowser('ribo'));
         await tick();
         results.startupWithoutContainer = { loaded: loaded.slice() };
         global.document.getElementById = prevGetEl;
      }

      if (!scenario || scenario === 'banner-escaping') {
         // Scenario 5: Error banner escapes special chars and emits igvError
         const elErr = makeElement('igv3');
         const prevGetEl = global.document.getElementById;
         global.document.getElementById = (id) => (id === 'igv3' ? elErr : prevGetEl(id));
         const wErr = factory(elErr, 500, 300);
         pend.length = 0;
         inputs.length = 0;

         wErr.renderValue({
            genomeName: "<script>alert('genome')</script>",
            stockGenome: true,
            dataMode: 'stock',
            initialLocus: 'chr1',
            moduleNS: '',
            tracks: []
         });
         pend[0].rej(new Error("<img src=x onerror=alert('err')>"));
         await tick();

         const banner = elErr.firstChild;
         const genomeNode = banner && banner.querySelector ? banner.querySelector('.igvshiny-genome-name') : null;
         const detailNode = banner && banner.querySelector ? banner.querySelector('.igvshiny-error-detail') : null;

         results.bannerEscaping = {
            hasBanner: !!banner,
            templateHTML: banner ? banner.innerHTML : null,
            genomeText: genomeNode ? genomeNode.textContent : null,
            detailText: detailNode ? detailNode.textContent : null,
            errorEvents: inputs.filter((i) => i.key === 'igvError').map((i) => i.value)
         };
         global.document.getElementById = prevGetEl;
      }

      if (scenario === 'bedpe-handler') {
         // Only on request: the bedpe handler builds an igv.js interact track
         global.location = { href: 'http://127.0.0.1:1234/?x=1' };
         pend.length = 0;
         configs.length = 0;
         w.renderValue(opts('hg38'));
         pend[0].res(mkBrowser('hg38'));
         await tick();
         handlers.loadBedpeTrackFromFile({
            elementID: 'igv1', trackName: 'loops',
            bedpeFilepath: 'tracks/a.bedpe', color: 'red', trackHeight: 70
         });
         results.bedpeHandler = configs.slice();
      }

      if (scenario === 'annotation-slots') {
         // Only on request: annotation Track slots reach the igv.js config
         global.location = { href: 'http://127.0.0.1:1234/?x=1' };
         pend.length = 0;
         configs.length = 0;
         w.renderValue(opts('hg38'));
         pend[0].res(mkBrowser('hg38'));
         await tick();
         const bed = { elementID: 'igv1', bedFilepath: 'tracks/a.bed',
                       color: 'red', trackHeight: 50 };
         handlers.loadBedTrackFromFile(Object.assign({}, bed, {
            trackName: 'slots', displayMode: 'COLLAPSED',
            expandedRowHeight: 31, squishedRowHeight: 11, maxRows: 7,
            searchable: true, visibilityWindow: 5000
         }));
         handlers.loadBedTrackFromFile(Object.assign({}, bed, {
            trackName: 'plain'
         }));
         handlers.loadBedGraphTrack({
            elementID: 'igv1', trackName: 'quant', tbl: {},
            visibilityWindow: 7000, autoscale: false, min: 80, max: 100,
            autoscaleGroup: -1
         });
         handlers.loadBedGraphTrack({
            elementID: 'igv1', trackName: 'grouped', tbl: {},
            autoscaleGroup: 2
         });
         results.annotationSlots = configs.slice();
      }

      if (scenario === 'variant-slots') {
         // Only on request: VariantTrack slots reach the igv.js config
         global.location = { href: 'http://127.0.0.1:1234/' };
         pend.length = 0;
         configs.length = 0;
         w.renderValue(opts('hg38'));
         pend[0].res(mkBrowser('hg38'));
         await tick();
         const vcf = { elementID: 'igv1', vcfDataFilepath: 'tracks/a.vcf' };
         handlers.loadVcfTrack(Object.assign({}, vcf, {
            trackName: 'slots', displayMode: 'COLLAPSED', height: 80,
            visibilityWindow: 5000
         }));
         handlers.loadVcfTrack(Object.assign({}, vcf, { trackName: 'plain' }));
         results.variantSlots = configs.slice();
      }

      if (scenario === 'local-urls') {
         // Only on request: every app-relative file url is built from the
         // base url with the query string stripped (#88), not just bed/bedpe
         global.location = { href: 'http://127.0.0.1:1234/?x=1' };
         pend.length = 0;
         configs.length = 0;
         const created = [];
         const prevCreate = global.igv.createBrowser;
         global.igv.createBrowser = (node, opts) => {
            created.push(opts);
            return prevCreate(node, opts);
         };

         // custom local genome: fasta, index and annotation track urls
         w.renderValue({
            genomeName: 'ribo', stockGenome: false, dataMode: 'localFiles',
            initialLocus: 'all', moduleNS: '', tracks: [], trackHeight: '100',
            fasta: 'tracks/genome.fa', fastaIndex: 'tracks/genome.fa.fai',
            annotation: 'tracks/genes.gff3'
         });
         pend[0].res(mkBrowser('ribo'));
         await tick();

         handlers.loadGenomeAnnotationTrackFromFile({ elementID: 'igv1', filename: 'a.gff3' });
         handlers.loadBedTrackFromFile({ elementID: 'igv1', trackName: 'bed', bedFilepath: 'tracks/a.bed' });
         handlers.loadBedpeTrackFromFile({ elementID: 'igv1', trackName: 'bedpe', bedpeFilepath: 'tracks/a.bedpe' });
         // a resource path with its own query (the shape registerDataObj() returns):
         // only the page query is dropped, the resource keeps w and nonce
         handlers.loadBedTrackFromFile({ elementID: 'igv1', trackName: 'bedSession',
                                         bedFilepath: 'session/tok/dataobj/a.bed?w=1&nonce=abc' });
         handlers.loadVcfTrack({ elementID: 'igv1', trackName: 'vcf', vcfDataFilepath: 'tracks/a.vcf' });
         handlers.loadGwasTrack({ elementID: 'igv1', trackName: 'gwas', gwasDataFilepath: 'tracks/a.gwas' });
         handlers.loadGwasTrackFlexibleSource({ elementID: 'igv1', trackName: 'gwasLocal',
                                                dataMode: 'local.url', dataUrl: 'tracks/a.gwas' });
         handlers.loadGwasTrackFlexibleSource({ elementID: 'igv1', trackName: 'gwasRemote',
                                                dataMode: 'remote.url', dataUrl: 'https://example.org/a.gwas' });
         handlers.loadBamTrackFromLocalData({ elementID: 'igv1', trackName: 'bam', bamDataFilepath: 'tracks/a.bam' });
         handlers.loadGFF3TrackFromLocalData({ elementID: 'igv1', trackName: 'gff3', filePath: 'tracks/a.gff3',
                                               colorTable: {}, colorByAttribute: '' });

         results.localUrls = {
            reference: created[0].reference,
            tracks: configs.map((c) => ({ name: c.name, url: c.url }))
         };
         global.igv.createBrowser = prevCreate;
      }

      if (scenario === 'annotation-index') {
         // Only on request (#174): the annotation track config with and
         // without a tabix index, in both data modes. Without an index the
         // config must carry no new keys at all.
         global.location = { href: 'http://127.0.0.1:1234/?x=1' };
         results.annotationIndex = {};
         const custom = (extra) => Object.assign({
            genomeName: 'ribo', stockGenome: false,
            initialLocus: 'all', moduleNS: '', tracks: [], trackHeight: '100',
            fasta: 'tracks/genome.fa', fastaIndex: 'tracks/genome.fa.fai'
         }, extra);
         const cases = {
            localIndexed: custom({
               dataMode: 'localFiles', annotation: 'tracks/genes.gff3.gz',
               annotationIndex: 'tracks/genes.gff3.gz.tbi'
            }),
            localServed: custom({
               dataMode: 'localFiles',
               annotation: 'session/tok/dataobj/genes.gff3.gz?w=0&nonce=1',
               annotationIndex:
                  'session/tok/dataobj/genes.gff3.gz.tbi?w=0&nonce=2'
            }),
            localPlain: custom({
               dataMode: 'localFiles', annotation: 'tracks/genes.gff3'
            }),
            localLegacy: custom({
               dataMode: 'localFiles', annotation: 'tracks/genes.gff3',
               annotationIndex: null
            }),
            httpIndexed: custom({
               dataMode: 'http',
               annotation: 'https://example.org/genes.gff3.gz',
               annotationIndex: 'https://example.org/genes.gff3.gz.tbi'
            }),
            httpPlain: custom({
               dataMode: 'http',
               annotation: 'https://example.org/genes.gff3'
            })
         };
         for (const key of Object.keys(cases)) {
            pend.length = 0;
            const created = [];
            const prevCreate = global.igv.createBrowser;
            global.igv.createBrowser = (node, opts) => {
               created.push(opts);
               return prevCreate(node, opts);
            };
            w.renderValue(cases[key]);
            pend[0].res(mkBrowser('ribo'));
            await tick();
            results.annotationIndex[key] = {
               tracks: created[0].reference.tracks || []
            };
            global.igv.createBrowser = prevCreate;
         }
      }

      if (scenario === 'same-name-race') {
         // #208: same-name replacements back to back, loads settling later;
         // only the second track may remain. Covered: the ready path, the
         // pre-ready replay, a re-render with steps still waiting, and
         // what Shiny's dispatcher gets back.
         const mkSlow = (g, settle) => {
            const b = mkBrowser(g);
            b.loadTrack = (c) => new Promise((res) => settle.push(() => {
               b.trackViews.push({ track: { name: c.name, url: c.url } });
               res();
            }));
            b.removeTrack = (t) => {
               b.trackViews = b.trackViews.filter((v) => v.track !== t);
            };
            return b;
         };
         const drain = async (settle) => {
            for (let i = 0; i < 20; i++) {
               await tick();
               if (settle.length) settle.shift()();
            }
         };
         const returns = [];
         const send = (url) => {
            returns.push(handlers.removeTracksByName({ elementID: 'igv1', trackNames: 'x' }));
            returns.push(handlers.loadTrackConfig({ elementID: 'igv1', name: 'x', url: url }));
         };

         // ready path
         pend.length = 0;
         let settle = [];
         const b = mkSlow('hg38', settle);
         w.renderValue(opts('hg38'));
         pend[0].res(b);
         await tick();
         send('first');
         send('second');
         await tick(); await tick();
         const pendingBeforeFirst = settle.length;
         await drain(settle);
         const ready = b.trackViews.map((v) => v.track.url);

         // a pending load holds neither Shiny nor navigation
         let release;
         b.loadTrack = () => new Promise((res) => { release = res; });
         const held = handlers.loadTrackConfig({ elementID: 'igv1', name: 'hang', url: 'h' });
         let searched = null;
         b.search = (r) => { searched = r; return Promise.resolve(); };
         handlers.showGenomicRegion({ elementID: 'igv1', region: 'chr2:1-10' });
         await tick();
         const searchedWhileHeld = searched;
         release();
         await tick(); await tick();

         // the timeout warns but does not release the queue
         igvTrackStepMs = 1;
         let releaseSlow;
         const order = [];
         b.loadTrack = (c) => {
            order.push('load:' + c.url);
            return c.url === 'slow' ? new Promise((res) => { releaseSlow = res; }) : Promise.resolve();
         };
         b.removeTrack = () => { order.push('remove'); };
         b.trackViews = [{ track: { name: 'x', url: 'slow0' } }];
         handlers.loadTrackConfig({ elementID: 'igv1', name: 'x', url: 'slow' });
         handlers.removeTracksByName({ elementID: 'igv1', trackNames: 'x' });
         handlers.loadTrackConfig({ elementID: 'igv1', name: 'x', url: 'after' });
         await new Promise((r) => setTimeout(r, 20));
         const afterTimeout = order.slice();
         releaseSlow();
         for (let i = 0; i < 6; i++) await tick();
         const afterRelease = order.slice();
         igvTrackStepMs = 60000;

         // pre-ready replay: both replacements queued before the browser exists
         pend.length = 0;
         settle = [];
         const r = mkSlow('mm10', settle);
         w.renderValue(opts('mm10'));
         send('q1');
         send('q2');
         pend[0].res(r);
         await tick(); await tick();
         await drain(settle);
         const replay = r.trackViews.map((v) => v.track.url);

         // re-render while a load is in flight and another waits: the
         // waiting step must not reach the new browser
         settle = [];
         const old = mkSlow('old', settle);
         pend.length = 0;
         w.renderValue(opts('old'));
         pend[0].res(old);
         await tick();
         send('stale1');
         send('stale2');
         await tick();
         const fresh = mkSlow('fresh', []);
         const freshCalls = [];
         fresh.loadTrack = (c) => { freshCalls.push(c.url); return Promise.resolve(); };
         fresh.removeTrack = () => { freshCalls.push('remove'); };
         fresh.trackViews = [{ track: { name: 'x', url: 'freshOwn' } }];
         pend.length = 0;
         w.renderValue(opts('fresh'));
         pend[0].res(fresh);
         await tick();
         // the fresh browser does not wait for the old render's queue
         handlers.loadTrackConfig({ elementID: 'igv1', name: 'y', url: 'freshNow' });
         const freshImmediate = freshCalls.slice();
         await drain(settle);
         results.sameNameRace = {
            pendingBeforeFirst: pendingBeforeFirst,
            tracks: ready,
            replay: replay,
            staleOnFresh: freshCalls,
            returnsUndefined: returns.every((x) => x === undefined) && held === undefined,
            searched: searchedWhileHeld,
            afterTimeout: afterTimeout,
            afterRelease: afterRelease,
            freshImmediate: freshImmediate
         };
      }

      if (scenario === 'bed-delimiter') {
         // Only on request: the config each bed-file handler passes to
         // igv.js, and the bed text igvShiny wrote, decoded by the REAL
         // bundled FeatureParser (helper-igv-decode.js). Names with spaces
         // must arrive whole, score and strand from the right columns.
         global.location = { href: 'http://127.0.0.1:1234/' };
         pend.length = 0;
         configs.length = 0;
         w.renderValue(opts('hg38'));
         pend[0].res(mkBrowser('hg38'));
         await tick();
         handlers.loadBedTrackFromFile({
            elementID: 'igv1', trackName: 'bed',
            bedFilepath: 'tracks/a.bed', color: 'red', trackHeight: 50
         });
         handlers.loadSpliceJunctionTrackFromURL({
            elementID: 'igv1', trackName: 'junctionsLocal',
            url: 'tracks/j.bed', indexURL: '', delimiter: '\t',
            displayMode: 'COLLAPSED', trackHeight: 100
         });
         handlers.loadSpliceJunctionTrackFromURL({
            elementID: 'igv1', trackName: 'junctionsRemote',
            url: 'https://example.org/j.bed', indexURL: '',
            displayMode: 'COLLAPSED', trackHeight: 100
         });
         const decode = require('./helper-igv-decode.js')(
            require('path').join(require('path').dirname(process.argv[2]),
                                 'lib', 'igv-3.8.4.min.js'));
         const bedText = 'chr1\t100\t200\tgene A\t500\t+\n';
         const juncText =
            'chr1\t100\t200\tlabel=50%25 a%3Db%3B one;\t12\t-\n' +
            'chr1\t300\t400\tlabel=_;\t5\t+\n';
         // the handler's config minus what only igvShiny.js or the
         // browser reads; the parser gets the file text directly
         const parserConfig = (c) => {
            const p = Object.assign({}, c);
            for (const k of ['name', 'url', 'height', 'order', 'indexed',
                             'color', 'displayMode']) {
               delete p[k];
            }
            return p;
         };
         // IGVS-58: the bed text R actually wrote for names holding a tab,
         // a newline or a CR; the parser must still see one feature per row
         const hostileText = process.argv[4]
            ? fs.readFileSync(process.argv[4], 'utf8')
            : 'chr1\t100\t200\tgene A\t500\t+\n';
         results.bedDelimiter = {
            configs: configs.slice(),
            bedFeatures: await decode(parserConfig(configs[0]), bedText),
            bedHostileFeatures:
               await decode(parserConfig(configs[0]), hostileText),
            junctionLocalFeatures:
               await decode(parserConfig(configs[1]), juncText),
            junctionRemoteSpaceFeatures: await decode(
               parserConfig(configs[2]), 'chr1 100 200 juncRemote 12 -\n')
         };
      }

      if (scenario === 'track-config') {
         // Only on request: a config list from loadTrack() reaches igv.js
         pend.length = 0;
         configs.length = 0;
         w.renderValue(opts('hg38'));
         pend[0].res(mkBrowser('hg38'));
         await tick();
         handlers.loadTrackConfig({
            elementID: 'igv1', name: 'bb', type: 'annotation',
            format: 'bigBed', url: 'https://example.org/a.bb'
         });
         handlers.loadTrackConfig({
            elementID: 'igv1', name: 'ordered', format: 'bigWig',
            url: 'https://example.org/a.bw', order: 3
         });
         results.trackConfig = configs.slice();
      }

      if (scenario === 'junctions-from-alignments') {
         // Only on request: junctions counted from loaded alignments (#149)
         pend.length = 0;
         w.renderValue(opts('hg38'));
         const b = mkBrowser('hg38');
         pend[0].res(b);
         await tick();
         const aln = (name, start, n, mq, xs, o = {}) => {
            const gaps = [{ start: start + 60, len: n, type: 'N' }];
            if (o.extraGap) gaps.push(o.extraGap);
            return { chr: o.chr || 'U13369.1', start, mq, flags: 0, readName: name, gaps,
                     cigar: '60M' + n + 'N60M',
                     blocks: [{ start, len: 60, type: 'M' },
                              { start: start + 60 + n, len: 60, type: 'M' }],
                     getTag: (t) => (t === 'XS' ? xs : undefined) };
         };
         let reads = [];
         for (let i = 0; i < 5; i++) reads.push(aln('j1_' + i, 940, 500, 60));
         for (let i = 0; i < 3; i++) reads.push(aln('j2u_' + i, 1940, 300, 60));
         reads.push(aln('j2m_0', 1940, 300, 0));
         reads.push(aln('j2m_1', 1940, 300, 255));   // 255 = MAPQ unavailable
         reads.push(aln('j3_0', 2940, 100, 60, '-',
                        { extraGap: { start: 3200, len: 4, type: 'D' } }));   // D is no junction
         // same name, start, flags and CIGAR on another chromosome; same name,
         // start and flags with another CIGAR: both count
         reads.push(aln('j1_0', 940, 500, 60, undefined, { chr: 'other' }));
         reads.push(aln('j1_0', 940, 400, 60));
         // two alike records in one viewport (other read groups): both count
         reads.push(aln('rg', 7000, 100, 60));
         reads.push(aln('rg', 7000, 100, 60));
         // alike reads of two read groups, one in each viewport (each viewport
         // downsamples on its own): both count
         const rgRead = (g) => Object.assign(aln('shared', 8000, 100, 60),
                                             { getTag: (t) => (t === 'RG' ? g : undefined) });
         // a pair (viewAsPairs) counts through its mates
         reads.push({ paired: true, firstAlignment: aln('p', 6000, 50, 60),
                      secondAlignment: aln('p2', 6400, 50, 60) });
         const at = { type: 'alignment', name: 'bam', visibilityWindow: 30000 };
         const mkVp = (extra) => ({ referenceFrame: { bpPerPixel: 1 }, getWidth: () => 1000,
                               get cachedFeatures() {
                                  return { allAlignments: () => reads.concat(extra || []) };
                               } });
         // two loci over the same reads: each read is counted once
         // fields holding the old "|" separator must not merge two reads
         const piped = (name, g) => Object.assign(aln(name, 9000, 100, 60),
                                                  { getTag: (t) => (t === 'RG' ? g : undefined) });
         at.trackView = { viewports: [mkVp([rgRead('a'), piped('s', 'r|0|60M100N60M|g')]),
                                      mkVp([rgRead('b'), piped('s|0|60M100N60M|r', 'g')])], track: at };
         at.trackView.viewports.forEach((v) => { v.trackView = at.trackView; });
         const updates = [];
         const jt = { config: {}, featureSource: { updateFeatures: (f) => updates.push(f) },
                      clearCachedFeatures() {}, updateViews() {} };
         const offs = [];
         b.tracks = [at];
         b.off = (name, fn) => { offs.push(name); if (b.handlers[name] === fn) delete b.handlers[name]; };
         b.loadTrack = (c) => { configs.push(c); b.tracks.push(jt); return Promise.resolve(jt); };
         configs.length = 0;
         handlers.loadSpliceJunctionTrackFromAlignments({
            elementID: 'igv1', trackName: 'junctions', alignmentTrackName: 'bam',
            uniqueMappingQuality: 10, trackHeight: 100, displayMode: 'COLLAPSED',
            minUniquelyMappedReads: 2
         });
         await tick(); await tick();
         const initial = configs.slice();
         const last = () => updates[updates.length - 1].map((f) => f.start + '-' + f.end);
         reads = reads.slice(0, 5);                       // moved: only J1 loaded
         const beforeOther = updates.length;
         b.handlers.featuresloaded({ trackView: { track: { type: 'annotation', name: 'genes' } } });
         const updatesAfterOther = updates.length - beforeOther;
         b.handlers.featuresloaded(at.trackView.viewports[0]);
         const afterRefresh = last();
         at.trackView.viewports.forEach((v) => { v.referenceFrame.bpPerPixel = 100; });
         b.handlers.locuschange([]);                      // zoomed past the window
         const zoomedOut = last();
         at.trackView.viewports[1].referenceFrame.bpPerPixel = 1;
         b.handlers.locuschange([]);                      // one locus back in range
         const oneLocus = last();
         b.tracks = [jt];                                 // source removed
         b.handlers.trackremoved(at);
         const sourceRemoved = last();
         const n = updates.length;
         b.handlers.trackremoved(jt);                     // junction track removed
         const offsDuringDispatch = offs.length;
         await tick();
         const updatesAfterRemoval = updates.length - n;
         handlers.loadSpliceJunctionTrackFromAlignments({
            elementID: 'igv1', trackName: 'j2', alignmentTrackName: 'missing',
            uniqueMappingQuality: 10
         });
         await tick();
         // the source goes away while the junction track is loading: the
         // recount after attaching the listeners clears the arcs
         let resolveLoad;
         const updates2 = [];
         const jt2 = { config: {}, featureSource: { updateFeatures: (f) => updates2.push(f) },
                       clearCachedFeatures() {}, updateViews() {} };
         b.tracks = [at];
         b.loadTrack = (c) => { configs.push(c); b.tracks.push(jt2); return new Promise((r) => { resolveLoad = r; }); };
         handlers.loadSpliceJunctionTrackFromAlignments({
            elementID: 'igv1', trackName: 'late', alignmentTrackName: 'bam', uniqueMappingQuality: 10
         });
         await tick();
         const lateConfig = configs[configs.length - 1];
         const lateInitial = lateConfig.features.length;   // arcs at load time
         b.tracks = [jt2];
         resolveLoad(jt2);
         await tick(); await tick();
         const sourceGoneWhileLoading = { updates: updates2.length,
                                          features: updates2.length ? updates2[updates2.length - 1].length : null,
                                          config: jt2.config.features ? jt2.config.features.length : null,
                                          initial: lateInitial };
         // the junction track goes away while loading: no listeners attached
         b.handlers = {};
         const jt3 = { config: {} };
         b.tracks = [at];
         b.loadTrack = (c) => new Promise((r) => { resolveLoad = r; });
         handlers.loadSpliceJunctionTrackFromAlignments({
            elementID: 'igv1', trackName: 'gone', alignmentTrackName: 'bam', uniqueMappingQuality: 10
         });
         await tick();
         resolveLoad(jt3);
         await tick(); await tick();
         const listenersForGone = Object.keys(b.handlers).length;
         results.junctions = { initial, updatesAfterOther, afterRefresh, zoomedOut, oneLocus,
                               sourceRemoved, offs, offsDuringDispatch,
                               sourceGoneWhileLoading, listenersForGone,
                               updatesAfterRemoval,
                               sessionFeatures: jt.config.features.length,
                               configsAfterMissing: configs.length,
                               missingWarned: warnings.some((m) => String(m).includes('missing')) };
      }

      if (scenario === 'junction-threshold') {
         // MAPQ boundary, a non-default threshold and the overhang (#149, #222)
         const read = (name, start, mq, blocks, gap) => ({
            chr: 'U13369.1', start, mq, flags: 0, readName: name,
            gaps: [{ start: gap, len: 100, type: 'N' }],
            blocks: blocks.map(([s, len, type]) => ({ start: s, len, type: type || 'M' })),
            getTag: () => undefined });
         const reads = [
            read('q9', 940, 9, [[940, 60], [1100, 60]], 1000),
            read('q10', 940, 10, [[940, 60], [1100, 60]], 1000),
            read('q30', 940, 30, [[940, 60], [1100, 60]], 1000),
            // unequal flanks: 20|50 and 40|30, the overhang is max(min) = 30
            read('u1', 1980, 60, [[1980, 20], [2100, 50]], 2000),
            read('u2', 1960, 60, [[1960, 40], [2100, 30]], 2000),
            // 10S30M100N60M: the soft clip is not aligned, overhang 30, not 40
            read('s1', 2960, 60, [[2960, 10, 'S'], [2970, 30], [3100, 60]], 3000),
            // 30M100N10S: the soft clip borders the gap, no aligned flank, 0
            read('s2', 3970, 60, [[3970, 30], [4100, 10, 'S']], 4000)
         ];
         const b = mkBrowser('hg38');
         pend.length = 0;
         w.renderValue(opts('hg38'));
         pend[0].res(b);
         await tick();
         const at = { type: 'alignment', name: 'bam', visibilityWindow: 30000 };
         const vp = { referenceFrame: { bpPerPixel: 1 }, getWidth: () => 1000,
                      cachedFeatures: { allAlignments: () => reads } };
         at.trackView = { viewports: [vp], track: at };
         vp.trackView = at.trackView;
         b.tracks = [at];
         b.loadTrack = (c) => { configs.push(c); return Promise.resolve(null); };
         configs.length = 0;
         for (const mq of [10, 30]) {
            handlers.loadSpliceJunctionTrackFromAlignments({
               elementID: 'igv1', trackName: 'j' + mq, alignmentTrackName: 'bam',
               uniqueMappingQuality: mq });
            await tick();
         }
         results.junctionThreshold = configs.map((c) => c.features.map((f) =>
            [f.start, f.end, f.attributes.uniquely_mapped, f.attributes.multi_mapped,
             f.attributes.maximum_spliced_alignment_overhang].join(' ')));
      }

      if (scenario === 'early-region-request') {
         // a request replayed during handler registration (before the
         // widget script has finished loading) is answered, not fatal
         pend.length = 0;
         inputs.length = 0;
         const b = mkBrowser('hg38');
         b.referenceFrameList = [{ chr: 'chr1', start: 9, end: 20 }];
         w.renderValue(opts('hg38'));
         pend[0].res(b);
         await tick(); await tick(); await tick();
         results.earlyRegionRequest = {
            status: el.igvStatus,
            replies: inputs.filter((i) => i.key.startsWith('currentGenomicRegionReply'))
         };
      }

      if (scenario === 'region-request') {
         // Only on request: getGenomicRegion with a requestId (igvR) answers
         // after pending searches, from the view itself, on its own input
         pend.length = 0;
         inputs.length = 0;
         let finishSearch;
         const browser = mkBrowser('hg38');
         browser.referenceFrameList = [{ chr: 'chr1', start: 99, end: 200 }];
         browser.search = (region) => new Promise((res) => {
            finishSearch = () => {
               browser.referenceFrameList = [{ chr: 'chr2', start: 9, end: 60 }];
               res();
            };
         });
         w.renderValue(opts('hg38'));
         // before the browser exists: queued, answered once it does
         handlers.getGenomicRegion({ elementID: 'igv1', requestId: 1 });
         const beforeReady = inputs.length;
         pend[0].res(browser);
         await tick(); await tick();
         const first = inputs.slice();
         inputs.length = 0;
         // a pending search delays the reply until it lands
         handlers.showGenomicRegion({ elementID: 'igv1', region: 'chr2:10-60' });
         handlers.getGenomicRegion({ elementID: 'igv1', requestId: 2 });
         await tick(); await tick();
         const duringSearch = inputs.length;
         finishSearch();
         await tick(); await tick();
         const second = inputs.slice();
         inputs.length = 0;
         // a slow search, then a failing one: the reply waits for both, and
         // the failure neither blocks it nor moves the view (searches run
         // one after another, so the failing one starts once the slow lands)
         const settle = [];
         browser.search = (region) => new Promise((res, rej) => {
            settle.push({ region, res, rej });
         });
         handlers.showGenomicRegion({ elementID: 'igv1', region: 'chr3:1-100' });
         handlers.showGenomicRegion({ elementID: 'igv1', region: 'bogus' });
         handlers.getGenomicRegion({ elementID: 'igv1', requestId: 3 });
         await tick(); await tick();
         browser.referenceFrameList = [{ chr: 'chr3', start: 0, end: 100 }];
         settle[0].res();
         await tick(); await tick();
         const afterFailedSearch = inputs.length;
         settle[1].rej(new Error('not found'));
         await tick(); await tick(); await tick();
         const third = inputs.slice();
         inputs.length = 0;
         const replies = () => inputs.filter((i) => i.key.startsWith('currentGenomicRegionReply'));
         // re-rendered while a request waits on the old browser's search: the
         // new browser answers as soon as it is ready, old search still pending
         handlers.showGenomicRegion({ elementID: 'igv1', region: 'chr4:1-100' });
         handlers.getGenomicRegion({ elementID: 'igv1', requestId: 4 });
         pend.length = 0;
         w.renderValue(opts('mm10'));
         await tick(); await tick();
         const duringRerender = replies().length;
         const fresh = mkBrowser('mm10');
         fresh.referenceFrameList = [{ chr: 'chr7', start: 0, end: 50 }];
         pend[0].res(fresh);
         await tick(); await tick(); await tick();
         const fourth = replies();
         // the old search lands late (if it started at all: a search queued
         // behind others is dropped once the browser is re-rendered)
         const oldSearch = settle.find((x) => x.region === 'chr4:1-100');
         if (oldSearch) oldSearch.res();
         const oldSearchStarted = oldSearch !== undefined;
         await tick(); await tick();
         const fourthAfterOld = replies().length;
         inputs.length = 0;
         // two re-renders in a row: a request waiting through both is answered
         // by the browser that finally comes up
         fresh.search = (region) => new Promise((res) => settle.push({ region, res }));
         handlers.showGenomicRegion({ elementID: 'igv1', region: 'chr5:1-100' });
         handlers.getGenomicRegion({ elementID: 'igv1', requestId: 5 });
         pend.length = 0;
         w.renderValue(opts('b'));
         const chr5 = settle.find((x) => x.region === 'chr5:1-100');
         if (chr5) chr5.res();
         await tick(); await tick();
         w.renderValue(opts('c'));
         const third2 = mkBrowser('c');
         third2.referenceFrameList = [{ chr: 'chr8', start: 0, end: 80 }];
         pend[1].res(third2);
         await tick(); await tick(); await tick();
         const fifth = replies();
         inputs.length = 0;
         // the element replaced by another with the same id: a request waiting
         // on the detached element's search never reports the detached browser
         third2.search = (region) => new Promise((res) => settle.push({ region, res }));
         handlers.showGenomicRegion({ elementID: 'igv1', region: 'chr6:1-100' });
         handlers.getGenomicRegion({ elementID: 'igv1', requestId: 6 });
         await tick();                  // the search starts once the chain lets it
         const replacement = makeElement('igv1');
         replacement.igvBrowser = mkBrowser('replacement');
         replacement.igvBrowser.referenceFrameList = [{ chr: 'chr9', start: 0, end: 90 }];
         const prevLookup = global.document.getElementById;
         global.document.getElementById = (id) => (id === 'igv1' ? replacement : prevLookup(id));
         settle.find((x) => x.region === 'chr6:1-100').res();
         await tick(); await tick(); await tick();
         // the mounted replacement is ready and idle: it answers request 6
         // without waiting for another request
         const detached = replies().slice();
         inputs.length = 0;
         handlers.getGenomicRegion({ elementID: 'igv1', requestId: 7 });
         await tick(); await tick();
         const sixth = replies();
         global.document.getElementById = prevLookup;
         inputs.length = 0;
         // without a requestId: the region on screen, on the old input
         handlers.getGenomicRegion({ elementID: 'igv1' });
         const legacy = inputs.slice();
         // the view leaves a reported region, a request reports the new one
         // before the debounced locuschange, and the view is back by the time
         // the debounce runs: the return is reported too
         const moveTo = (chr) => {
            third2.referenceFrameList = [{ chr: chr, start: 0, end: 10 }];
            third2.handlers.locuschange(third2.referenceFrameList);
         };
         const debounced = () => new Promise((r) => setTimeout(r, 300));
         moveTo('chr1');
         await debounced();
         inputs.length = 0;
         moveTo('chr2');
         handlers.getGenomicRegion({ elementID: 'igv1' });
         moveTo('chr1');
         await debounced();
         const backAgain = inputs.slice();
         // a locuschange still debounced when the widget is re-rendered never
         // reports the old browser's region over the new one
         moveTo('chr2');
         pend.length = 0;
         w.renderValue(opts('d'));
         const fourth2 = mkBrowser('d');
         fourth2.referenceFrameList = [{ chr: 'chr3', start: 0, end: 10 }];
         pend[0].res(fourth2);
         await tick(); await tick();
         inputs.length = 0;
         handlers.getGenomicRegion({ elementID: 'igv1' });
         await debounced();
         const afterRerender = inputs.slice();
         results.regionRequest = {
            beforeReady: beforeReady,
            first: first,
            duringSearch: duringSearch,
            second: second,
            afterFailedSearch: afterFailedSearch,
            oldSearchStarted: oldSearchStarted,
            third: third,
            duringRerender: duringRerender,
            fourth: fourth,
            fourthAfterOld: fourthAfterOld,
            fifth: fifth,
            detached: detached,
            sixth: sixth,
            legacy: legacy,
            backAgain: backAgain,
            afterRerender: afterRerender
         };
      }

      if (scenario === 'zoom-after-search') {
         // Only on request: a zoom sent right after showGenomicRegion runs
         // once the search lands, and getGenomicRegion waits for the zoom
         pend.length = 0;
         inputs.length = 0;
         const events = [];
         let finishSearch;
         const browser = mkBrowser('hg38');
         browser.referenceFrameList = [{ chr: 'chr1', start: 0, end: 100 }];
         browser.search = (region) => new Promise((res) => {
            finishSearch = () => { events.push('search ' + region); res(); };
         });
         browser.zoomOut = () => {
            events.push('zoomOut');
            browser.referenceFrameList = [{ chr: 'chr19', start: 0, end: 2000 }];
         };
         browser.zoomIn = () => { events.push('zoomIn'); };
         w.renderValue(opts('hg38'));
         pend[0].res(browser);
         await tick(); await tick();
         handlers.zoomIn({ elementID: 'igv1' });     // idle: zooms at once
         const idle = events.slice();
         handlers.showGenomicRegion({ elementID: 'igv1', region: 'APOE' });
         const zoomReturn = handlers.zoomOut({ elementID: 'igv1' });
         handlers.getGenomicRegion({ elementID: 'igv1', requestId: 1 });
         await tick(); await tick();
         const beforeSearch = events.slice();
         finishSearch();
         await tick(); await tick(); await tick();
         results.zoomAfterSearch = {
            idle: idle,
            beforeSearch: beforeSearch,
            after: events.slice(),
            zoomReturnsNothing: zoomReturn === undefined,
            replies: inputs.filter((i) => i.key.startsWith('currentGenomicRegionReply'))
         };
      }

      if (scenario === 'search-order') {
         // Only on request: two showGenomicRegion calls in a row land in the
         // order they were sent, so the last one wins however long the
         // first search takes
         pend.length = 0;
         inputs.length = 0;
         const events = [];
         const finish = {};
         const browser = mkBrowser('hg19');
         browser.referenceFrameList = [{ chr: 'chr1', start: 0, end: 100 }];
         browser.search = (region) => {
            events.push('start ' + region);
            return new Promise((res) => {
               finish[region] = () => {
                  events.push('end ' + region);
                  browser.referenceFrameList = [{ chr: 'chr22', start: 0, end: region.length }];
                  res();
               };
            });
         };
         w.renderValue(opts('hg19'));
         pend[0].res(browser);
         await tick(); await tick();
         const firstReturn = handlers.showGenomicRegion({ elementID: 'igv1', region: 'chr22' });
         handlers.showGenomicRegion({ elementID: 'igv1', region: 'chr22:50301422-50312106' });
         await tick(); await tick();
         const beforeFirst = events.slice();
         finish['chr22']();
         await tick(); await tick(); await tick();
         const afterFirst = events.slice();
         if (finish['chr22:50301422-50312106']) finish['chr22:50301422-50312106']();
         await tick(); await tick();
         results.searchOrder = {
            beforeFirst: beforeFirst,
            afterFirst: afterFirst,
            after: events.slice(),
            returnsNothing: firstReturn === undefined
         };
      }

      if (scenario === 'm2-methods') {
         // Only on request: the six M2 stage 5 handlers. getTrackNames and
         // setTrackHeight must not overtake a pending load (the #209 queue),
         // replies echo the requestId on their own input, an unknown track
         // name warns instead of throwing, and no handler hands Shiny a
         // promise.
         const mkFull = (g, settle) => {
            const b = mkBrowser(g);
            b.loadTrack = (c) => new Promise((res) => settle.push(() => {
               const track = {
                  name: c.name, url: c.url, height: c.height,
                  autoHeight: true, minHeight: 200
               };
               const tv = {
                  track,
                  setTrackHeight: (h, force) => {
                     if (!force && track.minHeight) {
                        h = Math.max(track.minHeight, h);
                     }
                     track.height = h;
                  },
                  checkContentHeight: () => {
                     if (track.autoHeight) track.height = 11;
                  },
                  repaintViews: () => {}
               };
               track.trackView = tv;
               b.trackViews.push(tv);
               res(track);
            }));
            b.findTracks = (prop, value) => b.trackViews
               .filter((tv) => tv.track[prop] === value)
               .map((tv) => tv.track);
            b.zoomCalls = [];
            b.zoomIn = () => { b.zoomCalls.push('in'); };
            b.zoomOut = () => { b.zoomCalls.push('out'); };
            b.labelStates = [];
            b.setTrackLabelVisibility = (s) => { b.labelStates.push(s); };
            // igv.js keeps its toolbar controls on browser.navbar
            const labelControl = { states: [] };
            labelControl.setState = (s) => { labelControl.states.push(s); };
            b.navbar = { trackLabelControl: labelControl };
            // what igv.js mounts before any user track: the ideogram (no
            // name) and the ruler (name "")
            b.trackViews.push({ track: { id: 'ideogram' } },
                              { track: { id: 'ruler', name: '' } });
            b.svgString = '<svg xmlns="http://www.w3.org/2000/svg"></svg>';
            b.toSVG = () => b.svgString;
            return b;
         };
         const drain = async (settle) => {
            for (let i = 0; i < 20; i++) {
               await tick();
               if (settle.length) settle.shift()();
            }
         };

         // before the browser exists: queued through the pending-message
         // queue, answered once the browser is ready
         pend.length = 0;
         inputs.length = 0;
         warnings.length = 0;
         const settle = [];
         const b = mkFull('hg38', settle);
         w.renderValue(opts('hg38'));
         const returns = [];
         returns.push(handlers.getTrackNames({ elementID: 'igv1', requestId: 'names0' }));
         returns.push(handlers.saveToSVG({ elementID: 'igv1', requestId: 90 }));
         const beforeReady = inputs.filter((i) => !['igvReady'].includes(i.key)).length;
         pend[0].res(b);
         await tick(); await tick();
         const earlyReplies = inputs.filter((i) =>
            i.key.startsWith('trackNamesReply') || i.key.startsWith('svgReply'));
         inputs.length = 0;

         // a request right after a load waits for that load
         returns.push(handlers.loadTrackConfig({ elementID: 'igv1', name: 'genes', url: 'g' }));
         returns.push(handlers.getTrackNames({ elementID: 'igv1', requestId: 1 }));
         returns.push(handlers.setTrackHeight({ elementID: 'igv1', trackName: 'genes', newHeight: 150 }));
         returns.push(handlers.saveToSVG({ elementID: 'igv1', requestId: 2 }));
         // a load sent after the requests must not be seen by them, and a
         // request after that load must see it
         returns.push(handlers.loadTrackConfig({ elementID: 'igv1', name: 'late', url: 'l' }));
         returns.push(handlers.getTrackNames({ elementID: 'igv1', requestId: 4 }));
         await tick(); await tick();
         const duringLoad = inputs.slice();
         await drain(settle);
         await tick();
         const afterLoad = inputs.slice();
         const genesHeight = () => b.findTracks('name', 'genes').map((t) => t.height);
         const heightsAfterLoad = genesHeight();
         inputs.length = 0;

         // unknown name: console warning, no throw, nothing changes
         let unknownThrew = false;
         try {
            returns.push(handlers.setTrackHeight({ elementID: 'igv1', trackName: 'nope', newHeight: 50 }));
         } catch (e) { unknownThrew = true; }
         await tick(); await tick();
         const unknownWarnings = warnings.filter((m) => m.includes('nope'));
         const heightsAfterUnknown = genesHeight();

         // the NULL-requestId event form, zoom, labels
         returns.push(handlers.getTrackNames({ elementID: 'igv1' }));
         returns.push(handlers.saveToSVG({ elementID: 'igv1' }));
         returns.push(handlers.zoomIn({ elementID: 'igv1' }));
         returns.push(handlers.zoomOut({ elementID: 'igv1' }));
         returns.push(handlers.showTrackLabels({ elementID: 'igv1', newState: false }));
         returns.push(handlers.showTrackLabels({ elementID: 'igv1', newState: true }));
         await tick(); await tick();
         const eventForm = inputs.slice();

         // module namespace: both the plain and the scoped input are set
         inputs.length = 0;
         el.moduleNS = 'mod-';
         handlers.getTrackNames({ elementID: 'igv1', requestId: 7 });
         await tick(); await tick();
         const moduleReplies = inputs.slice();
         el.moduleNS = '';

         // a toSVG failure is answered (svg null), never left unanswered
         inputs.length = 0;
         b.toSVG = () => { throw new Error('render boom'); };
         returns.push(handlers.saveToSVG({ elementID: 'igv1', requestId: 3 }));
         await tick(); await tick();
         const failedSvg = inputs.slice();

         results.m2Methods = {
            beforeReady: beforeReady,
            earlyReplies: earlyReplies,
            duringLoad: duringLoad,
            afterLoad: afterLoad,
            heightsAfterLoad: heightsAfterLoad,
            unknownThrew: unknownThrew,
            unknownWarnings: unknownWarnings,
            heightsAfterUnknown: heightsAfterUnknown,
            eventForm: eventForm,
            moduleReplies: moduleReplies,
            failedSvg: failedSvg,
            zoomCalls: b.zoomCalls,
            labelStates: b.labelStates,
            labelControlStates: b.navbar.trackLabelControl.states,
            svgString: b.svgString,
            doShowTrackLabels: b.doShowTrackLabels,
            returnsUndefined: returns.every((x) => x === undefined)
         };
      }

      if (scenario === 'track-click') {
         // Only on request: setTrackClickFunction and the first trackclick
         // handler. igv.js uses that handler's return value: undefined ->
         // default popover, string -> popover HTML, false -> no popover.
         // The function is stored per element id, so it survives a
         // re-render; it is applied at once, never queued, even before the
         // container or the browser exists, and the last message wins.
         pend.length = 0;
         inputs.length = 0;
         errors.length = 0;
         const track = { name: 'genes' };
         const popoverData = [{ name: 'score', value: 42 }];
         const returns = [];
         const b = mkBrowser('hg38');
         w.renderValue(opts('hg38'));
         // sent before the browser exists: applied to the container at once
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv1', arguments: 'track, popoverData',
            body: 'return "queued:" + track.name;'
         }));
         const storedBeforeReady = typeof igvTrackClickFunctions['igv1'] === 'function';
         pend[0].res(b);
         await tick(); await tick();
         const fire = () => b.handlers.trackclick(track, popoverData);
         const storedAfterReady = typeof igvTrackClickFunctions['igv1'];
         const queuedResult = fire();
         inputs.length = 0;
         // no function: undefined (default popover), both trackClick
         // inputs still set exactly as before
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv1', arguments: null, body: null
         }));
         const nullResult = fire();
         const nullInputs = inputs.slice();
         inputs.length = 0;
         // a string return becomes the popover HTML
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv1', arguments: 'track, popoverData',
            body: 'return "<b>x</b>";'
         }));
         const stringResult = fire();
         const stringInputs = inputs.slice();
         // false suppresses the popover
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv1', arguments: 'track, popoverData',
            body: 'return false;'
         }));
         const falseResult = fire();
         // a function that throws: logged once, default popover
         errors.length = 0;
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv1', arguments: 'track, popoverData',
            body: 'throw new Error("boom");'
         }));
         const throwResult = fire();
         const throwErrors = errors.slice();
         // a body with a syntax error: stored null, logged once at compile
         errors.length = 0;
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv1', arguments: 'track, popoverData',
            body: 'return {'
         }));
         const syntaxStored = igvTrackClickFunctions['igv1'];
         const syntaxResult = fire();
         const syntaxErrors = errors.slice();
         // NULL removes the function: back to the default popover
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv1', arguments: 'track, popoverData',
            body: 'return "kept";'
         }));
         // re-render of the same container: the function survives because
         // it is stored on the element, not on the browser
         pend.length = 0;
         w.renderValue(opts('mm10'));
         const b2 = mkBrowser('mm10');
         pend[0].res(b2);
         await tick(); await tick();
         const rerenderResult = b2.handlers.trackclick(track, popoverData);
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv1', arguments: null, body: null
         }));
         const removedStored = igvTrackClickFunctions['igv1'];
         const removedResult = b2.handlers.trackclick(track, popoverData);
         // NULL sent while one re-render is pending and a second starts
         // before the first resolves: the reset must not be dropped with
         // the first render's queued messages
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv1', arguments: 'track, popoverData',
            body: 'return "kept";'
         }));
         pend.length = 0;
         w.renderValue(opts('hg38'));
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv1', arguments: null, body: null
         }));
         w.renderValue(opts('mm10'));
         const b3 = mkBrowser('hg38');
         const b4 = mkBrowser('mm10');
         pend[0].res(b3);
         pend[1].res(b4);
         await tick(); await tick();
         const resetAcrossRendersResult = b4.handlers.trackclick(track, popoverData);
         // a message for a container that does not exist yet still applies
         // once that widget's browser is ready
         const elLate = makeElement('igv3');
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv3', arguments: 'track, popoverData',
            body: 'return "late";'
         }));
         const prevGetEl = global.document.getElementById;
         global.document.getElementById = (id) => (id === 'igv3' ? elLate : prevGetEl(id));
         const wLate = factory(elLate, 500, 300);
         pend.length = 0;
         wLate.renderValue(opts('hg38'));
         const b5 = mkBrowser('hg38');
         pend[0].res(b5);
         await tick(); await tick();
         const lateResult = b5.handlers.trackclick(track, popoverData);
         // Codex r2 P1: a function sent before the container exists, then a
         // NULL reset while createBrowser is pending: the reset wins
         const elReset = makeElement('igv4');
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv4', arguments: 'track, popoverData',
            body: 'return "old";'
         }));
         global.document.getElementById = (id) => (id === 'igv4' ? elReset :
            id === 'igv3' ? elLate : prevGetEl(id));
         const wReset = factory(elReset, 500, 300);
         pend.length = 0;
         wReset.renderValue(opts('hg38'));
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv4', arguments: null, body: null
         }));
         const b6 = mkBrowser('hg38');
         pend[0].res(b6);
         await tick(); await tick();
         const earlyThenResetResult = b6.handlers.trackclick(track, popoverData);
         // Codex r2 P2: a function sent before the container exists, then
         // two renders before either browser resolves: the function stays
         const elTwice = makeElement('igv5');
         returns.push(handlers.setTrackClickFunction({
            elementID: 'igv5', arguments: 'track, popoverData',
            body: 'return "twice";'
         }));
         global.document.getElementById = (id) => (id === 'igv5' ? elTwice : prevGetEl(id));
         const wTwice = factory(elTwice, 500, 300);
         pend.length = 0;
         wTwice.renderValue(opts('hg38'));
         wTwice.renderValue(opts('mm10'));
         const b7 = mkBrowser('hg38');
         const b8 = mkBrowser('mm10');
         pend[0].res(b7);
         pend[1].res(b8);
         await tick(); await tick();
         const earlyTwoRendersResult = b8.handlers.trackclick(track, popoverData);
         global.document.getElementById = prevGetEl;
         // Codex r3 P1: element ids are plain keys; "__proto__" must not
         // change the map's prototype and break the output named "name"
         returns.push(handlers.setTrackClickFunction({
            elementID: '__proto__', arguments: 'track, popoverData',
            body: 'return "proto";'
         }));
         returns.push(handlers.setTrackClickFunction({
            elementID: 'name', arguments: 'track, popoverData',
            body: 'return "named";'
         }));
         const protoKeyResult = typeof igvTrackClickFunctions['name'] === 'function' ?
            igvTrackClickFunctions['name'](track, popoverData) : 'not a function';
         results.trackClick = {
            storedBeforeReady: storedBeforeReady,
            storedAfterReady: storedAfterReady,
            queuedResult: queuedResult === undefined ? 'undefined' : queuedResult,
            nullResult: nullResult === undefined ? 'undefined' : nullResult,
            nullInputs: nullInputs,
            stringResult: stringResult,
            stringInputs: stringInputs,
            falseResult: falseResult,
            throwResult: throwResult === undefined ? 'undefined' : throwResult,
            throwErrors: throwErrors,
            syntaxStored: syntaxStored === null ? 'null' : String(syntaxStored),
            syntaxResult: syntaxResult === undefined ? 'undefined' : syntaxResult,
            syntaxErrors: syntaxErrors,
            rerenderResult: rerenderResult,
            removedStored: removedStored === null ? 'null' : String(removedStored),
            removedResult: removedResult === undefined ? 'undefined' : removedResult,
            resetAcrossRendersResult: resetAcrossRendersResult === undefined ?
               'undefined' : resetAcrossRendersResult,
            lateResult: lateResult,
            earlyThenResetResult: earlyThenResetResult === undefined ?
               'undefined' : earlyThenResetResult,
            earlyTwoRendersResult: earlyTwoRendersResult,
            protoKeyResult: protoKeyResult,
            returnsUndefined: returns.every((x) => x === undefined)
         };
      }

      return results;
   })();
}

if (require.main === module) {
   const jsPath = process.argv[2] || 'inst/htmlwidgets/igvShiny.js';
   const scenario = process.argv[3] || null;
   runHarness(jsPath, scenario)
      .then((res) => {
         process.stdout.write(JSON.stringify(res, null, 2) + '\n');
      })
      .catch((err) => {
         process.stderr.write(String(err && err.stack ? err.stack : err) + '\n');
         process.exit(1);
      });
}

module.exports = { runHarness };
