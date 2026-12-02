// =============================================================================
// JavMost plugin v1.0.0 — www.javmost.ws
// Built 2026-11-25 from the measured source hunt + stream proof
// (~/workspace/jtv-source-hunt-20261125/javmost-facts.md and
// ~/workspace/jtv-source-hunt-20261125/javmost-proof/PROOF.md).
//
// This plugin REQUIRES the engine fetch-spec capability
// (~/workspace/jtv-engine-fetchspec/DESIGN.md): its resolve chain
// POSTs form fields to the site's own server-list endpoint and
// follows the embed hosts' cookie pass + signed API POST. On an
// engine WITHOUT fetch-spec the four spec fields are dropped by
// the StreamInfo decoder and every title fails soft (empty chain
// -> the apps' embed fallback) — never a crash, never a wrong
// video (DESIGN.md §7). The plugin must therefore only be pushed
// AFTER both fetch-spec builds (iOS 1.22.25 / tvOS 1.3.14) ship
// (DESIGN.md §8 sequencing).
//
// Measured facts this build rests on (all verified from the VM
// 2026-11-25):
//   - Browse: home IS /category/all/ (byte-identical). ONE list
//     template serves every list (newest / censor / uncensor /
//     genre / maker / star filmography / topview / search):
//     24 cards per page, card = an anchor id="<CODE>_tag" whose
//     poster lives in the inner img's data-src (src is a 1x1 GIF
//     placeholder); the card's only title text is the CODE.
//   - Pagination is a URL path segment (<list>/page/<N>/), so the
//     requested page is always known to the plugin itself; see the
//     FL-489 stash note at _jmoRequestedPage below. totalPages
//     comes from the pager's &darr; last-page href, cross-checked
//     against the hidden page_total item counter (ceil(n/24)) —
//     the two agree on every measured list (331,826 items ->
//     13,827 pages on the main list). An out-of-range page returns
//     HTTP 200 with 0 cards = end of list.
//   - Search: /search/<query>/ (+ /page/<N>/); an exact-code
//     search returns the exact title first (SDDE-775 measured).
//   - Detail: English-only titles — the real title is the main
//     card's second <h2 class="card-title"> (14px), and it can be
//     EMPTY (SDDE-775) -> fall back to the code. og:title is
//     boilerplate, never used. Metadata comes from the
//     icon-labelled info block (Release text is the reliable date
//     source — the release_date meta can be malformed; Time is in
//     minutes, the video:duration meta in seconds). Sparse
//     records exist (only a Release line) — every field optional.
//     There is NO description text on the site.
//   - Servers: the detail page carries per-title encrypted
//     tokens; the page's own JS POSTs them to the site's endpoint
//     (url_source, scraped at parse time — never hard-coded, R3),
//     which decrypts SERVER-side and returns one embed URL per
//     server group. Groups are scraped from the select_part(...)
//     buttons (deduped across the two tab panes); part is '1' in
//     every measurement. Unique groups per title: newest titles
//     {62, 54}; older titles add 60 and 59 (SIRO-5194 carries 4).
//     The endpoint answers a GET with 200 + EMPTY body (verified)
//     — the POST is mandatory, which is what the fetch-spec is for.
//   - Embed hosts (dooplaye / mostplayer — one backend): first
//     GET sets a ci_session cookie and returns a stub; the SAME
//     URL re-fetched (refetch spec) returns the real embed page
//     carrying x-embed-token/api/et/sig metas; a JSON POST to
//     <api><token> with the X-Embed-* headers returns the media
//     URL (most: a signed .../v.m3u8; doo: cdn .../stream?t=...).
//     Media URLs are signed and expire in ~6 h — the chain
//     resolves fresh at play time and nothing is cached (the
//     apps' resolver never caches resolution either).
//   - Posters: icdn.123av.me, javtiful.com, img2/img3.javmost.ws.
//     FL-488 check (facts §6): 200 with identical bytes in all
//     three referer modes on every host — the trap does NOT apply.
// =============================================================================

function getManifest() {
    return JSON.stringify({
        "id": "javmost",
        "name": "JavMost",
        "version": "1.0.0",
        "maxChainParses": 6,
        "baseUrl": "https://www.javmost.ws",
        "iconUrl": "https://www.javmost.ws/favicon.ico",
        "isEnabled": true,
        "isAdult": true,
        "type": "MOVIE",
        "layoutType": "HORIZONTAL"
    });
}

function getHomeSections() {
    return JSON.stringify([
        { slug: 'category/all', title: 'Mới Nhất', type: 'Horizontal', path: '' },
        { slug: 'category/censor', title: 'Có Che — Mới Nhất', type: 'Horizontal', path: '' },
        { slug: 'category/uncensor', title: 'Không Che — Mới Nhất', type: 'Horizontal', path: '' },
        { slug: 'topview', title: 'Xem Nhiều Nhất', type: 'Horizontal', path: '' }
    ]);
}

