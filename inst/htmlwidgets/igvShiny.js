//----------------------------------------------------------------------------------------------------
var executionMode = "devel";
//executionMode = "production";
const igvshiny_log = function(msg)
{
  if(executionMode == "devel")
      console.log(msg);
}
//----------------------------------------------------------------------------------------------------
// Returns a function, that, as long as it continues to be invoked, will not
// be triggered. The function will be called after it stops being called for
// N milliseconds. If `immediate` is passed, trigger the function on the
// leading edge, instead of the trailing.
// from david nemes: https://gist.github.com/nmsdvid/8807205
// used below in the locuschange handler
function debounce(func, wait, immediate) {
   var timeout;
   return function() {
     var context = this, args = arguments;
       clearTimeout(timeout);
       timeout = setTimeout(function() {
	   timeout = null;
	   if (!immediate) func.apply(context, args);
       }, wait);
       if (immediate && !timeout) func.apply(context, args);
   };
} // debounce
//----------------------------------------------------------------------------------------------------

//----------------------------------------------------------------------------------------------------
// Handlers registered through addBrowserMessageHandler dereference the saved
// igv browser. A message that arrives before createBrowser resolves (a slow
// custom genome, or a re-render in progress) used to throw on the undefined
// browser and drop the track silently (#185). Queue it per container and
// replay it, in order, once the browser exists.
var igvPendingMessages = {};
// getGenomicRegion requests with a requestId, per element id (see
// replyGenomicRegion). Declared here, before any handler is registered:
// igvR's shim replays buffered messages as soon as a handler registers.
var igvRegionRequests = {};
// setTrackClickFunction's compiled functions, per element id (see there).
// No prototype: an element id such as "__proto__" or "name" is a plain key.
var igvTrackClickFunctions = Object.create(null);

// Track loads and removals run one after another per igv browser (#208):
// each load handler returns igv.js's loadTrack() promise, and while one is
// in flight the next load or removeTracksByName for that browser waits for
// it to settle. Without this a same-name replacement removes before the
// previous load added its track, and both stay.
// Handlers that read or change tracks (getTrackNames, setTrackHeight,
// saveToSVG) join the same queue, so they never overtake a pending load.
// - Shiny always gets undefined back: its dispatcher awaits a returned
//   promise, which would hold every later message (navigation, other
//   widgets) behind a slow load.
// - The chain lives on the browser object, and a deferred step runs only
//   if that browser is still the one mounted under the element id: a
//   re-render or removal drops the rest of the old render's steps.
// - A step that has not settled after igvTrackStepMs is reported, not
//   released: releasing it would let the next removal run before the slow
//   load adds its track.
var igvTrackStepMs = 60000;
var igvTrackQueueNames = /^(load|removeTracksByName$|getTrackNames$|setTrackHeight$|saveToSVG$)/;

function runTrackStep(elementID, name, fn) {
   if (!igvTrackQueueNames.test(name)) {
      return fn();
   }
   var container = document.getElementById(elementID);
   var browser = container ? container.igvBrowser : undefined;
   if (!browser) {
      fn();
      return undefined;
   }
   function mounted() {
      var c = document.getElementById(elementID);
      return !!c && c.igvBrowser === browser;
   }
   function start() {
      if (!mounted()) {
         igvshiny_log("igv browser replaced before " + name + " ran; dropped");
         return undefined;
      }
      var result;
      try {
         result = fn();
      } catch (e) {
         console.error("igvShiny: " + name + " failed", e);
         return undefined;
      }
      if (!result || typeof result.then !== "function") {
         return undefined;
      }
      var timer = setTimeout(function() {
         console.warn("igvShiny: " + name + " still pending after " + igvTrackStepMs + " ms");
      }, igvTrackStepMs);
      return Promise.resolve(result)
         .catch(function(e) { console.error("igvShiny: " + name + " failed", e); })
         .then(function() { clearTimeout(timer); });
   }
   function setTail(step) {
      browser.igvTrackTail = step;
      step.then(function() {
         if (browser.igvTrackTail === step) browser.igvTrackTail = null;
      });
   }
   var tail = browser.igvTrackTail;
   if (tail) {
      setTail(tail.then(start));
   } else {
      var pending = start();   // idle: run now, as before
      if (pending) setTail(pending);
   }
   return undefined;
}

function addBrowserMessageHandler(name, handler) {
   Shiny.addCustomMessageHandler(name, function(message) {
      var container = document.getElementById(message.elementID);
      if (container && container.igvBrowser) {
         return runTrackStep(message.elementID, name, function() { return handler(message); });
      }
      var status = container ? container.igvStatus : undefined;
      if (status === "failed") {
         console.warn("igvShiny: igv browser failed to start; dropped queued call: " + name);
         return;
      }
      igvshiny_log("igv browser not ready for " + message.elementID + ", queueing " + name);
      var currentRenderId = container ? (container.igvRenderId || 0) : 0;
      var queue = igvPendingMessages[message.elementID] || [];
      queue.push({
         name: name,
         container: container,
         renderId: currentRenderId,
         run: function() {
            return runTrackStep(message.elementID, name, function() { return handler(message); });
         }
      });
      igvPendingMessages[message.elementID] = queue;
   });
}

function flushPendingMessages(elementID) {
   var queue = igvPendingMessages[elementID] || [];
   delete igvPendingMessages[elementID];
   var container = document.getElementById(elementID);
   var currentRenderId = container ? container.igvRenderId : null;
   queue.forEach(function(entry) {
      if (entry.container && entry.container !== container) {
         return;
      }
      if (entry.renderId && currentRenderId && entry.renderId !== currentRenderId) {
         return;
      }
      try {
         entry.run();
      } catch (e) {
         console.error("igvShiny: queued " + entry.name + " failed", e);
      }
   });
}

function dropPendingMessages(elementID) {
   var queue = igvPendingMessages[elementID] || [];
   delete igvPendingMessages[elementID];
   if (queue.length > 0) {
      console.warn("igvShiny: igv browser failed to start; dropped " + queue.length +
                   " queued call(s): " + queue.map(function(e) { return e.name; }).join(", "));
   }
}
//----------------------------------------------------------------------------------------------------
// Generic helper function to merge extra parameters from R into the config object
function mergeExtraParameters(config, message) {
    var handledKeys = Object.keys(config);
    handledKeys.push("elementID", "tbl", "trackName"); // also ignore these top-level message keys

    for (var key in message) {
        // autoscaleGroup -1 is the R default for "no group": igv.js puts any
        // autoscaleGroup it sees into a group and drops autoscale/min/max
        if (key === "autoscaleGroup" && (message[key] === -1 || message[key] === null))
            continue;
        if (message.hasOwnProperty(key) && !handledKeys.includes(key)) {
            config[key] = message[key];
        }
    }
    if (message.trackHeight !== undefined && config.height === undefined) {
        config.height = message.trackHeight;
    }
    return config;
}
//----------------------------------------------------------------------------------------------------
// An app-relative path ("tracks/a.vcf") has to be appended to the app's base
// url, not to window.location.href: on a bookmarked or Connect-routed session
// the href carries a query string ("http://host/?x=1"), and appending gives
// "http://host/?x=1tracks/a.vcf" - the server answers with the app's HTML and
// igv.js silently loads nothing. loadBedTrackFromFile learned this in #88;
// every local-file url is built here so the fix cannot be missed again.
function appUrl(path) {
   return window.location.href.split('?')[0] + path;
}
//----------------------------------------------------------------------------------------------------

