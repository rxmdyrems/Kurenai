// Kurenai own manga provider. Original code, MIT (see providers/README.md).
// Source: MangaDex public JSON API (https://api.mangadex.org).
var SOURCE_ID = 'mangadex';
var SITE = 'https://mangadex.org';
var API = 'https://api.mangadex.org';

function getInfo() {
  return { name: 'MangaDex', lang: 'en', baseUrl: SITE, logo: 'https://mangadex.org/favicon.ico', type: 'manga', version: '1.0.0' };
}

function _getJson(url) {
  return fetch(url, { headers: { 'User-Agent': 'Kurenai/1.0' } }).then(function (r) {
    try { return JSON.parse(r.body || '{}'); } catch (e) { return {}; }
  });
}

function _coverOf(manga) {
  var rels = (manga && manga.relationships) || [];
  for (var i = 0; i < rels.length; i++) {
    if (rels[i].type === 'cover_art' && rels[i].attributes && rels[i].attributes.fileName) {
      return 'https://uploads.mangadex.org/covers/' + manga.id + '/' + rels[i].attributes.fileName;
    }
  }
  return null;
}

function _titleOf(manga) {
  var t = (manga && manga.attributes && manga.attributes.title) || {};
  return t.en || t['ja-ro'] || t.ja || Object.values(t)[0] || manga.id;
}

function search(query, page, opts) {
  var p = page || 1;
  var url = API + '/manga?title=' + encodeURIComponent(query || '') +
    '&limit=24&offset=' + ((p - 1) * 24) + '&includes[]=cover_art&contentRating[]=safe&contentRating[]=suggestive';
  return _getJson(url).then(function (j) {
    var out = [];
    var list = j.data || [];
    for (var i = 0; i < list.length; i++) {
      var m = list[i];
      out.push({ id: m.id, title: _titleOf(m), url: m.id, cover: _coverOf(m), type: 'manga', sourceId: SOURCE_ID });
    }
    return out;
  });
}

function getHomePage(rowId, page, opts) {
  return search('', page || 1, opts);
}

function getDetail(url, opts) {
  var id = String(url);
  return _getJson(API + '/manga/' + id + '?includes[]=cover_art&includes[]=author&includes[]=artist').then(function (j) {
    var m = j.data || {};
    var a = m.attributes || {};
    var desc = a.description ? (a.description.en || Object.values(a.description)[0] || '') : '';
    return getChapters(id).then(function (chapters) {
      return {
        id: id, title: _titleOf(m), cover: _coverOf(m), url: id,
        description: desc, status: (a.status === 'completed' ? 'completed' : 'ongoing'),
        genres: [], studios: [], type: 'manga', sourceId: SOURCE_ID,
        chapters: chapters, episodes: chapters,
      };
    });
  });
}

function getChapters(url, opts) {
  var id = String(url);
  var all = [];
  function page(off) {
    var u = API + '/manga/' + id + '/feed?translatedLanguage[]=en&order[chapter]=asc&limit=100&offset=' + off;
    return _getJson(u).then(function (j) {
      var list = j.data || [];
      for (var i = 0; i < list.length; i++) {
        var ch = list[i];
        var ca = ch.attributes || {};
        var num = ca.chapter != null ? ca.chapter : '';
        var title = ca.title ? ('Ch. ' + num + ' ' + ca.title) : ('Chapter ' + num);
        all.push({ id: ch.id, title: title, url: ch.id, number: parseFloat(num) || 0 });
      }
      if (list.length === 100 && off < 900) return page(off + 100);
      return all;
    });
  }
  return page(0);
}

function getEpisodes(url, opts) { return getChapters(url, opts); }

function getPages(chapterUrl, opts) {
  var id = String(chapterUrl);
  return _getJson(API + '/at-home/server/' + id + '?forcePort443=false').then(function (j) {
    var base = j.baseUrl || '';
    var hash = j.chapter && j.chapter.hash;
    var files = (j.chapter && (j.chapter.data || j.chapter.dataSaver)) || [];
    if (!base || !hash) return [];
    var out = [];
    for (var i = 0; i < files.length; i++) {
      out.push({ url: base + '/data/' + hash + '/' + files[i] });
    }
    return out;
  });
}