// Genre names harvested live 2026-11-25 from the site's own genre
// index (/allcategory/<N>/, 15 pages, 334 unique genres after
// trimming the site's malformed entries — a leading-space name
// and an empty one — and excluding the censor/uncensor flags,
// which are sections above). Names are the site's own display
// names, taken verbatim (facts §1: the plugin must not normalise
// them); getUrlList percent-encodes each path segment, and the
// site accepts the encoded form (measured for star names; genre
// spot-checks are in the harness proof).
var JM_GENRES = ["Solowork","Big Tits","Married Woman","Creampie","Mature Woman","Digital Mosaic","3P","4P","Planning","Beautiful Girl","Slut","Squirting","Cowgirl","Amateur","Titty Fuck","Drama","Cuckold","School Girls","4HR+","Slender","Facials","Other Fetish","Documentary","Training","Nasty","Hardcore","Debut Productio","Risky Mosaic","Breasts","Restraint","Mother","Butt","Older Sister","Affair","Blow","Handjob","Girl","Humiliation","POV","Promiscuity","Gal","Voyeur","OL","Lesbian","Dirty Words","Various Profess","Cosplay","Prostitutes","Shaved","Female College","Busty Fetish","Female Teacher","Bride","Young Wife","Massage","Masturbation","Sister","School Uniform","Gangbang","Subjectivity","Outdoors","Best","Omnibus","Deep Throating","Anal","Toy","Finger Fuck","Nampa","Pantyhose","Bukkake","Mother-in-law","Tits","Cum","Lotion","Molester","Uniform","Cunnilingus","Huge Butt","Restraints","Urination","Beauty Shop","Virgin Man","Kiss","Entertainer","Nurse","Underwear","BBW","Kimono","Mourning","Electric Massag","Sailor Suit","Huge Cock","Lingerie","Lesbian Kiss","Swimsuit","Mini","SM","Hot Spring","Glasses","Prank","Leg Fetish","School Swimsuit","69","Tall","Sweat","Tutor","Bloomers","Footjob","Blu-ray","Maid","Confinement","Dead Drunk","Immediate Oral","Vibe","Submissive Men","Mini Skirt","Black Actor","Facesitting","Multiple Story","School Stuff","Breast Milk","Widow","Ultra-Huge Tits","Close Up","Hypnosis","Sport","Evil","Miss","Couple","Stewardess","Delusion","User Submission","Sun tan","Leotard","Virgin","Female Investig","Female Doctor","Erotic Wear","Anchorwoman","Instructor","Bondage","Transsexual","Landlady","Hostess","Race Queen","Exposure","Image Video","Love","Enema","Secretary","Muscle","Reserved Role","Car Sex","Yukata","Slave","Body Conscious","Cervix","Egg Vibrator","Cross Dressing","White Actress","Pregnant Woman","Model","Naked Apron","Fan Appreciatio","Catgirl","Conceived","Blazer","Bath","Dance","Idol","Original Collab","Piss Drinking","Sexy","AV Actress","Booth Girl","Knee Socks","Fighting Action","Tsundere","Fisting","Bunny Girl","Other Asian","Look-alike","Waitress","Childhood Frien","Premature Ejacu","Other Students","Bitch","Nude","Bus Guide","Cheongsam","3D","Fighters","Daughter","Companion","AV OPEN 2014 He","Other","Girl Cosplay","Futanari","Female Ninja","Defecation","Hostesses","AVOPEN 2017 Gir","Fetish","Speculum","AVOPEN 2017 Fet","Female Warrior","Priestess","Anime Character","AVOPEN 2017 Pla","AV OPEN 2016 Pl","For Women","AVOPEN 2017 Dra","Tentacle","How To","AVOPEN 2017 Ama","Oversea Import","Reverse Play","AVOPEN 2017 Doc","AVOPEN 2017 Man","AVOPEN 2017 Har","Loose Socks","Doll","Cosplayers","Time Stop","Experience Conf","AV OPEN 2015 Ac","Special Effects","Mini Skirt Poli","Horror","Conce","Young Gals","Cruel Expressio","Reprinted Editi","Independents","Gay","Historical Play","Cosplay Costume","Sex Conversion","AV OPEN 2015 Pl","AV OPEN 2014 Mi","SF","Tickling","AVOPEN 2017 Act","Gym Clothes","AV OPEN 2015 SM","Cuck","H","AVOPEN 2017 Mat","AV OPEN 2015 Am","AV OPEN 2016 Ha","Hug","Vomit","Freeter","AV OPEN 2015 Ma","Over 16 Hours","Huge Bu","AV OPEN 2016 Dr","Princess","Fantasy","AV OPEN 2014 Su","Cuc","Classic","Normal","AV OPEN 2016 MI","Mole","D","Mature Woma","Con","Promiscu","Squi","Hot Spr","Multiple St","Digital Mosa","Sc","Multiple S","Adventure","Virgin M","I","Multip","Original Coll","Ti","Multiple","Re","AV OPEN 2016 Va","Gangban","Fa","Peeping","V","Mature Wom","Female C","Electric","Pi","Bizarre","Lesb","Bes","Close","Slend","Huge","Debut","Egg","Asian","Scho","Female Investi","Immediate","AV OPEN 2016 Am","Sisters","Co","R","Squ","Deep Throati","Ma","Mini / Petite","Conf","Deep Throat","Mother-in","Cl","UMD","U","Nun","Facesit","Er","School Swi","Mo","Hot S","Deep Throa","Omnib","DVDPG","Mat","Huge Co","Electric M","Coprophagy","Eros","VR"];