HTMLWidgets.widget({

  name: 'igvShiny',
  type: 'output',

  factory: function(el, width, height) {

    var igvWidget = null;
    var currentRenderId = 0;

    return {
      renderValue: function(options) {
         currentRenderId++;
         var renderId = currentRenderId;

         igvshiny_log("---- ~/github/igvShiny/inst/htmlwidgets, renderValue (renderId: " + renderId + ")");
         igvshiny_log("     el: ");
         igvshiny_log(el);
         igvshiny_log("igv.js renderValue, wh: " + width + ", " + height);
         igvshiny_log("--------- options");
         igvshiny_log(options);

         var htmlContainerID = el.id;
         var container = el;
         container.igvRenderId = renderId;
         container.igvStatus = "loading";

         if (igvPendingMessages[htmlContainerID]) {
            var existingQueue = igvPendingMessages[htmlContainerID];
            // Retain startup calls for this element, not a previous instance with the same ID.
            var kept = [];
            var dropped = [];
            existingQueue.forEach(function(entry) {
               if (renderId === 1 && entry.renderId === 0 &&
                   (!entry.container || entry.container === el)) {
                  entry.container = el;
                  entry.renderId = renderId;
                  kept.push(entry);
               } else if (entry.container === el && entry.renderId === renderId) {
                  kept.push(entry);
               } else {
                  dropped.push(entry);
               }
            });
            if (dropped.length > 0) {
               console.warn("igvShiny: dropped " + dropped.length +
                            " queued call(s) from superseded render: " +
                            dropped.map(function(e) { return e.name; }).join(", "));
            }
            if (kept.length > 0) {
               igvPendingMessages[htmlContainerID] = kept;
            } else {
               delete igvPendingMessages[htmlContainerID];
            }
         }

         // Dispose previously active igv.js browser instance if present
         if (igvWidget) {
            try {
               igv.removeBrowser(igvWidget);
            } catch (e) {
               igvshiny_log("error disposing igvWidget: " + e);
            }
            igvWidget = null;
         }
         if (container.igvBrowser && container.igvBrowser !== igvWidget) {
            try {
               igv.removeBrowser(container.igvBrowser);
            } catch (e) {
               igvshiny_log("error disposing container.igvBrowser: " + e);
            }
            container.igvBrowser = null;
         }

         // igv.js 3.x mounts into shadowRoot. Clean up shadow DOM child elements
         // from previous or stalled browser initializations to prevent stacking
         if (el.shadowRoot) {
            while (el.shadowRoot.firstChild) {
               el.shadowRoot.removeChild(el.shadowRoot.firstChild);
            }
         }

         // Clean up light DOM children (e.g. error banners or legacy containers)
         while (el.firstChild) {
            el.removeChild(el.firstChild);
         }

         el.moduleNS = options.moduleNS || "";
         igvshiny_log("fasta: " + options.fasta);
         igvshiny_log("index: " + options.fastaIndex);
         var fullOptions = genomeSpecificOptions(options.genomeName,
                                                 options.stockGenome,
                                                 options.dataMode,
                                                 options.initialLocus,
                                                 options.displayMode,
                                                 parseInt(options.trackHeight),
                                                 options.fasta,
                                                 options.fastaIndex,
                                                 options.annotation,
                                                 options.annotationIndex,
                                                 options.moduleNS,
                                                 options.tracks);

         igvshiny_log("about to createBrowser, trackHeight: " + fullOptions.height);
         igv.createBrowser(el, fullOptions)
             .then(function (browser) {
                // If a newer renderValue was initiated while this browser was loading,
                // discard and dispose this stale browser instance.
                if (renderId !== currentRenderId || document.getElementById(htmlContainerID) !== el) {
                   igvshiny_log("createBrowser fulfilled for stale renderId " + renderId + " (current is " + currentRenderId + "); disposing.");
                   try {
                      igv.removeBrowser(browser);
                   } catch (e) {}
                   return;
                }

                igvshiny_log("createBrowser promise fulfilled");
                igvWidget = browser;
                igvshiny_log("about to save igv browser");
                var c = el;
                c.igvBrowser = browser;
                c.igvStatus = "ready";
                c.chromLocString = options.initialLocus;
                igvWidget.on('locuschange', debounce(function (referenceFrameList){
                   igvshiny_log("---- locuschange, referenceFrameList: ")
                   igvshiny_log(referenceFrameList);
                   // igv.js 3.x fires locuschange with the referenceFrameList; read the
                   // first frame and rebuild the comma-free "chr:start-end" string that
                   // currentGenomicRegion has always emitted, guarding the whole-genome
                   // "all" view (raw start/end are meaningless there).
                   //
                   // The frame start is 0-based internally, while browser.search() reads
                   // its input as 1-based and subtracts one. Emitting the raw value cost
                   // a base per round trip, so an app that reported a region and later
                   // sent it back crept left one step at a time (#126).
                   var chromLocString = chromLocStringFromFrame(referenceFrameList[0]);
                   
                   // Compare against this widget's own last locus, not a global:
                   // two widgets sitting at the same locus would otherwise
                   // suppress each other's currentGenomicRegion event (#126).
                   var container = document.getElementById(htmlContainerID);
                   // the debounce outlives a re-render: a replaced browser
                   // must not report its region over the new one's
                   if(!container || container.igvBrowser !== browser) return;
                   var previousLocString = container.chromLocString;
                   container.chromLocString = chromLocString;
                   var eventNames = currentGenomicRegionEventNames(htmlContainerID);
                   var eventName = eventNames.plain;
                   igvshiny_log("--- calling Shiny.setInputValue:");
   		   igvshiny_log("eventName: " + eventName);
                   igvshiny_log("chromLocString:          " + chromLocString);
                   igvshiny_log("previous chromLocString: " + previousLocString);
                   var newRegion = chromLocString != previousLocString;
                   igvshiny_log("--- new.loc? " + newRegion);
                   if(newRegion){
                      igvshiny_log("--- generating currentGenomicRegion event: " + chromLocString)
                      Shiny.setInputValue(eventName, chromLocString, {priority: "event"});
                      var moduleEventName = eventNames.scoped;
                      if(moduleEventName != eventName){
                         igvshiny_log("moduleEventName: " + moduleEventName);
                         Shiny.setInputValue(moduleEventName, chromLocString, {priority: "event"});
                         }
                      } // if new chromLocString
                 }, 250, false));
                igvWidget.on('trackclick', function (track, popoverData){
                   var x = popoverData;
                   igvshiny_log("--- trackclikc");
                   //igvshiny_log(x)
                       // prepend module namespace to support the github/shinyModules/igvModule.R
                   Shiny.setInputValue(moduleNamespace(options.moduleNS, "trackClick"), x, {priority: "event"})
                       // for use outside of the ShinyModule idiom
                   Shiny.setInputValue("trackClick", x, {priority: "event"})
                   // igv.js uses only the FIRST trackclick handler's return
                   // value, and this is that handler: a custom popover
                   // function must run here, not in a second handler.
                   // Stored per element id (not on the browser) by
                   // setTrackClickFunction, so it survives a re-render.
                   // undefined keeps the igv.js default popover.
                   var fn = igvTrackClickFunctions[htmlContainerID];
                   if (fn) {
                      try {
                         return fn(track, popoverData);
                      } catch (e) {
                         console.error("igvShiny: trackClick function failed", e);
                         return undefined;
                      }
                   }
                   return undefined;
                   }); // on
                Shiny.setInputValue("igvReady", htmlContainerID, {priority: "event"});
                Shiny.setInputValue(moduleNamespace(options.moduleNS, "igvReady"), htmlContainerID, {priority: "event"});
                flushPendingMessages(htmlContainerID);
                serveRegionRequests(htmlContainerID);
                }) // then: promise fulfilled
             .catch(function (error) {
                // If a newer renderValue was initiated while this browser was loading,
                // ignore errors from this superseded render.
                if (renderId !== currentRenderId || document.getElementById(htmlContainerID) !== el) {
                   igvshiny_log("createBrowser failed for stale renderId " + renderId + " (current is " + currentRenderId + "); ignoring.");
                   return;
                }

                var container = el;
                container.igvBrowser = null;
                container.igvStatus = "failed";

                igvshiny_log("createBrowser failed: " + error);
                console.error("igvShiny: Failed to initialize igv.js browser", error);
                dropPendingMessages(htmlContainerID);

                if (el.shadowRoot) {
                   while (el.shadowRoot.firstChild) {
                      el.shadowRoot.removeChild(el.shadowRoot.firstChild);
                   }
                }
                while (el.firstChild) {
                   el.removeChild(el.firstChild);
                }

                var errorDiv = document.createElement("div");
                errorDiv.className = "alert alert-warning igvshiny-error-banner";
                errorDiv.style.margin = "20px";
                errorDiv.style.padding = "16px";
                errorDiv.style.border = "1px solid #ffc107";
                errorDiv.style.borderRadius = "6px";
                errorDiv.style.backgroundColor = "#fff3cd";
                errorDiv.style.color = "#664d03";
                errorDiv.style.fontFamily = "system-ui, -apple-system, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif";

                var errorMsg = (error && error.message) ? error.message : String(error);
                var genomeName = options.genomeName || "specified genome";

                errorDiv.innerHTML =
                   "<h5 style='margin-top:0;margin-bottom:8px;font-weight:600;display:flex;align-items:center;'>" +
                   "<span style='font-size:1.3em;margin-right:8px;'>&#9888;</span> " +
                   "Unable to load genome browser</h5>" +
                   "<p style='margin-bottom:8px;font-size:0.95em;'>" +
                   "Failed to initialize reference genome <strong class='igvshiny-genome-name'></strong>. " +
                   "The remote genome asset server (such as igv.org or UCSC) may be offline, timing out, or unreachable.</p>" +
                   "<div class='igvshiny-error-detail' style='margin-top:10px;padding:8px;background:rgba(0,0,0,0.05);border-radius:4px;font-size:0.85em;font-family:monospace;white-space:pre-wrap;word-break:break-word;'>" +
                   "</div>";

                // textContent, never string concatenation: genomeName and the error text are not HTML (#189)
                errorDiv.querySelector(".igvshiny-genome-name").textContent = genomeName;
                errorDiv.querySelector(".igvshiny-error-detail").textContent = errorMsg;

                container.appendChild(errorDiv);

                var errorPayload = {
                   id: htmlContainerID,
                   genome: options.genomeName,
                   error: (error && error.message) ? error.message : String(error)
                };
                Shiny.setInputValue("igvError", errorPayload, {priority: "event"});
                Shiny.setInputValue(moduleNamespace(options.moduleNS, "igvError"), errorPayload, {priority: "event"});
             });
          },
      resize: function(width, height) {
        // TODO: code to re-render the widget with a new size
        }

    }; // return
  }  // factory
});  // widget
//------------------------------------------------------------------------------------------------------------------------
function moduleNamespace(ns, nameEvent)
{
  return(ns + nameEvent)
}
//------------------------------------------------------------------------------------------------------------
// the region is announced from two places - the locuschange listener and the
// getGenomicRegion handler - and they used to build the module-scoped name
// differently, so a module named anything but "igv" never received the reply
// (#134). Build both names here so the two paths cannot drift again.
function currentGenomicRegionEventNames(elementID, prefix)
{
  prefix = prefix || "currentGenomicRegion.";
  var el = document.getElementById(elementID);
  var ns = (el && el.moduleNS) ? el.moduleNS : "";
  return {
     plain: prefix + elementID,
     scoped: moduleNamespace(ns, prefix) + elementID.replace(ns, "")
     }
}
//------------------------------------------------------------------------------------------------------------
// The comma-free "chr:start-end" string currentGenomicRegion has always
// emitted, built from an igv.js reference frame. The frame start is 0-based,
// the emitted start 1-based (#126); the whole-genome view is "all".
function chromLocStringFromFrame(refFrame)
{
  return (refFrame.chr === "all")
     ? "all"
     : refFrame.chr + ":" + (Math.floor(refFrame.start) + 1) + "-" + Math.round(refFrame.end);
}
//------------------------------------------------------------------------------------------------------------
// A stock genome is normally requested by bare id and igv.js resolves it
// against https://igv.org/genomes/genomes3.json. For the human genomes every
// asset that registry names - sequence, cytobands and the RefSeq annotation
// alike - sits on hgdownload.soe.ucsc.edu, and the browser draws nothing until
// they arrive. Two things go wrong there:
//
//   - the RefSeq track it ships is whole-genome and unindexed, so igv.js pulls
//     ~25 MB down before the first gene appears, however small the locus;
//   - hgdownload throttles hard. Measured 2026-08-06: 35 s for a 1 kB range
//     request and 60 s timeouts, while the same bytes came off igv.org in 0.5 s.
//
// Together that is a browser which looks hung for half a minute on startup,
// reported against the public demo. The URLs below carry the same data from
// igv.org and the igv.org.genomes bucket, and the annotation is the
// tabix-indexed build, so startup reads a few kB covering the visible locus
// instead of the whole genome.
//
// mm10 stays on the registry id on purpose: the bucket has its indexed RefSeq
// but no cytoband file, and losing the ideogram to gain startup time is the
// worse trade.
function pinnedReference(genomeName)
{
  var chromosomeOrder =
      "chr1,chr2,chr3,chr4,chr5,chr6,chr7,chr8,chr9,chr10,chr11,chr12," +
      "chr13,chr14,chr15,chr16,chr17,chr18,chr19,chr20,chr21,chr22,chrX,chrY";

  var refseqTrack = function(stem){
     return {
        name: "Refseq Genes",
        format: "refgene",
        url: stem + ".sorted.txt.gz",
        indexURL: stem + ".sorted.txt.gz.tbi",
        indexed: true,
        removable: false,
        order: 1000000,
        infoURL: "https://www.ncbi.nlm.nih.gov/gene/?term=$$"
        };
     };

  var references = {
     hg19: {
        id: "hg19",
        name: "Human (GRCh37/hg19)",
        twoBitURL: "https://igv.org/genomes/data/hg19/hg19.2bit",
        chromSizesURL: "https://igv.org/genomes/data/hg19/hg19.chrom.sizes",
        cytobandURL: "https://igv.org/genomes/data/hg19/cytoBand.txt.gz",
        aliasURL: "https://s3.amazonaws.com/igv.org.genomes/hg19/hg19_alias.tab",
        chromosomeOrder: chromosomeOrder,
        tracks: [refseqTrack("https://s3.amazonaws.com/igv.org.genomes/hg19/ncbiRefSeq")]
        },
     hg38: {
        id: "hg38",
        name: "Human (GRCh38/hg38)",
        twoBitURL: "https://igv.org/genomes/data/hg38/hg38.2bit",
        chromSizesURL: "https://igv.org/genomes/data/hg38/hg38.chrom.sizes",
        cytobandURL: "https://igv.org/genomes/data/hg38/cytoBandIdeo.txt.gz",
        aliasURL: "https://s3.amazonaws.com/igv.org.genomes/hg38/hg38_alias.tab",
        chromosomeOrder: chromosomeOrder,
        tracks: [refseqTrack("https://s3.amazonaws.com/igv.org.genomes/hg38/ncbiRefSeq")]
        }
     };

  return references.hasOwnProperty(genomeName) ? references[genomeName] : null;
}
//------------------------------------------------------------------------------------------------------------
function genomeSpecificOptions(genomeName, stockGenome, dataMode, initialLocus, displayMode, trackHeight,
                               fasta, fastaIndex, annotation, annotationIndex, moduleNS, tracks)
{
    if(stockGenome){
       igvOptions = {
         locus: initialLocus,
         height: trackHeight,
         minimumBases: 5,
         flanking: 1000,
	       name: genomeName,
         showRuler: true
         };
       // Stock genomes are requested by bare id: igv.js 3.x looks the id up in
       // https://igv.org/genomes/genomes3.json, which carries a working twoBit
       // sequence for every genome igvShiny offers (issue #107). The human
       // genomes are the exception - see pinnedReference above.
       var pinned = pinnedReference(genomeName);
       if(pinned){
          igvOptions.reference = pinned;
       } else {
          igvOptions.genome = genomeName;
       }
       if (tracks && tracks.length > 0) {
          igvOptions.tracks = tracks;
       }
       return(igvOptions)
       }

    // everything below this point is reached only for a custom genome: a stock
    // one has already returned above

    var localCustomGenome_options = {
        locus: initialLocus,
        flanking: 1000,
        showRuler: true,
        minimumBases: 5,
        reference:{
            id: genomeName,
            fastaURL: appUrl(fasta),
            indexURL: appUrl(fastaIndex),
            indexed:  (fastaIndex == null)  ? false : true
            }
        }; // localCustomGenome_options

    var remoteCustomGenome_options = {
        locus: initialLocus,
        flanking: 1000,
        showRuler: true,
        minimumBases: 5,
        
        reference: {
            id: genomeName,
            fastaURL: fasta,
            indexURL: fastaIndex,
            indexed:  (fastaIndex == null)  ? false : true
            }
        }; // remoteCustomGenome_options

    if(annotation != null){
        var annotationTrack = {
            "type": "annotation",
            "format": "gff3",
            "name": "GENES",
            "height": 200,
            "order": Number.MAX_VALUE}
        // with indexURL igv.js reads only the visible locus, by Range requests;
        // without an index no key is added (#174)
        if(dataMode == "http"){
           remoteCustomGenome_options.reference.tracks = [annotationTrack];
           remoteCustomGenome_options.reference.tracks[0].url = annotation;
           if(annotationIndex != null){
              annotationTrack.indexURL = annotationIndex;
              }
           }
        if(dataMode == "localFiles"){
           localCustomGenome_options.reference.tracks = [annotationTrack];
           localCustomGenome_options.reference.tracks[0].url = appUrl(annotation);
           if(annotationIndex != null){
              annotationTrack.indexURL = appUrl(annotationIndex);
              }
           }
        } // if annotation (gff3) supplied
    
    // The Gencode v18 track this used to carry came from the
    // igv.broadinstitute.org s3 bucket, which now answers 403. The registry
    // entry for hg19 ships a RefSeq All track, so the annotation comes with the
    // bare id and there is nothing left for us to pin (issue #143)
    var hg19_options = {
        locus: initialLocus,
        flanking: 1000,
        showRuler: true,
        minimumBases: 5,
        genome: "hg19"
        }; // hg19_options


    var hg38_options = {
        locus: initialLocus,
        height: 200,
        //autoHeight: true,
        minimumBases: 5,
        flanking: 1000,
	      name: "foo",
        showRuler: true,
        genome: "hg38"
        }; // hg38_options


    var mm10_options = {
        locus: initialLocus,
        flanking: 2000,
        minimumBases: 5,
        showRuler: true,
        genome: "mm10"
        }; // mm10_options
    
    // tair10 is in the igv.js registry, sequence and RefSeq annotation included,
    // so the bare id replaces the fasta we used to host ourselves - it has been
    // answering 404 since the igvr paths were cleared (issue #143). The registry
    // entry carries an aliasURL, so data named chr1 or 1 still resolves; what
    // changes is the displayed name, the RefSeq accession (NC_003070.9 ...).
    // The annotation now comes from the registry as "RefSeq All" rather than the
    // "Genes TAIR10" track this config used to carry, so code addressing it by
    // the old name - removeTracksByName above all - no longer matches anything
    var tair10_options = {
        locus: initialLocus,
        flanking: 2000,
	      showKaryo: false,
        showNavigation: true,
        minimumBases: 5,
        showRuler: true,
        genome: "tair10"
    }; // tair10_options

    // rhos is in no igv.js registry, but UCSC publishes the same assembly as an
    // assembly hub, so the sequence and the genes come from there instead of
    // from us. GCF_000012905.2 is ASM1290v2, the accession the old self-hosted
    // filenames already carried (issue #143)
    var rhos_hub = "https://hgdownload.soe.ucsc.edu/hubs/GCF/000/012/905/GCF_000012905.2";
    var rhos_options = {
        locus: initialLocus,
        flanking: 2000,
	showKaryo: false,
        showNavigation: true,
        minimumBases: 5,
        showRuler: true,
        reference: {id: "GCF_000012905.2",
                    name: "R. sphaeroides 2.4.1 (ASM1290v2)",
                    twoBitURL: rhos_hub + "/GCF_000012905.2.2bit",
                    aliasURL: rhos_hub + "/GCF_000012905.2.chromAlias.txt",
                    chromSizesURL: rhos_hub + "/GCF_000012905.2.chrom.sizes.txt"
                   },
        tracks: [
            {name: 'Genes',
             format: 'bigbed',
             visibilityWindow: 500000,
             url: rhos_hub + "/bbi/GCF_000012905.2_ASM1290v2.ncbiGene.bb",
             color: "darkred",
             height: trackHeight,
             displayMode: displayMode
            }
        ]
    }; // rhos_options
    
    var igvOptions = null;
    
    switch(genomeName) {
    case "hg19":
        igvOptions = hg19_options;
        break;
    case "hg38":
        igvshiny_log("hg38 options, trackHeight: " + hg38_options.height);
        igvOptions = hg38_options;
        break;
    case "mm10":
        igvOptions = mm10_options;
        break;
    case "tair10":
        igvOptions = tair10_options;
        break;
    case "rhos":
        igvOptions = rhos_options;
        break;
        } // switch on genomeName

    if(!stockGenome){
       switch(dataMode){
       case "http":
          igvOptions = remoteCustomGenome_options;
          break;
       case "localFiles":
          igvOptions = localCustomGenome_options;
          break;
          }
       } // switch on dataMode, for a non-stock (custom) genome

    if (igvOptions && tracks && tracks.length > 0) {
        igvOptions.tracks = tracks;
    }
    return(igvOptions)

} // genomeSpecificOptions
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("showGenomicRegion",

    function(message) {
        var elementID = message.elementID;
        var container = document.getElementById(elementID);
        var igvBrowser = container.igvBrowser;
        // chromLocString is left to the locuschange handler: setting it here,
        // before the async search lands, made a request already in the emitted
        // "chr:start-end" form look like a duplicate, and currentGenomicRegion
        // never fired for it.
        // Searches on one browser run one after another: igv.js moves to
        // whichever search lands last, so two in flight let a slow first one
        // (a gene name looked up remotely, a whole chromosome) undo the
        // second. A getGenomicRegion request with a requestId waits for this
        // chain. A failed search is logged and does not stop the next one;
        // a queued search is dropped if the browser was re-rendered.
        var previous = (container.igvSearch && container.igvSearch.browser === igvBrowser)
           ? container.igvSearch.done : Promise.resolve();
        var search = previous
           .then(function() {
              if (container.igvBrowser !== igvBrowser) return undefined;
              return igvBrowser.search(message.region);
           })
           .catch(function(err) { console.warn("igvShiny: search failed: " + err); });
        container.igvSearch = {browser: igvBrowser, done: search};
        serveRegionRequests(elementID);
        });

