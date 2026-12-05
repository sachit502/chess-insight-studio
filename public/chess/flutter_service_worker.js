'use strict';
const MANIFEST = 'flutter-app-manifest';
const TEMP = 'flutter-temp-cache';
const CACHE_NAME = 'flutter-app-cache';

const RESOURCES = {"canvaskit/canvaskit.js": "8331fe38e66b3a898c4f37648aaf7ee2",
"canvaskit/skwasm_heavy.js": "740d43a6b8240ef9e23eed8c48840da4",
"canvaskit/skwasm_heavy.js.symbols": "0755b4fb399918388d71b59ad390b055",
"canvaskit/chromium/canvaskit.js": "a80c765aaa8af8645c9fb1aae53f9abf",
"canvaskit/chromium/canvaskit.wasm": "a726e3f75a84fcdf495a15817c63a35d",
"canvaskit/chromium/canvaskit.js.symbols": "e2d09f0e434bc118bf67dae526737d07",
"canvaskit/skwasm.js.symbols": "3a4aadf4e8141f284bd524976b1d6bdc",
"canvaskit/skwasm.js": "8060d46e9a4901ca9991edd3a26be4f0",
"canvaskit/skwasm.wasm": "7e5f3afdd3b0747a1fd4517cea239898",
"canvaskit/skwasm_heavy.wasm": "b0be7910760d205ea4e011458df6ee01",
"canvaskit/canvaskit.wasm": "9b6a7830bf26959b200594729d73538e",
"canvaskit/canvaskit.js.symbols": "a3c9f77715b642d0437d9c275caba91e",
"flutter.js": "24bc71911b75b5f8135c949e27a2984e",
"flutter_bootstrap.js": "a4b88394cf54c83c947f60554ade3cc7",
"index.html": "d0f6e688094c0592430cae79a95acb27",
"/": "d0f6e688094c0592430cae79a95acb27",
"main.dart.js": "3723979ae9a8c7bffd1166effbb0b3c4",
"version.json": "115224f60a2b46317972ee4bb71c295d",
"assets/assets/badges/best.png": "9b8bd836420def26ec74f5e3781c56a3",
"assets/assets/badges/blunder.png": "c5050d77ddb18e0196ef32e5984297b8",
"assets/assets/badges/book.png": "1520594a33f223c1938eefb0a8a6a79c",
"assets/assets/badges/brilliant.png": "23994c8c53cb29d6e4a409ead10c598f",
"assets/assets/badges/brilliant_circle.png": "aed66f9e859ede2d48bd2cbf4408ef76",
"assets/assets/badges/brilliant_glyph.png": "ebda00af46658095c6140c1e63a2b624",
"assets/assets/badges/checkmate_black.png": "91d5978203d7020e218065617eda55c9",
"assets/assets/badges/checkmate_white.png": "f0da5c03bb4fd8bab2f1013e1e8bc87f",
"assets/assets/badges/draw_white.png": "e32e514848eb9365f0e969351c26a099",
"assets/assets/badges/draw_black.png": "9d4bbc7ec5e7c782a781de85923693d4",
"assets/assets/badges/excellent.png": "bd7bc0acd695d9831d8269aaaa2045e6",
"assets/assets/badges/forced.png": "6929099126bd4679d83d4af2e661df21",
"assets/assets/badges/good.png": "4de0cb9b4b23f51dfa56978cfe2e2287",
"assets/assets/badges/great.png": "54631d818e0f9c7fb4fce8d42ebbf595",
"assets/assets/badges/great_circle.png": "2b8686aa67f28903e10207752960c131",
"assets/assets/badges/great_glyph.png": "234200f20cac4df1756f1dd669a80be5",
"assets/assets/badges/inaccuracy.png": "810dd4a0e97d187315824ede79fdae93",
"assets/assets/badges/miss.png": "6a4ee4fa283b564542f9040afd03f9ab",
"assets/assets/badges/mistake.png": "9d2dfd40c992bccd3bf542f980cb9e36",
"assets/assets/badges/resign_black.png": "74dbaf0e166170df7e07c66f62efdff0",
"assets/assets/badges/resign_white.png": "1ab9500ea79905fbdd648fd715a53517",
"assets/assets/badges/timeout_black.png": "e0cacb49539af7ca9bba91191872e101",
"assets/assets/badges/timeout_white.png": "d386565adb5c52f2b6ad49ee0b771d29",
"assets/assets/badges/winner.png": "73a4fe8eecb8b3c83376297307c4aee8",
"assets/assets/brands/chesscom.png": "03c61593a37a7d20f49f3880ca351aff",
"assets/assets/brands/chesslens.png": "f6865ec45b235b5645bfb0730ae52120",
"assets/assets/brands/lichess.png": "ca0f6dc5aa5613a443e8418135b70055",
"assets/fonts/MaterialIcons-Regular.otf": "bc6f271326775576daabe9ac64f964c4",
"assets/shaders/ink_sparkle.frag": "ecc85a2e95f5e9f53123dcaf8cb9b6ce",
"assets/shaders/stretch_effect.frag": "40d68efbbf360632f614c731219e95f0",
"assets/AssetManifest.bin": "9f8228aabb357dbe66324ab41abc6b68",
"assets/AssetManifest.bin.json": "85cc8508f1157de6851fdd456a8d3590",
"assets/FontManifest.json": "7b2a36307916a9721811788013e65289",
"assets/NOTICES": "44b6a84a866622161501b8e80fdb7d14",
"engine/stockfish-19-lite-single.js": "81cc4511ffb3f02a40da47fcb1413cc5",
"engine/stockfish-19-lite-single.wasm": "c56761eebb1beb83d680f58428ed6286",
"favicon.png": "5dcef449791fa27946b3d35ad8803796",
"icons/Icon-192.png": "ac9a721a12bbc803b44f645561ecb1e1",
"icons/Icon-512.png": "96e752610906ba2a93c65f8abe1645f1",
"icons/Icon-maskable-192.png": "c457ef57daa1d16f64b27b786ec2ea3c",
"icons/Icon-maskable-512.png": "301a7604d45b3e739efc881eb04896ea",
"manifest.json": "9f309320f5d3d9c7b67d844a15d00562"};
// The application shell files that are downloaded before a service worker can
// start.
const CORE = ["main.dart.js",
"index.html",
"flutter_bootstrap.js",
"assets/AssetManifest.bin.json",
"assets/FontManifest.json"];