function jmSectionCategories() {
    return [
        { name: 'Mới nhất', slug: 'category/all' },
        { name: 'Có che', slug: 'category/censor' },
        { name: 'Không che', slug: 'category/uncensor' },
        { name: 'Xem nhiều nhất', slug: 'topview' }
    ];
}

function getPrimaryCategories() {
    var cats = jmSectionCategories();
    JM_GENRES.forEach(function (g) {
        cats.push({ name: 'Thể loại · ' + g, slug: 'category/' + g });
    });
    return JSON.stringify(cats);
}

function getFilterConfig() {
    var cats = jmSectionCategories().map(function (c) {
        return { name: c.name, value: c.slug };
    });
    JM_GENRES.forEach(function (g) {
        cats.push({ name: 'Thể loại · ' + g, value: 'category/' + g });
    });
    return JSON.stringify({
        sort: [
            { name: 'Mới nhất', value: 'latest' }
        ],
        category: cats
    });
}

// =============================================================================
// URL GENERATION
// =============================================================================

var JM = "https://www.javmost.ws";
var DESKTOP_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

// Requested-page stash for list/search pagination (L-T39/FL-489
// fix, following the hentaihub/missav precedent): getUrlList and
// getUrlSearch receive the requested page (filters.page);
// parseListResponse does not. The apps adopt the reported
// pagination.currentPage as their own page counter (CategoryView /
// TVBrowseView: page = result.pagination.currentPage after every
// fetch), so currentPage must be the page that was actually
// requested — never a value scraped from pagination markup. The
// engine serializes each JS call per plugin, but the
// getUrl* -> fetch -> parse cycle is not atomic (the fetch runs
// between engine calls); the pairing is reliable because every
// list/search flow in the apps is single-flight per surface (the
// views' isLoadingMore guards; home requests page 1 only; the
// actor merge paginates per plugin in lockstep), and this same
// stash pattern is device-proven in hentaihub; 0 = no stash (the
// markup scrape remains the fallback — javmost's markup marker
// agreed with the request in every measured sample, facts §2).
var _jmoRequestedPage = 0;

// Percent-encode each path segment (genre and actress names carry
// spaces and punctuation verbatim; the site accepts the encoded
// form — facts §5). Segments are split on '/' so the path shape
// itself is preserved.
function jmEncodePath(path) {
    return path.split("/").map(function (s) { return encodeURIComponent(s); }).join("/");
}

function jmListUrl(path, page) {
    var url = JM + "/" + jmEncodePath(path);
    if (page > 1) url += "/page/" + page;
    return url + "/";
}

function getUrlList(slug, filtersJson) {
    var filters = JSON.parse(filtersJson || "{}");
    var page = parseInt(filters.page) || 1;
    _jmoRequestedPage = page;
    var path = filters.category ? filters.category : (slug || "category/all");
    if (path.indexOf("/") === 0) path = path.substring(1);
    if (path.charAt(path.length - 1) === "/") path = path.substring(0, path.length - 1);
    // Any list on the site rides the one template — sections,
    // genres (category/<Name>), makers (maker/<Name>) and actress
    // filmographies (star/<Name>) all flow through here.
    return jmListUrl(path, page);
}

function getUrlSearch(keyword, filtersJson) {
    var filters = JSON.parse(filtersJson || "{}");
    var page = parseInt(filters.page) || 1;
    _jmoRequestedPage = page;
    var url = JM + "/search/" + encodeURIComponent(keyword || "");
    if (page > 1) url += "/page/" + page;
    return url + "/";
}

function getUrlDetail(id) {
    if (!id) return "";
    if (id.indexOf("http") === 0) return id;
    if (id.indexOf("/") === 0) return JM + id;
    return JM + "/" + id + "/";
}