//------------------------------------------------------------------------------------------------------------------------
Shiny.addCustomMessageHandler("getGenomicRegion",

    function(message) {
       if (message.requestId !== undefined && message.requestId !== null) {
          return replyGenomicRegion(message);
       }
       var elementID = message.elementID;
       // Read the view itself: until the first locuschange the cached
       // chromLocString is the initialLocus as the app gave it, so a widget
       // started at "TP53" answered with the gene name, not a region.
       var container = document.getElementById(elementID);
       var frames = container.igvBrowser ? container.igvBrowser.referenceFrameList : null;
       var currentValue = (frames && frames.length > 0)
          ? chromLocStringFromFrame(frames[0])
          : container.chromLocString;
       // The locuschange handler skips a region equal to the last one sent, so
       // record this one, or a quick return to the previous region is lost.
       container.chromLocString = currentValue;
       igvshiny_log("current chromLocString: " + currentValue)
       var eventNames = currentGenomicRegionEventNames(elementID);
       igvshiny_log("--- calling Shiny.setInputValue:");
       igvshiny_log("eventName: " + eventNames.plain);
       igvshiny_log("chromLocString: " + currentValue)
       Shiny.setInputValue(eventNames.plain, currentValue, {priority: "event"});
       if(eventNames.scoped != eventNames.plain){
          igvshiny_log("moduleEventName: " + eventNames.scoped);
          Shiny.setInputValue(eventNames.scoped, currentValue, {priority: "event"});
          }
       })

