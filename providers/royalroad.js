// Kurenai own novel provider. Original code, MIT (see providers/README.md).
// Source: Royal Road public pages. HTML from fetch() body is parsed here with
// small local regex helpers (no host htmlText/absUrl is assumed).
var SOURCE_ID = 'royalroad';
var SITE = 'https://www.royalroad.com';
var UA = 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Kurenai';

function getInfo() {
  return { name: 'Royal Road', lang: 'en', baseUrl: SITE, logo: SITE + '/favicon.ico', type: 'novel', version: '1.0.0' };
}

function _fetch(url) {
  return fetch(url, { headers: { 'User-Agent': UA } });
}

function _abs(u) {
  if (!u) return u;
  if (u.indexOf('http') === 0) return u;
  if (u.indexOf('//') === 0) return 'https:' + u;
  if (u.charAt(0) === '/') return SITE + u;
  return SITE + '/' + u;
}

function _stripTags(s) {
  return String(s || '').replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').replace(/&nbsp;/g, ' ').trim();
}

function _attr(tag, name) {
  var m = tag.match(new RegExp(name + '\\s*=\\s*"([^"]*)"', 'i')) || tag.match(new RegExp(name + "\\s*=\\s*'([^']*)'", 'i'));
  return m ? m[1] : '';
}

function _itemsFromSearchHtml(html) {
  var out = [];
  var re = /<a[^>]+href="(\/fiction\/\d+[^"]*)"[^>]*>([\s\S]*?)<\/a>/gi;
  var seen = {};
  var m;
  while ((m = re.exec(html)) !== null) {
    var href = m[1];
    if (seen[href]) continue;
    var title = _stripTags(m[2]);
    if (!title || title.length < 2) continue;
    seen[href] = 1;
    out.push({ id: href, title: title, url: _abs(href), cover: null, type: 'novel', sourceId: SOURCE_ID });
  }
  return out;
}

function search(query, page, opts) {
  var p = page || 1;
  var url = SITE + '/fictionsearch?title=' + encodeURIComponent(query || '') + '&page=' + p;
  return _fetch(url).then(function (r) { return _itemsFromSearchHtml(r.body || ''); });
}

function _coverFromHtml(html) {
  var m = html.match(/<img[^>]+class="[^"]*fiction-cover[^"]*"[^>]*>/i);
  if (m) { var src = _attr(m[0], 'src'); if (src) return _abs(src); }
  return null;
}

function _titleFromHtml(html) {
  var m = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
  return m ? _stripTags(m[1]) : '';
}

function _chaptersFromHtml(html) {
  var out = [];
  var re = /<a[^>]+href="(\/fiction\/\d+\/[^"]*\/chapter\/\d+\/[^"]*)"[^>]*>([\s\S]*?)<\/a>/gi;
  var seen = {};
  var m;
  while ((m = re.exec(html)) !== null) {
    var href = m[1];
    if (seen[href]) continue;
    seen[href] = 1;
    var title = _stripTags(m[2]) || href;
    out.push({ id: _abs(href), title: title, url: _abs(href), number: out.length + 1 });
  }
  return out;
}

function getDetail(url, opts) {
  var u = _abs(String(url));
  return _fetch(u).then(function (r) {
    var html = r.body || '';
    var chapters = _chaptersFromHtml(html);
    return {
      id: String(url), title: _titleFromHtml(html), cover: _coverFromHtml(html), url: u,
      description: '', status: 'ongoing', genres: [], studios: [], type: 'novel', sourceId: SOURCE_ID,
      chapters: chapters, episodes: chapters,
    };
  });
}

function getChapters(url, opts) {
  return _fetch(_abs(String(url))).then(function (r) { return _chaptersFromHtml(r.body || ''); });
}

function getEpisodes(url, opts) { return getChapters(url, opts); }

function getText(chapterUrl, opts) {
  return _fetch(_abs(String(chapterUrl))).then(function (r) {
    var html = r.body || '';
    var m = html.match(/<div[^>]+class="[^"]*chapter-content[^"]*"[^>]*>([\s\S]*?)<\/div>\s*<\/div>/i) ||
            html.match(/<div[^>]+id="chapter-text"[^>]*>([\s\S]*?)<\/div>/i);
    var body = m ? m[1] : '';
    var title = _titleFromHtml(html);
    return { html: body, title: title };
  });
}