function getUrlCategories() { return ""; } // Genres are static above (harvested from the site's index, measured).
function getUrlCountries() { return ""; } // Not supported
function getUrlYears() { return ""; } // Not supported

// =============================================================================
// UTILS
// =============================================================================

var PluginUtils = {
    cleanText: function (text) {
        if (!text) return "";
        return text.replace(/<[^>]*>/g, "")
            .replace(/&amp;/g, "&")
            .replace(/&quot;/g, '"')
            .replace(/&#039;/g, "'")
            .replace(/&#39;/g, "'")
            .replace(/&lt;/g, "<")
            .replace(/&gt;/g, ">")
            .replace(/\s+/g, " ")
            .trim();
    },
    decodeEntities: function (text) {
        if (!text) return "";
        return text.replace(/&amp;/g, "&")
            .replace(/&quot;/g, '"')
            .replace(/&#039;/g, "'")
            .replace(/&#39;/g, "'")
            .replace(/&lt;/g, "<")
            .replace(/&gt;/g, ">");
    },
    absolutize: function (url, base) {
        if (!url) return "";
        url = PluginUtils.decodeEntities(url);
        if (url.indexOf("http") === 0) return url;
        if (url.indexOf("//") === 0) return "https:" + url;
        if (url.charAt(0) === "/") return base + url;
        return base + "/" + url;
    }
};

function jmOrigin(u) {
    var m = (u || "").match(/^(https?:\/\/[^\/]+)/i);
    return m ? m[1] : "";
}

// =============================================================================
// LIST / SEARCH PARSER
// One card template for every list (facts §1): an anchor
// <a href="/<CODE>/" id="<CODE>_tag"> wrapping the thumbnail; the
// poster is the inner <source data-srcset> / <img data-src> (the
// img src is a 1x1 GIF placeholder — never used). The card's only
// title text is the code itself, so list items carry the code as
// their title; the real title arrives at detail time.
// =============================================================================

var JM_PAGE_SIZE = 24; // measured on every list type, 2026-11-25

function jmParseCards(html) {
    var items = [];
    var seen = {};
    var aRe = /<a href="https:\/\/www\.javmost\.ws\/([^"/]+)\/" id="[^"]*_tag"[^>]*>([\s\S]*?)<\/a>/g;
    var am;
    while ((am = aRe.exec(html)) !== null) {
        var code = PluginUtils.decodeEntities(am[1]);
        if (!code || seen[code]) continue;
        var block = am[2];
        var poster = "";
        var ds = block.match(/data-srcset="([^"]+)"/i) || block.match(/data-src="([^"]+)"/i);
        if (ds) poster = ds[1];
        seen[code] = true;
        items.push({
            id: code,
            title: code,
            posterUrl: PluginUtils.absolutize(poster, JM),
            backdropUrl: PluginUtils.absolutize(poster, JM),
            description: "",
            year: 0,
            quality: "HD",
            episode_current: "",
            lang: ""
        });
    }
    return items;
}

// Fallback current-page signal (used only when no request stash
// exists): the pager's <span class="current">, else the hidden
// update_page input (both echo the requested page — facts §2).
function jmMarkupCurrentPage(html) {
    var m = html.match(/<span class="current">\s*(\d+)\s*<\/span>/i);
    if (m) return parseInt(m[1]) || 0;
    var u = html.match(/id="update_page" value="(\d+)"/i);
    return u ? (parseInt(u[1]) || 0) : 0;
}

// Total pages, strongest signal first: the pager's &darr;
// last-page href; the hidden page_total item counter
// (ceil(items/24) — cross-checked consistent with the &darr;
// value on every measured list); the largest /page/N/ href in
// the pager. Returns 0 when no signal exists.
function jmMarkupTotalPages(html) {
    var norm = html.replace(/&amp;/g, "&");
    var d = norm.match(/href="[^"]*\/page\/(\d+)\/"[^>]*>&darr;/i);
    if (d) return parseInt(d[1]) || 0;
    var pt = norm.match(/id="page_total" value="(\d+)"/i);
    if (pt) {
        var n = parseInt(pt[1]) || 0;
        if (n > 0) return Math.ceil(n / JM_PAGE_SIZE);
    }
    var total = 0;
    var re = /href="[^"]*\/page\/(\d+)\/"/g, m;
    while ((m = re.exec(norm)) !== null) {
        var p = parseInt(m[1]);
        if (p > total) total = p;
    }
    return total;
}

function jmPagination(html, itemCount) {
    // FL-489 law: currentPage is the requested page whenever a
    // stash exists; markup is only the fallback.
    var cp = _jmoRequestedPage > 0 ? _jmoRequestedPage : jmMarkupCurrentPage(html);
    if (cp <= 0) cp = 1;
    var total = jmMarkupTotalPages(html);
    if (total <= 0) {
        // No pager signal at all: a full page implies a next page
        // exists (report a one-page lookahead); the first
        // short/empty page ends the list (facts §2: an
        // out-of-range page is a 200 with 0 cards).
        total = itemCount >= JM_PAGE_SIZE ? cp + 1 : cp;
    }
    if (total < cp) total = cp;
    var pt = html.match(/id="page_total" value="(\d+)"/i);
    var totalItems = pt ? (parseInt(pt[1]) || 0) : itemCount * total;
    return {
        currentPage: cp,
        totalPages: total,
        totalItems: totalItems,
        itemsPerPage: itemCount
    };
}

function parseListResponse(html) {
    try {
        var items = jmParseCards(html);
        return JSON.stringify({ items: items, pagination: jmPagination(html, items.length) });
    } catch (e) {
        return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
    }
}

function parseSearchResponse(html) {
    // Search results use the identical card markup and pager
    // (measured), so the list parser serves both; the stash was
    // set by getUrlSearch.
    return parseListResponse(html);
}

// =============================================================================
// DETAIL PARSER
// Metadata from the icon-labelled info block (facts §4); servers
// from the select_part(...) buttons (proof §2/§3, facts §4):
// one server per unique group, in the page's button order
// (buttons repeat across two tab panes — deduped); episodes per
// part within a group (part is '1' in every measurement, giving
// the single "Full" episode of DESIGN.md §5). The episode id is
// the detail URL + "#g<group>" (+"-p<part>" for a non-1 part) —
// the fragment is the plugin's own resolve marker (R1), never
// sent on the wire. Server names stay "Server N" here: the host
// behind a group is only revealed by the endpoint's reply at
// resolve time, and StreamInfo carries no per-server name, so
// there is nothing to relabel downstream.
// =============================================================================

// All `var NAME = '...'` string declarations on the page (the
// token vars ride among them). First declaration wins.
function jmVarMap(html) {
    var vars = {};
    var re = /var\s+([A-Za-z0-9_$]+)\s*=\s*'([^']*)'/g, m;
    while ((m = re.exec(html)) !== null) {
        if (!(m[1] in vars)) vars[m[1]] = m[2];
    }
    return vars;
}