//------------------------------------------------------------------------------------------------------------------------
// getGenomicRegion with a requestId: a caller that blocks on the answer (igvR)
// cannot tell a reply from a locuschange event or a late reply to an earlier
// request on currentGenomicRegion.<id>, and the cached chromLocString lags the
// view by the locuschange debounce. Such requests wait in a list per element
// id, which outlives re-renders and element replacement, and are answered from
// the view itself, on their own input currentGenomicRegionReply.<id> with the
// id echoed, by whoever first sees the mounted browser with no search pending:
// this handler, a settled search, or a new browser becoming ready.

function replyGenomicRegion(message)
{
   var queue = igvRegionRequests[message.elementID] || [];
   queue.push(message);
   igvRegionRequests[message.elementID] = queue;
   serveRegionRequests(message.elementID);
}

function serveRegionRequests(elementID)
{
   var container = document.getElementById(elementID);
   var browser = container ? container.igvBrowser : null;
   if (!browser || !(igvRegionRequests[elementID] || []).length) {
      return;   // served when a browser for this element becomes ready
   }
   var search = (container.igvSearch && container.igvSearch.browser === browser)
      ? container.igvSearch : null;
   Promise.resolve(search ? search.done : undefined).then(function() {
      var now = document.getElementById(elementID);
      // re-rendered, replaced, or a newer search issued meanwhile: serve
      // again for what is mounted now (it may already be ready and idle);
      // no browser yet: the ready hook serves. Whoever answers takes the
      // whole queue, so no request is answered twice.
      var latest = (now && now.igvSearch && now.igvSearch.browser === browser)
         ? now.igvSearch : null;
      if (!now || now.igvBrowser !== browser || latest !== search) {
         return serveRegionRequests(elementID);
      }
      var pending = igvRegionRequests[elementID] || [];
      delete igvRegionRequests[elementID];
      if (!pending.length) return;
      var frames = browser.referenceFrameList;
      var region = (frames && frames.length > 0)
         ? chromLocStringFromFrame(frames[0])
         : now.chromLocString;
      var names = currentGenomicRegionEventNames(elementID,
                                                 "currentGenomicRegionReply.");
      pending.forEach(function(message) {
         var reply = {requestId: message.requestId, region: region};
         Shiny.setInputValue(names.plain, reply, {priority: "event"});
         if(names.scoped != names.plain){
            Shiny.setInputValue(names.scoped, reply, {priority: "event"});
            }
         });
      });
}