// During install, the TEMP cache is populated with the application shell files.
self.addEventListener("install", (event) => {
  self.skipWaiting();
  return event.waitUntil(
    caches.open(TEMP).then((cache) => {
      return cache.addAll(
        CORE.map((value) => new Request(value, {'cache': 'reload'})));
    })
  );
});
// During activate, the cache is populated with the temp files downloaded in
// install. If this service worker is upgrading from one with a saved
// MANIFEST, then use this to retain unchanged resource files.
self.addEventListener("activate", function(event) {
  return event.waitUntil(async function() {
    try {
      var contentCache = await caches.open(CACHE_NAME);
      var tempCache = await caches.open(TEMP);
      var manifestCache = await caches.open(MANIFEST);
      var manifest = await manifestCache.match('manifest');
      // When there is no prior manifest, clear the entire cache.
      if (!manifest) {
        await caches.delete(CACHE_NAME);
        contentCache = await caches.open(CACHE_NAME);
        for (var request of await tempCache.keys()) {
          var response = await tempCache.match(request);
          await contentCache.put(request, response);
        }
        await caches.delete(TEMP);
        // Save the manifest to make future upgrades efficient.
        await manifestCache.put('manifest', new Response(JSON.stringify(RESOURCES)));
        // Claim client to enable caching on first launch
        self.clients.claim();
        return;
      }
      var oldManifest = await manifest.json();
      var origin = self.location.origin;
      for (var request of await contentCache.keys()) {
        var key = request.url.substring(origin.length + 1);
        if (key == "") {
          key = "/";
        }
        // If a resource from the old manifest is not in the new cache, or if
        // the MD5 sum has changed, delete it. Otherwise the resource is left
        // in the cache and can be reused by the new service worker.
        if (!RESOURCES[key] || RESOURCES[key] != oldManifest[key]) {
          await contentCache.delete(request);
        }
      }
      // Populate the cache with the app shell TEMP files, potentially overwriting
      // cache files preserved above.
      for (var request of await tempCache.keys()) {
        var response = await tempCache.match(request);
        await contentCache.put(request, response);
      }
      await caches.delete(TEMP);
      // Save the manifest to make future upgrades efficient.
      await manifestCache.put('manifest', new Response(JSON.stringify(RESOURCES)));
      // Claim client to enable caching on first launch
      self.clients.claim();
      return;
    } catch (err) {
      // On an unhandled exception the state of the cache cannot be guaranteed.
      console.error('Failed to upgrade service worker: ' + err);
      await caches.delete(CACHE_NAME);
      await caches.delete(TEMP);
      await caches.delete(MANIFEST);
    }
  }());
});
// The fetch handler redirects requests for RESOURCE files to the service
// worker cache.
self.addEventListener("fetch", (event) => {
  if (event.request.method !== 'GET') {
    return;
  }
  var origin = self.location.origin;
  var key = event.request.url.substring(origin.length + 1);
  // Redirect URLs to the index.html
  if (key.indexOf('?v=') != -1) {
    key = key.split('?v=')[0];
  }
  if (event.request.url == origin || event.request.url.startsWith(origin + '/#') || key == '') {
    key = '/';
  }
  // If the URL is not the RESOURCE list then return to signal that the
  // browser should take over.
  if (!RESOURCES[key]) {
    return;
  }
  // If the URL is the index.html, perform an online-first request.
  if (key == '/') {
    return onlineFirst(event);
  }
  event.respondWith(caches.open(CACHE_NAME)
    .then((cache) =>  {
      return cache.match(event.request).then((response) => {
        // Either respond with the cached resource, or perform a fetch and
        // lazily populate the cache only if the resource was successfully fetched.
        return response || fetch(event.request).then((response) => {
          if (response && Boolean(response.ok)) {
            cache.put(event.request, response.clone());
          }
          return response;
        });
      })
    })
  );
});
self.addEventListener('message', (event) => {
  // SkipWaiting can be used to immediately activate a waiting service worker.
  // This will also require a page refresh triggered by the main worker.
  if (event.data === 'skipWaiting') {
    self.skipWaiting();
    return;
  }
  if (event.data === 'downloadOffline') {
    downloadOffline();
    return;
  }
});
// Download offline will check the RESOURCES for all files not in the cache
// and populate them.
async function downloadOffline() {
  var resources = [];
  var contentCache = await caches.open(CACHE_NAME);
  var currentContent = {};
  for (var request of await contentCache.keys()) {
    var key = request.url.substring(origin.length + 1);
    if (key == "") {
      key = "/";
    }
    currentContent[key] = true;
  }
  for (var resourceKey of Object.keys(RESOURCES)) {
    if (!currentContent[resourceKey]) {
      resources.push(resourceKey);
    }
  }
  return contentCache.addAll(resources);
}
// Attempt to download the resource online before falling back to
// the offline cache.
function onlineFirst(event) {
  return event.respondWith(
    fetch(event.request).then((response) => {
      return caches.open(CACHE_NAME).then((cache) => {
        cache.put(event.request, response.clone());
        return response;
      });
    }).catch((error) => {
      return caches.open(CACHE_NAME).then((cache) => {
        return cache.match(event.request).then((response) => {
          if (response != null) {
            return response;
          }
          throw error;
        });
      });
    })
  );
}