// The server-list endpoint, scraped from the page's own
// url_source assignment (R3 — never hard-coded): either a direct
// string literal or a <var> + '<path>' concatenation whose prefix
// var is resolved from the page. "" when the shape is absent —
// the plugin then offers no servers for the title rather than
// guessing a path (DESIGN.md §10).
function jmEndpoint(html) {
    var direct = html.match(/url_source\s*=\s*'([^']+)'/);
    if (direct) return PluginUtils.decodeEntities(direct[1]);
    var concat = html.match(/url_source\s*=\s*([A-Za-z0-9_$]+)\s*\+\s*'([^']*)'/);
    if (concat) {
        var vars = jmVarMap(html);
        if (vars[concat[1]]) return PluginUtils.decodeEntities(vars[concat[1]] + concat[2]);
    }
    return "";
}

// The page-level `value` token: anchored semantically on the
// ajax data object's 'value': <var> entry (the raw page names
// the variable there), then resolved from the page's var block.
// No variable NAME is hard-coded anywhere in this plugin.
function jmPageValue(html) {
    var anchor = html.match(/'value'\s*:\s*([A-Za-z0-9_$]+)/);
    if (anchor) {
        var vars = jmVarMap(html);
        if (vars[anchor[1]]) return vars[anchor[1]];
    }
    return "";
}

// Every select_part('<part>','<group>',<ctx>,'<mode>','<code>',
// '<code2>','<code3>') call carrying LITERAL codes (the buttons),
// deduped by (group, part), in document order.
function jmSelectPartCalls(html) {
    var out = [];
    var seen = {};
    var re = /select_part\('(\d+)','(\d+)',(this|''),'(\w+)','([^']*)','([^']*)','([^']*)'\)/g, m;
    while ((m = re.exec(html)) !== null) {
        var key = m[2] + ":" + m[1];
        if (seen[key]) continue;
        seen[key] = true;
        out.push({ part: m[1], group: m[2], code: m[5], code2: m[6], code3: m[7] });
    }
    return out;
}