//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("removeTracksByName",

   function(message){
       var elementID = message.elementID;
       var igvBrowser = document.getElementById(elementID).igvBrowser;
       var trackNames = message.trackNames;
       igvshiny_log("=== removeTracksByName")
       igvshiny_log(trackNames)
       if(typeof(trackNames) == "string")
           trackNames = [trackNames];
       var count = igvBrowser.trackViews.length;

       for(var i=(count-1); i >= 0; i--){
          var trackView = igvBrowser.trackViews[i];
          var trackViewName = trackView.track.name;
          var matched = trackNames.indexOf(trackViewName) >= 0;
          igvshiny_log(" is " + trackViewName + " in " + JSON.stringify(trackNames) + "? " + matched);
          if (matched){
             igvBrowser.removeTrack(trackView.track);
             } // if matched
          } // for i

})  // removeTrackByName
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadGenomeAnnotationTrackFromFile",

   function(message){
       igvshiny_log("=== loadGenomeAnnotationTrackFromFile");
       igvshiny_log(message);
       var elementID = message.elementID;
       var igvBrowser = document.getElementById(elementID).igvBrowser;

       var uri = appUrl("tracks/" + message.filename);
       var config = {format: "gff3",
                     name: "gff3 track",
                     url: uri,
                     type: "annotation",
                     order: Number.MAX_VALUE,
                     indexed: false,
                     displayMode: "EXPANDED",
                     sourceType: "file",
                     color: "lightGreen",
		     height: 50
                     };
      config = mergeExtraParameters(config, message);
      return igvBrowser.loadTrack(config);
      }


);
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadBedTrack",

   function(message){
      igvshiny_log("=== loadBedTrack");
      igvshiny_log(message)
      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;
      var trackName = message.trackName;
      var tbl = message.tbl;
      var color = message.color;
      var trackHeight = message.trackHeight;

      var config = {format: "bed",
                    name: trackName,
                    type: "annotation",
                    order: Number.MAX_VALUE,
                    features: tbl,
                    indexed: false,
                    displayMode: "EXPANDED",
                    color: color,
                    height: trackHeight
                    };
      config = mergeExtraParameters(config, message);
      return igvBrowser.loadTrack(config);
      }


);
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadBedTrackFromFile",

   function(message){
      igvshiny_log("=== loadBedTrackFromFile");
      igvshiny_log(message)
      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;
      var trackName = message.trackName;
      var bedFile = message.bedFilepath;
      var dataURL = appUrl(bedFile);
      igvshiny_log("dataURL: " + dataURL);

      var color = message.color;
      var trackHeight = message.trackHeight;

      var config = {format: "bed",
                    name: trackName,
                    type: "annotation",
                    order: Number.MAX_VALUE,
                    url: dataURL,
                    indexed: false,
                    // igvShiny writes this file with tabs; by default
                    // igv.js splits at any whitespace, cutting names with
                    // spaces and shifting score and strand
                    delimiter: "\t",
                    // loadTrack(<annotation track>) sends its displayMode
                    // slot; the other bed loaders never do and stay EXPANDED
                    displayMode: message.displayMode || "EXPANDED",
                    color: color,
                    height: trackHeight
                    };
      config = mergeExtraParameters(config, message);
      return igvBrowser.loadTrack(config);
      }


);
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadBedpeTrackFromFile",

   function(message){
      igvshiny_log("=== loadBedpeTrackFromFile");
      var igvBrowser = document.getElementById(message.elementID).igvBrowser;
      var dataURL = appUrl(message.bedpeFilepath);

      var config = {format: "bedpe",
                    name: message.trackName,
                    type: "interact",
                    order: Number.MAX_VALUE,
                    url: dataURL,
                    color: message.color,
                    height: message.trackHeight
                    };
      config = mergeExtraParameters(config, message);
      return igvBrowser.loadTrack(config);
      }

);
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadTrackConfig",

   // loadTrack(session, id, <list>): the message body is an igv.js track
   // config already filtered by the R allowlist, so it is loaded as sent;
   // only a missing order is filled in, as every other handler sets one
   function(message){
      igvshiny_log("=== loadTrackConfig");
      var igvBrowser = document.getElementById(message.elementID).igvBrowser;
      var config = mergeExtraParameters({}, message);
      if (config.order === undefined) {
         config.order = Number.MAX_VALUE;
      }
      return igvBrowser.loadTrack(config);
      }

);
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadBedGraphTrack",

   function(message){
      igvshiny_log("=== loadBedGraphTrack");
      igvshiny_log(message)
      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;
      var trackName = message.trackName;
      var tbl = message.tbl;
      var color = message.color;
      var trackHeight = message.trackHeight;
      var autoscale = message.autoscale;
      var min = message.min;
      var max = message.max;
            

      var config = {format: "bedgraph",
                    name: trackName,
                    type: "wig",
                    order: Number.MAX_VALUE,
                    features: tbl,
                    indexed: false,
                    displayMode: "EXPANDED",
                    color: color,
                    height: trackHeight,
                    autoscale: autoscale,
                    min: min,
                    max: max
                    };
      config = mergeExtraParameters(config, message);
      console.log("--- loading bedGraphTrack");
      console.log(config)
      return igvBrowser.loadTrack(config);
      }

);
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadBedGraphTrackFromURL",

   function(message){
      igvshiny_log("=== loadBedGraphTrackFromURL");
      igvshiny_log(message)
      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;
      var trackName = message.trackName;
      var color = message.color;
      var trackHeight = message.trackHeight;
      var autoscale = message.autoscale;
      var min = message.min;
      var max = message.max;
      var url = message.url;       

      var config = {type: "wig",
                    name: trackName,
                    url: url,
                    order: Number.MAX_VALUE,
                    color: color,
                    autoscale: autoscale,
                    min: min,
                    max: max
                    //height: trackHeight
                    };

     // type: "wig",
     // name: "CTCF",
     // url: "https://www.encodeproject.org/files/ENCFF356YES/@@download/ENCFF356YES.bigWig",
     // min: "0",
     // max: "30",
     // color: "rgb(0, 0, 150)",


      console.log("--- loading bedGraphTrackFromURL");
      console.log(config)
      config = mergeExtraParameters(config, message);
      return igvBrowser.loadTrack(config);
      }

); // loadBedGraphTrackFromURL
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadSegTrack",

   function(message){
      igvshiny_log("=== loadSegTrack");
      igvshiny_log(message);
      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;
      var trackName = message.trackName;
      var bedFeatures = message.tbl;
      igvshiny_log("--- about to assign seg config")

      var config = {type: "seg",
		    format: "seg",
                    name: trackName,
                    order: Number.MAX_VALUE,
                    features: bedFeatures,
                    indexed: false,
                    displayMode: "EXPANDED",
                    //sourceType: "file",
                    height: 50
                    };
      igvshiny_log("--- about to  loadTrack seg")
      config = mergeExtraParameters(config, message);
      return igvBrowser.loadTrack(config);
      }


);
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadVcfTrack",

   function(message){

      igvshiny_log("=== loadVcfTrack");
      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;
      var trackName = message.trackName;
      var vcfFile = message.vcfDataFilepath;
      var dataURL = appUrl(message.vcfDataFilepath);
      igvshiny_log("dataURL: " + dataURL);

      var config = {format: "vcf",
                     name: trackName,
                     url: dataURL,
                     order: Number.MAX_VALUE,
                     indexed: false,
                     // loadTrack(<VariantTrack>) sends these three slots;
                     // loadVcfTrack never does and keeps the defaults
                     displayMode: message.displayMode || "EXPANDED",
                     sourceType: "file",
                     height: message.height !== undefined ?
                             message.height : 100,
                     visibilityWindow: message.visibilityWindow !== undefined ?
                                       message.visibilityWindow : 1000000,
                     //homvarColor: homvarColor,
                     //hetvarColor: hetvarColor,
                     //homrefColor: homrefColor,
                     //color: locationColor,
                     type: "variant"
                    };


       config = mergeExtraParameters(config, message);
       return igvBrowser.loadTrack(config);
       }


);
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadGwasTrack",

   function(message){

      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;
      var trackName = message.trackName;
      var tbl = message.tbl;
      var color = message.color;
      var trackHeight = message.trackHeight;
      var autoscale = message.autoscale;
      var min = message.min;
      var max = message.max;

      var gwasFile = message.gwasDataFilepath;
      var dataURL = appUrl(gwasFile);
      igvshiny_log("dataURL: " + dataURL);

      var config = {format: "gwas",
                    type: "gwas",
                    name: trackName,
                    order: Number.MAX_VALUE,
		    url: dataURL,
                    indexed: false,
                    displayMode: "EXPANDED",
                    height: trackHeight,
                    autoscale: autoscale,
                    min: min,
                    max: max
                    };
      config = mergeExtraParameters(config, message);
      return igvBrowser.loadTrack(config);
      }

); // loadGwasTrack
//------------------------------------------------------------------------------------------------------------------------
// either local url (pointing to a just-written data.frame) or a remote url
addBrowserMessageHandler("loadGwasTrackFlexibleSource",

   function(message){

      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;
      var dataMode = message.dataMode;
      var trackName = message.trackName;
      var url = message.dataUrl;
      var trackHeight = message.trackHeight;
      var autoscale = message.autoscale;
      var min = message.min;
      var max = message.max;

      if(dataMode == "local.url")
          url = appUrl(url);

      igvshiny_log("loadGwasTrackFlexibleSource, url: " + url)

      var config = {format: "gwas",
                    type: "gwas",
                    name: trackName,
                    order: Number.MAX_VALUE,
		    url: url,
                    indexed: false,
                    displayMode: "EXPANDED",
                    height: trackHeight,
                    autoscale: autoscale,
                    min: min,
                    max: max
                    };
      config = mergeExtraParameters(config, message);
      return igvBrowser.loadTrack(config);
      }

); // loadGwasTrackFlexibleSource
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadBamTrackFromURL",

   function(message){
      igvshiny_log("=== loadBamTrack");
      igvshiny_log(message)
      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;
      var trackName = message.trackName;
      var bamFile = message.bam;
      var baiFile = message.index;
      var displayMode = message.displayMode;
      var showAllBases = message.showAllBases;

      var config = {format: "bam",
                    name: trackName,
                    displayMode: displayMode,
                    showAllBases: showAllBases,
                    url: bamFile,
                    indexURL: baiFile,
                    type: "alignment",
		    order: Number.MAX_VALUE
                    };
      config = mergeExtraParameters(config, message);
      return igvBrowser.loadTrack(config);
      }

);
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadBamTrackFromLocalData",

   function(message){
      igvshiny_log("=== loadBamTrackFromLocalData");
      igvshiny_log(message)
      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;
      var dataURL = appUrl(message.bamDataFilepath);
      var trackName = message.trackName;
      var displayMode = message.displayMode;

      var config = {format: "bam",
                    name: trackName,
                    displayMode: displayMode,
                    url: dataURL,
                    type: "alignment",
  		    order: Number.MAX_VALUE
                    };
      config = mergeExtraParameters(config, message);
      return igvBrowser.loadTrack(config);
      }


);
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadCramTrackFromURL",

   function(message){
      igvshiny_log("=== loadCramTrackFromURL");
      igvshiny_log(message)
      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;
      var trackName = message.trackName;
      var cram = message.cram;
      var index = message.index

      var config = {format: "cram",
                    name: trackName,
                    url: cram,
                    indexURL: index,
                    type: "alignment",
		    order: Number.MAX_VALUE
                    };
      config = mergeExtraParameters(config, message);
      return igvBrowser.loadTrack(config);
      }

);
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadGFF3TrackFromURL",

   function(message){
      igvshiny_log("=== loadGFF3TrackFromURL");
      igvshiny_log(message)
      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;

      var indexedData = message.indexURL.length > 0;
       
       var config = {type: "annotation",
                     format: "gff3",
                     name: message.trackName,
                     url: message.dataURL,
                     indexURL: message.indexURL,
                     indexed: indexedData,
                     displayMode: message.displayMode,
                     visibilityWindow: message.visibilityWindow,
                     order: Number.MAX_VALUE,
                     height: message.trackHeight};
       
      if(Object.keys(message.colorTable).length > 0 && message.colorByAttribute.length > 0){
         config.colorTable = message.colorTable;
         config.colorBy = message.colorByAttribute;
         }
      else{
         config.color=message.color;
         }
       
       config = mergeExtraParameters(config, message);
       return igvBrowser.loadTrack(config)
       igvshiny_log("=== after loadTrack, loadGFF3TrackFromURL")
     } // function

); // loadGFF3TrackFromURL
//----------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadGFF3TrackFromLocalData",

   function(message){
      igvshiny_log("=== loadGFF3TrackFromLocalData");
      igvshiny_log(message)

      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;
      var dataURL = appUrl(message.filePath);

       var config = {type: "annotation",
                     format: "gff3",
                    //nameField: "gene",
                    name: message.trackName,
                    url: dataURL,
                    indexed: false,
                    displayMode: message.displayMode,
                    visibilityWindow: message.visibilityWindow,
                    order: Number.MAX_VALUE,
                    height: message.trackHeight};
       
      if(Object.keys(message.colorTable).length > 0 && message.colorByAttribute.length > 0){
         config.colorTable = message.colorTable;
         config.colorBy = message.colorByAttribute;
         }
      else{
         config.color=message.color;
         }

       config = mergeExtraParameters(config, message);
       return igvBrowser.loadTrack(config)
      } // function

);  // loadGFF3TrackFromLocalData
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("loadSpliceJunctionTrackFromURL",

   function(message){
      igvshiny_log("=== loadSpliceJunctionTrackFromURL");
      igvshiny_log(message)
      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;

      // "junction" is the registered type; "junctions" and "spliceJunctions"
      // are aliases igv.js normalizes onto it. An unindexed bed has to say so
      // through "indexed": on an empty indexURL igv.js otherwise guesses
      // url + ".tbi" and fails on a file that is not there
      var indexedData = message.indexURL.length > 0;

      var config = {type: "junction",
                    format: "bed",
                    name: message.trackName,
                    url: message.url,
                    indexURL: message.indexURL,
                    indexed: indexedData,
                    displayMode: message.displayMode,
                    order: Number.MAX_VALUE,
                    height: message.trackHeight};

      config = mergeExtraParameters(config, message);
      return igvBrowser.loadTrack(config);
      } // function

);  // loadSpliceJunctionTrackFromURL
//------------------------------------------------------------------------------------------------------------------------
// Splice junctions derived from the alignments an alignment track has loaded
// (#149). igv.js draws junctions only from a junction file; this counts the
// N (skip) gaps of the loaded reads, as desktop IGV does, and hands the result
// to a junction track as in-memory features. Only the loaded window is
// counted, so the counts follow the view, not the whole file.
function junctionStrand(alignment) {
   var xs = typeof alignment.getTag === "function" ? alignment.getTag("XS") : undefined;
   return (xs === "+" || xs === "-") ? xs : ".";
}

function junctionsFromAlignments(alignments, uniqueMappingQuality) {
   var byKey = new Map();
   alignments.forEach(function(a) {
      if (!a || !a.gaps || !a.blocks) return;
      var unique = typeof a.mq === "number" && a.mq !== 255 && a.mq >= uniqueMappingQuality;
      var strand = junctionStrand(a);
      a.gaps.forEach(function(g) {
         if (!g || g.type !== "N" || !(g.len > 0)) return;   // D (deletion) is no junction
         var end = g.start + g.len, left = 0, right = 0;
         a.blocks.forEach(function(b) {
            if (!b || b.type === "S" || b.type === "H" || b.type === "I") return;
            if (b.start + b.len === g.start && b.len > left) left = b.len;
            if (b.start === end && b.len > right) right = b.len;
         });
         var key = a.chr + ":" + g.start + ":" + end + ":" + strand;
         var j = byKey.get(key);
         if (!j) {
            j = {chr: a.chr, start: g.start, end: end, strand: strand, unique: 0, multi: 0, overhang: 0};
            byKey.set(key, j);
         }
         if (unique) j.unique++; else j.multi++;
         j.overhang = Math.max(j.overhang, Math.min(left, right));
      });
   });
   return Array.from(byKey.values()).map(function(j) {
      return {chr: j.chr, start: j.start, end: j.end, strand: j.strand,
              score: j.unique + j.multi,
              attributes: {uniquely_mapped: String(j.unique),
                           multi_mapped: String(j.multi),
                           maximum_spliced_alignment_overhang: String(j.overhang)}};
   });
}