// Fallback code source: the page's init call
// select_part('1', <groupVar>, '', 'no', <codeVar>, <code2Var>,
// <code3Var>) with its variables resolved from the var block.
// Used only if a page shape ever drops the literal buttons.
function jmInitCall(html) {
    var m = html.match(/select_part\('(\d+)',\s*([A-Za-z0-9_$]+)\s*,\s*'','no',\s*([A-Za-z0-9_$]+)\s*,\s*([A-Za-z0-9_$]+)\s*,\s*([A-Za-z0-9_$]+)\s*\)/);
    if (!m) return null;
    var vars = jmVarMap(html);
    if (!vars[m[2]] || !vars[m[3]] || !vars[m[4]] || !vars[m[5]]) return null;
    return { part: m[1], group: vars[m[2]], code: vars[m[3]], code2: vars[m[4]], code3: vars[m[5]] };
}

// The info-block segment that starts at the given icon and runs
// to the next line break (the block's lines are <br/>-separated
// and icon-anchored — facts §4). The anchors include the line's
// label word: the same icons also appear in the page's NAV menu
// (fa-female = "PORN STAR", fa-calendar = "NEW RELEASE", ...),
// and the first bare-icon match would land in the nav — measured
// on APRG-010, whose nav fa-female precedes the info block's.
function jmInfoSegment(html, iconRe) {
    var m = html.match(iconRe);
    if (!m) return "";
    var rest = html.substring(m.index, m.index + 3000);
    var br = rest.indexOf("<br");
    return br === -1 ? rest : rest.substring(0, br);
}

function jmLinkTexts(segment, pathPart) {
    var out = [];
    var re = new RegExp('href="https://www\\.javmost\\.ws/' + pathPart + '/[^"]*"[^>]*>([^<]*)</a>', "g");
    var m;
    while ((m = re.exec(segment)) !== null) {
        var nm = PluginUtils.cleanText(m[1]);
        if (nm && out.indexOf(nm) === -1) out.push(nm);
    }
    return out;
}