// Reads the alignment track has loaded for the views it is drawing. A
// viewport past the track's visibility window keeps its old cache but shows
// nothing, so it adds nothing here either. Pairs (viewAsPairs) are unwrapped
// into their mates, which carry the CIGAR. Two loci over the same region hold
// the same reads, so records are deduplicated ACROSS viewports only: per key
// (with the read group, as each viewport downsamples on its own) the count
// from the viewport holding the most is kept. Within one viewport every
// record counts, even two that look alike.
function loadedAlignments(track) {
   var best = new Map();
   var window = track.visibilityWindow;
   track.trackView.viewports.forEach(function(vp) {
      var rf = vp.referenceFrame;
      if (window > 0 && rf && rf.bpPerPixel * vp.getWidth() > window) return;
      var c = vp.cachedFeatures;
      if (!c || typeof c.allAlignments !== "function") return;
      var local = new Map();
      function add(a) {
         if (!a) return;
         var rg = typeof a.getTag === "function" ? a.getTag("RG") : undefined;
         var k = JSON.stringify([a.chr, a.start, a.readName, a.flags, a.cigar, rg]);
         if (!local.has(k)) local.set(k, []);
         local.get(k).push(a);
      }
      c.allAlignments().forEach(function(a) {
         if (a && a.paired && a.firstAlignment) {
            add(a.firstAlignment);
            add(a.secondAlignment);
         } else {
            add(a);
         }
      });
      local.forEach(function(list, k) {
         if (!best.has(k) || best.get(k).length < list.length) best.set(k, list);
      });
   });
   var all = [];
   best.forEach(function(list) { all.push.apply(all, list); });
   return all;
}

function findAlignmentTrack(igvBrowser, name) {
   return igvBrowser.tracks.find(function(t) { return t.type === "alignment" && t.name === name; });
}

addBrowserMessageHandler("loadSpliceJunctionTrackFromAlignments",

   function(message){
      igvshiny_log("=== loadSpliceJunctionTrackFromAlignments");
      igvshiny_log(message)
      var elementID = message.elementID;
      var igvBrowser = document.getElementById(elementID).igvBrowser;
      var source = message.alignmentTrackName;
      var mq = message.uniqueMappingQuality;
      if (!findAlignmentTrack(igvBrowser, source)) {
         console.warn("igvShiny: no alignment track named " + source + "; junctions not loaded");
         return;
      }
      function count() {
         var at = findAlignmentTrack(igvBrowser, source);
         return at ? junctionsFromAlignments(loadedAlignments(at), mq) : [];
      }
      var config = {type: "junction",
                    name: message.trackName,
                    features: count(),
                    displayMode: message.displayMode,
                    visibilityWindow: -1,
                    order: Number.MAX_VALUE,
                    height: message.trackHeight};
      config = mergeExtraParameters(config, message);
      delete config.alignmentTrackName;
      delete config.uniqueMappingQuality;

      return igvBrowser.loadTrack(config).then(function(jt) {
         var container = document.getElementById(elementID);
         if (!jt || !container || container.igvBrowser !== igvBrowser) return;
         if (igvBrowser.tracks.indexOf(jt) < 0) return;   // removed while loading
         // Recount when the source loads a region, when the view moves (it
         // may leave the source's visibility window, which loads nothing) and
         // when the source goes away. The source is looked up by name each
         // time, so a bam reloaded under the same name keeps feeding this
         // track. igv.js spreads the event arguments: a handler gets the
         // viewport, the frame list or the removed track.
         function recount() {
            var fs = count();
            jt.config.features = fs;   // what a saved session would write
            jt.featureSource.updateFeatures(fs);
            jt.clearCachedFeatures();
            jt.updateViews();
         }
         function onLoaded(vp) {
            var t = vp && vp.trackView ? vp.trackView.track : undefined;
            if (t && t.type === "alignment" && t.name === source) recount();
         }
         function onRemoved(t) {
            if (t === jt) {
               // after this dispatch: the emitter walks the live handler
               // array, and removing from it now would skip the next observer
               setTimeout(function() {
                  igvBrowser.off("featuresloaded", onLoaded);
                  igvBrowser.off("locuschange", recount);
                  igvBrowser.off("trackremoved", onRemoved);
               }, 0);
            } else if (t && t.type === "alignment" && t.name === source) {
               recount();
            }
         }
         igvBrowser.on("featuresloaded", onLoaded);
         igvBrowser.on("locuschange", recount);
         igvBrowser.on("trackremoved", onRemoved);
         recount();   // the source may have changed while the track loaded
      });
      } // function

);  // loadSpliceJunctionTrackFromAlignments
//------------------------------------------------------------------------------------------------------------------------
// Reply helper for the requesting handlers below (getTrackNames, saveToSVG).
// prefix carries its trailing dot, as in currentGenomicRegionEventNames:
// "trackNamesReply." for a request with an id, "trackNames." for the event
// form. Both the plain and the module-scoped input are set, exactly as the
// region reply does (#134, #207).
function sendIgvReply(elementID, prefix, value)
{
   var names = currentGenomicRegionEventNames(elementID, prefix);
   Shiny.setInputValue(names.plain, value, {priority: "event"});
   if (names.scoped != names.plain) {
      Shiny.setInputValue(names.scoped, value, {priority: "event"});
   }
}
//------------------------------------------------------------------------------------------------------------------------
// getTrackNames: igv.js has no such method; the names come off the browser's
// track views, which reorderTracks() keeps in display order. Views without a
// name (the ideogram has none, the ruler has "") are left out, so the result
// lists only user-visible, named tracks. The handler runs
// in the track queue (runTrackStep), so a request sent right after loadTrack
// waits for that load and lists the new track. With a requestId the reply is
// {requestId, trackNames} on trackNamesReply.<id>; without one it is the names
// vector on trackNames.<id>.
addBrowserMessageHandler("getTrackNames",

   function(message){
      var igvBrowser = document.getElementById(message.elementID).igvBrowser;
      var names = igvBrowser.trackViews
         .map(function(trackView){ return trackView.track.name; })
         .filter(function(name){ return typeof name === "string" && name !== ""; });
      if (message.requestId !== undefined && message.requestId !== null) {
         sendIgvReply(message.elementID, "trackNamesReply.",
                      {requestId: message.requestId, trackNames: names});
      } else {
         sendIgvReply(message.elementID, "trackNames.", names);
      }
   }

); // getTrackNames
//------------------------------------------------------------------------------------------------------------------------
// zoomIn / zoomOut: view-level operations, like showGenomicRegion - they do
// not read or change the track list, so they stay out of the track queue and
// are not held behind a slow load. They do wait for the searches issued
// before them: showGenomicRegion("APOE") then zoomOut() back to back (igvR's
// v01 vignette) let the search land after the zoom and undo it. The zoom
// joins the search chain, so a later getGenomicRegion request waits for it.
// Returns nothing: a promise handed back to Shiny would stall its dispatcher.
function zoomAfterSearches(elementID, zoom)
{
   var container = document.getElementById(elementID);
   var igvBrowser = container.igvBrowser;
   var previous = (container.igvSearch && container.igvSearch.browser === igvBrowser)
      ? container.igvSearch.done : undefined;
   if (!previous) {
      zoom(igvBrowser);
      return;
   }
   var done = previous.then(function() {
      var now = document.getElementById(elementID);
      if (now && now.igvBrowser === igvBrowser) zoom(igvBrowser);
   });
   container.igvSearch = {browser: igvBrowser, done: done};
}

addBrowserMessageHandler("zoomIn",

   function(message){
      zoomAfterSearches(message.elementID, function(b) { b.zoomIn(); });
   }

); // zoomIn
//------------------------------------------------------------------------------------------------------------------------
addBrowserMessageHandler("zoomOut",

   function(message){
      zoomAfterSearches(message.elementID, function(b) { b.zoomOut(); });
   }

); // zoomOut
//------------------------------------------------------------------------------------------------------------------------
// setTrackHeight: runs in the track queue, after pending loads and removals.
// findTracks("name", ...) matches every track displayed under that name (the
// same lookup the igv.js right-click menu uses). An unknown name warns in the
// console and changes nothing. The height is forced (second argument true,
// bypassing the track's min/max clamps) and track.autoHeight - the flag
// adjustTrackHeight() reads - is turned off, so the track's content-height
// logic does not undo the explicit height. Unlike the igv.js "Set track
// height" menu item, minHeight/maxHeight are left as they are.
addBrowserMessageHandler("setTrackHeight",

   function(message){
      var igvBrowser = document.getElementById(message.elementID).igvBrowser;
      var tracks = igvBrowser.findTracks("name", message.trackName);
      if (!tracks || tracks.length === 0) {
         console.warn("igvShiny: setTrackHeight: no track named '" +
                      message.trackName + "'");
         return;
      }
      tracks.forEach(function(track){
         var trackView = track.trackView;
         track.autoHeight = false;
         trackView.setTrackHeight(message.newHeight, true);
         trackView.checkContentHeight();
         trackView.repaintViews();
      });
   }

); // setTrackHeight
//------------------------------------------------------------------------------------------------------------------------
// showTrackLabels: what the igv.js toolbar "track labels" button does on
// click: doShowTrackLabels (read by track views created later, so a track
// still loading draws its label accordingly), setTrackLabelVisibility on the
// current views, and the button's state.
addBrowserMessageHandler("showTrackLabels",

   function(message){
      var igvBrowser = document.getElementById(message.elementID).igvBrowser;
      igvBrowser.doShowTrackLabels = message.newState;
      igvBrowser.setTrackLabelVisibility(message.newState);
      // the toolbar button's own click handler does the same three steps;
      // without setState it stays highlighted after labels are turned off
      if (igvBrowser.navbar && igvBrowser.navbar.trackLabelControl) {
         igvBrowser.navbar.trackLabelControl.setState(message.newState);
      }
   }

); // showTrackLabels
//------------------------------------------------------------------------------------------------------------------------
// saveToSVG: browser.toSVG() renders the current view synchronously and
// returns the SVG as a string; nothing is written to disk here or in R. The
// handler runs in the track queue so the export shows the tracks a pending
// load adds. A render failure is logged and answered with svg null rather
// than left unanswered, so a blocking caller does not wait forever.
addBrowserMessageHandler("saveToSVG",

   function(message){
      var igvBrowser = document.getElementById(message.elementID).igvBrowser;
      var svg = null;
      try {
         svg = igvBrowser.toSVG();
      } catch (e) {
         console.error("igvShiny: saveToSVG failed", e);
      }
      if (message.requestId !== undefined && message.requestId !== null) {
         sendIgvReply(message.elementID, "svgReply.",
                      {requestId: message.requestId, svg: svg});
      } else {
         sendIgvReply(message.elementID, "svg.", svg);
      }
   }

); // saveToSVG
//------------------------------------------------------------------------------------------------------------------------
// setTrackClickFunction: compile the caller's function text with
// new Function(arguments, body) and store it per element id in
// igvTrackClickFunctions, not on the browser or the container, so it
// survives a re-render. The existing trackclick handler (the first one,
// whose return value igv.js uses) calls it. null arguments/body removes the
// function (default popover). A syntax error is logged and stores null.
// Applied at once, never queued: it needs neither the browser nor the
// container, and the last message always wins. (Queued with the browser's
// messages it was tagged with a render and dropped by a later one, and an
// older queued function could undo a newer NULL reset.)
// Shiny gets undefined, never a promise.
Shiny.addCustomMessageHandler("setTrackClickFunction",

   function(message){
      var id = message.elementID;
      if (message.arguments === null || message.arguments === undefined ||
          message.body === null || message.body === undefined) {
         igvTrackClickFunctions[id] = null;
         return undefined;
      }
      try {
         igvTrackClickFunctions[id] = new Function(message.arguments, message.body);
      } catch (e) {
         console.error("igvShiny: setTrackClickFunction could not compile the function", e);
         igvTrackClickFunctions[id] = null;
      }
      return undefined;
   }

); // setTrackClickFunction
//------------------------------------------------------------------------------------------------------------------------