function parseMovieDetail(html, url) {
    try {
        var code = "";
        if (url) {
            var um = url.match(/javmost\.ws\/([^/?#"]+)\/?([?#]|$)/);
            if (um) code = PluginUtils.decodeEntities(um[1]);
        }
        // Title: the main card's second <h2 class="card-title">
        // (the 14px one; the first is the code). It can be empty
        // (sparse records) -> fall back to the code. og:title is
        // boilerplate and never used (facts §4).
        var title = "";
        var h2s = [];
        var hRe = /<h2 class="card-title[^"]*"[^>]*>([\s\S]*?)<\/h2>/gi, hm;
        while ((hm = hRe.exec(html)) !== null) {
            h2s.push({ tag: hm[0], text: PluginUtils.cleanText(hm[1]) });
        }
        for (var i = 0; i < h2s.length; i++) {
            if (/font-size:\s*14px/.test(h2s[i].tag) && h2s[i].text) { title = h2s[i].text; break; }
        }
        if (!title && h2s.length > 1) title = h2s[1].text;
        if (!title) title = code;
        var poster = "";
        var ogI = html.match(/property="og:image" content="([^"]+)"/i);
        if (ogI) poster = PluginUtils.decodeEntities(ogI[1]);
        // Info block (every field optional — sparse records carry
        // only a Release line).
        var releaseDate = "";
        var rel = html.match(/fa-calendar[^>]*><\/i>\s*Release\s*(\d{4}-\d{2}-\d{2})/i);
        if (rel) releaseDate = rel[1];
        var duration = "";
        var tim = html.match(/fa-clock-o[^>]*><\/i>\s*Time\s*(\d+)/i);
        if (tim) duration = tim[1] + " phút";
        if (!duration) {
            var vd = html.match(/property="video:duration" content="(\d+)"/i);
            if (vd) duration = Math.round((parseInt(vd[1]) || 0) / 60) + " phút";
        }
        var casts = jmLinkTexts(jmInfoSegment(html, /fa-female[^>]*><\/i>\s*Star/), "star");
        var genres = jmLinkTexts(jmInfoSegment(html, /ion-ios-videocam[^>]*><\/i>\s*Genre/), "category");
        var directors = jmLinkTexts(jmInfoSegment(html, /fa-bullhorn[^>]*><\/i>\s*Director/), "director");
        // Servers: one per unique group (button order), episodes
        // per part within the group.
        var detailUrl = url ? url.split("#")[0] : (JM + "/" + code + "/");
        if (detailUrl.charAt(detailUrl.length - 1) !== "/") detailUrl += "/";
        var calls = jmSelectPartCalls(html);
        if (!calls.length) {
            var init = jmInitCall(html);
            if (init) calls = [init];
        }
        var groupOrder = [];
        var byGroup = {};
        calls.forEach(function (c) {
            if (!byGroup[c.group]) { byGroup[c.group] = []; groupOrder.push(c.group); }
            var parts = byGroup[c.group];
            var dup = false;
            for (var j = 0; j < parts.length; j++) { if (parts[j].part === c.part) { dup = true; break; } }
            if (!dup) parts.push(c);
        });
        var servers = groupOrder.map(function (g, gi) {
            var parts = byGroup[g];
            var multi = parts.length > 1;
            return {
                name: "Server " + (gi + 1),
                episodes: parts.map(function (pc) {
                    return {
                        id: detailUrl + "#g" + g + (pc.part !== "1" ? "-p" + pc.part : ""),
                        name: multi ? ("Part " + pc.part) : "Full",
                        slug: multi ? ("part-" + pc.part) : "full"
                    };
                })
            };
        });
        return JSON.stringify({
            id: code,
            title: title,
            posterUrl: poster,
            backdropUrl: poster,
            description: "",
            servers: servers,
            quality: "HD",
            lang: "",
            year: releaseDate ? (parseInt(releaseDate.substring(0, 4)) || 0) : 0,
            rating: 0,
            casts: casts.join(", "),
            director: directors.length ? directors[0] : "",
            category: genres.join(", "),
            status: "",
            duration: duration,
            previewUrl: ""
        });
    } catch (e) {
        return "null";
    }
}

// =============================================================================
// STREAM RESOLUTION — the fetch-spec chain (DESIGN.md §5)
// Both parse entry points run the same step function; the engine
// calls parseEmbedResponse first and parseDetailResponse as the
// fallback on EVERY hop payload, and the plugin branches on the
// handed URL + payload shape:
//
//   #1 detail HTML + episode fragment (#g<group>) -> SPEC: POST
//      the endpoint with postFields (engine form-encodes them —
//      the tokens are base64 and a single raw '+' would corrupt
//      them; R2: postFields are NEVER dual-carried in postBody).
//      The bare detail URL (detail-open) returns an EMPTY step
//      (R1: the spec must not leak into detailStream).
//   #2 endpoint JSON {"status":"success","data":[embedURL]} ->
//      plain embed step for data[0] (the site's own JS uses
//      data[0] the same way).
//   #3 embed stub (no x-embed metas) -> SPEC: GET the same URL
//      with refetch (the cookie pass: pass 1 set ci_session in
//      the shared cookie store; pass 2 is served the real page).
//      If the metas are ALREADY present (warm cookie store), the
//      #4 return fires instead — the chain completes in 4 parses.
//   #4 real embed page -> SPEC: POST <x-embed-api><token>, JSON
//      postBody {"ref": <api origin>} (the sanctioned raw-postBody
//      case, R2), X-Embed-Auth/ET/SIG headers scraped from the
//      metas (attribute order and &amp; escaping tolerated —
//      DESIGN.md §7.5).
//   #5 API JSON {"ok":true,"url": mediaURL} -> terminal step
//      (isEmbed false) with the embed origin as Referer. Both
//      measured terminal shapes (signed .../v.m3u8 and the
//      extension-less cdn .../stream?t=...) land in the apps'
//      .video outcome (DESIGN.md §5).
// Every spec step carries all the headers its fetch needs (R4 —
// the engine's header merge is per-hop, not cumulative).
// =============================================================================

var JM_STREAM_HEADERS = { "Referer": "https://www.javmost.ws/", "User-Agent": DESKTOP_UA };

// The embed hosts gate their page on a browser-like header set,
// measured live 2026-11-25: pass 1 (any headers) answers 204 +
// Set-Cookie (the cookie IS pass 1's payload); pass 2 with the
// cookie but only UA+Referer STILL answers 204; pass 2 with the
// cookie plus this set answers 200 with the real embed page.
// Both embed steps therefore carry the full set (R4) so pass 1
// and pass 2 ride identically, exactly as a browser's iframe
// navigation sends them. (The decisive subset was not isolated;
// the set as a whole is what the site's own flow sends and what
// the proof's chain-mkmp.js used.)
var JM_EMBED_HEADERS = {
    "Referer": "https://www.javmost.ws/",
    "Accept": "text/html,application/xhtml+xml",
    "Accept-Language": "en-US,en;q=0.9",
    "Sec-Fetch-Dest": "iframe",
    "Sec-Fetch-Mode": "navigate",
    "Sec-Fetch-Site": "cross-site"
};

function jmEmptyStep() {
    return { url: "", isEmbed: false, headers: {} };
}

// x-embed-* metas from an embed page: attribute order varies
// (content-first in the measured pages) and the name may be
// unquoted; values are entity-decoded.
function jmEmbedMetas(html) {
    var out = {};
    var re = /<meta\b[^>]*>/gi, m;
    while ((m = re.exec(html)) !== null) {
        var tag = m[0];
        var nm = tag.match(/name\s*=\s*"?(x-embed-[a-z]+)"?/i);
        if (!nm) continue;
        var ct = tag.match(/content\s*=\s*"([^"]*)"/i) || tag.match(/content\s*=\s*'([^']*)'/i);
        if (!ct) continue;
        out[nm[1].toLowerCase().substring(8)] = PluginUtils.decodeEntities(ct[1]);
    }
    return out; // {token, api, et, sig}
}

function jmChainStep(html, url) {
    if (!url) return jmEmptyStep();
    var hashIdx = url.indexOf("#");
    var base = hashIdx === -1 ? url : url.substring(0, hashIdx);
    var frag = hashIdx === -1 ? "" : url.substring(hashIdx + 1);
    var text = html || "";
    // Direct-media passthrough (the references' shape; also the
    // #EXTM3U payload case).
    if (/\.(m3u8|mp4|m4v|mov|mpd)(\?|$)/i.test(base)) {
        return { url: base, isEmbed: false, headers: JM_STREAM_HEADERS, subtitles: [] };
    }
    if (text.indexOf("#EXTM3U") === 0) {
        return { url: base, isEmbed: false, headers: JM_STREAM_HEADERS, subtitles: [] };
    }
    var trimmed = text.replace(/^\s+/, "");
    // JSON payloads: the endpoint reply (#2) and the embed-API
    // reply (#5) are the only JSON shapes in the chain.
    if (trimmed.charAt(0) === "{") {
        var obj = null;
        try { obj = JSON.parse(trimmed); } catch (e) { obj = null; }
        if (obj) {
            if (obj.status === "success" && obj.data && obj.data.length) {
                return { url: String(obj.data[0]), isEmbed: true, headers: JM_EMBED_HEADERS };
            }
            if (obj.ok === true && typeof obj.url === "string" && obj.url) {
                var org = jmOrigin(base);
                return { url: obj.url, isEmbed: false, headers: org ? { "Referer": org + "/" } : {}, subtitles: [] };
            }
        }
        return jmEmptyStep();
    }
    // #1: the javmost detail page -> the form-POST spec.
    if (base.indexOf("javmost.ws/") !== -1 && text.indexOf("select_part(") !== -1) {
        var fm = frag.match(/g(\d+)(?:-p(\d+))?/);
        if (!fm) return jmEmptyStep(); // R1: bare detail URL (detail-open) — no spec.
        var group = fm[1], part = fm[2] || "1";
        var endpoint = jmEndpoint(text);
        if (!endpoint) return jmEmptyStep();
        var value = jmPageValue(text);
        if (!value) return jmEmptyStep();
        var calls = jmSelectPartCalls(text);
        var pick = null;
        for (var i = 0; i < calls.length; i++) {
            if (calls[i].group === group && calls[i].part === part) { pick = calls[i]; break; }
        }
        if (!pick) {
            var init = jmInitCall(text);
            if (init && init.group === group && init.part === part) pick = init;
        }
        if (!pick) return jmEmptyStep();
        return {
            url: endpoint,
            isEmbed: true,
            fetchMethod: "POST",
            postContentType: "form",
            postFields: {
                group: pick.group, part: pick.part,
                code: pick.code, code2: pick.code2, code3: pick.code3,
                value: value, sound: "av"
            },
            headers: { "Referer": JM + "/" }
        };
    }
    // #3/#4: the embed hosts (dooplaye / mostplayer).
    if (text.indexOf("x-embed-") !== -1 || base.indexOf("/embed/") !== -1) {
        var metas = jmEmbedMetas(text);
        if (metas.token && metas.api) {
            var api = metas.api.replace(/\/?$/, "/");
            var headers = { "X-Embed-Auth": "1" };
            if (metas.et) headers["X-Embed-ET"] = metas.et;
            if (metas.sig) headers["X-Embed-SIG"] = metas.sig;
            return {
                url: api + encodeURIComponent(metas.token),
                isEmbed: true,
                fetchMethod: "POST",
                postContentType: "json",
                postBody: JSON.stringify({ ref: jmOrigin(metas.api) }),
                headers: headers
            };
        }
        if (base.indexOf("/embed/") !== -1) {
            // Cookie pass: re-GET the same URL; the shared cookie
            // store now holds ci_session from pass 1.
            return { url: base, isEmbed: true, fetchMethod: "GET", refetch: true, headers: JM_EMBED_HEADERS };
        }
    }
    return jmEmptyStep();
}

function parseDetailResponse(html, url) {
    try {
        return JSON.stringify(jmChainStep(html, url));
    } catch (e) {
        return JSON.stringify({ url: "", isEmbed: false, headers: {} });
    }
}

function parseEmbedResponse(html, url) {
    try {
        return JSON.stringify(jmChainStep(html, url));
    } catch (e) {
        return JSON.stringify({ url: "", isEmbed: false, headers: {} });
    }
}

function parseCategoriesResponse(html) { return "[]"; }
function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }
