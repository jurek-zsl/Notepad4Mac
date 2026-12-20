// NoteCode: a code editor on top of Notepad4Mac.
// Everything here is the public plugin API (docs/making-plugins.md); nothing in the app knows about NoteCode.
'use strict';

var ID = 'notecode';
var NO_TEXT = /\.(png|jpe?g|gif|bmp|ico|icns|pdf|zip|gz|tgz|7z|rar|dmg|pkg|o|a|dylib|so|class|jar|exe|bin|woff2?|ttf|otf|mov|mp[34]|wav|aiff|sqlite|db)$/i;

// ---------------------------------------------------------------- settings

function setting(name) { return n4m.settings.get(name); }
function tabSize() { var n = Math.floor(Number(setting('tabSize'))); return n >= 1 && n <= 16 ? n : 4; }
function indentUnit() { return setting('insertSpaces') === false ? '\t' : new Array(tabSize() + 1).join(' '); }

var globCache = { source: null, tests: [] };
function excluded(name) {
  var source = String(setting('excludeGlobs') || '');
  if (globCache.source !== source) {
    globCache = { source: source, tests: source.split(',').map(function (s) { return s.trim(); }).filter(Boolean).map(function (g) {
      return new RegExp('^' + g.replace(/[.+^${}()|[\]\\]/g, '\\$&').replace(/\*/g, '.*').replace(/\?/g, '.') + '$');
    }) };
  }
  return globCache.tests.some(function (re) { return re.test(name); });
}

// ---------------------------------------------------------------- helpers

function toast(text) { n4m.ui.toast(text); }
function base(path) { return path.slice(path.lastIndexOf('/') + 1); }
function parent(path) { var i = path.lastIndexOf('/'); return i > 0 ? path.slice(0, i) : '/'; }
function rel(path) { return root && path.indexOf(root + '/') === 0 ? path.slice(root.length + 1) : path; }
function ext(path) { var n = base(path), i = n.lastIndexOf('.'); return i > 0 ? n.slice(i + 1).toLowerCase() : ''; }
function fail(what) { return function (e) { toast(what + ': ' + (e && e.message ? e.message : e)); }; }
function validName(name) { return name && name !== '.' && name !== '..' && name.indexOf('/') < 0 && name.indexOf('\u0000') < 0; }

// ---------------------------------------------------------------- the folder and the explorer

var root = null;          // the folder that is open
var kids = {};            // folder path -> its entries { name, isDir, path, size }, folders first
var expandedDirs = {};    // folder path -> true while it is shown open
var selected = null;      // the row last clicked
var files = null;         // every file under root, for Go to File and Find in Files (rebuilt when stale)
var filesAt = 0;

async function load(dir) {
  var entries = await n4m.files.list(dir);
  var list = entries.filter(function (e) { return !excluded(e.name); })
    .map(function (e) { return { name: e.name, isDir: e.isDir, path: dir + '/' + e.name, size: e.size }; });
  list.sort(function (a, b) { return a.isDir === b.isDir ? 0 : (a.isDir ? -1 : 1); });
  kids[dir] = list;
}

async function reloadAll() {
  var dirs = Object.keys(kids);
  for (var i = 0; i < dirs.length; i++) {
    try { await load(dirs[i]); } catch (e) { delete kids[dirs[i]]; delete expandedDirs[dirs[i]]; }
  }
  files = null;
  drawExplorer();
}

async function setRoot(path) {
  root = path; kids = {}; expandedDirs = {}; selected = null; files = null;
  n4m.storage.set('root', path);
  try { await load(root); } catch (e) { toast('Cannot read ' + path); }
  drawExplorer(); drawSearch();
  n4m.window.showRegion('left', true);
}

function nodes(dir) {
  return (kids[dir] || []).map(function (e) {
    if (!e.isDir) return { id: e.path, title: e.name, icon: 'doc.text' };
    var open = !!expandedDirs[e.path];
    return { id: e.path, title: e.name, icon: 'folder', expandable: true, expanded: open, children: kids[e.path] ? nodes(e.path) : [] };
  });
}

function explorerView() {
  if (!root) {
    return { type: 'stack', axis: 'vertical', spacing: 8, children: [
      { type: 'text', text: 'No folder open', style: 'title' },
      { type: 'text', text: 'Open a folder to browse and search its files.', style: 'dim' },
      { type: 'button', id: 'open', title: 'Open Folder…' } ] };
  }
  return { type: 'stack', axis: 'vertical', spacing: 4, children: [
    { type: 'text', text: base(root).toUpperCase(), style: 'dim' },
    { type: 'stack', axis: 'horizontal', spacing: 2, children: [
      { type: 'button', id: 'newFile', title: 'New File' }, { type: 'button', id: 'newFolder', title: 'New Folder' },
      { type: 'button', id: 'refresh', title: 'Refresh' } ] },
    { type: 'scroll', child: { type: 'tree', id: 'tree', nodes: nodes(root) } } ] };
}

var explorer = n4m.ui.panel({
  id: 'explorer', region: 'activityBar', title: 'Explorer', icon: 'doc.on.doc', view: explorerView(),
  onClick: function (node) {
    if (node === 'open') openFolder();
    else if (node === 'newFile') newFile();
    else if (node === 'newFolder') newFolder();
    else if (node === 'refresh') reloadAll();
  },
  onSelect: function (node) {
    selected = node;
    if (!root || node.indexOf(root) !== 0) return;
    var dir = parent(node), entry = (kids[dir] || []).filter(function (e) { return e.path === node; })[0];
    if (entry && !entry.isDir) n4m.documents.open(node);
  },
  onExpand: async function (node) {
    expandedDirs[node] = true;
    if (!kids[node]) { try { await load(node); } catch (e) { fail('Cannot read ' + base(node))(e); } }
    drawExplorer();
  },
  onContextMenu: function (node) { selected = node; rowMenu(node); }
});

function drawExplorer() { explorer.update(explorerView()); }

function targetDir() {
  if (!root) return null;
  if (!selected) return root;
  var entry = (kids[parent(selected)] || []).filter(function (e) { return e.path === selected; })[0];
  return entry && !entry.isDir ? parent(selected) : (entry ? selected : root);
}

async function openFolder() {
  var path = await n4m.workspace.openFolder();
  if (path) await setRoot(path);
}

async function newFile() {
  var dir = targetDir(); if (!dir) return openFolder();
  var name = await n4m.ui.prompt('New file in ' + base(dir), 'name.ext', '');
  if (!name) return;
  if (!validName(name)) return toast('A file name cannot contain “/”');
  var path = dir + '/' + name;
  try {
    if (await n4m.files.exists(path)) return toast(name + ' already exists');
    await n4m.files.write(path, '');
    await load(dir); expandedDirs[dir] = true; files = null; drawExplorer();
    n4m.documents.open(path);
  } catch (e) { fail('Cannot create ' + name)(e); }
}

async function newFolder() {
  var dir = targetDir(); if (!dir) return openFolder();
  var name = await n4m.ui.prompt('New folder in ' + base(dir), 'folder name', '');
  if (!name) return;
  if (!validName(name)) return toast('A folder name cannot contain “/”');
  try {
    await n4m.files.mkdir(dir + '/' + name);
    await load(dir); expandedDirs[dir] = true; drawExplorer();
  } catch (e) { fail('Cannot create ' + name)(e); }
}

async function renameEntry(path) {
  var name = await n4m.ui.prompt('Rename ' + base(path), 'new name', base(path));
  if (!name || name === base(path)) return;
  if (!validName(name)) return toast('A name cannot contain “/”');
  try {
    await n4m.files.rename(path, parent(path) + '/' + name);
    await load(parent(path)); files = null; drawExplorer();
  } catch (e) { fail('Cannot rename')(e); }
}

async function deleteEntry(path) {
  if (!(await n4m.ui.confirm('Move “' + base(path) + '” to the Trash?'))) return;
  try {
    await n4m.files.remove(path);
    await load(parent(path)); files = null; selected = null; drawExplorer();
  } catch (e) { fail('Cannot delete')(e); }
}

async function rowMenu(path) {
  var actions = [
    ['New File…', newFile], ['New Folder…', newFolder],
    ['Rename…', function () { return renameEntry(path); }],
    ['Move to Trash', function () { return deleteEntry(path); }],
    ['Reveal in Finder', function () { n4m.workspace.reveal(path); }]
  ];
  var pick = await n4m.ui.quickPick(actions.map(function (a) { return a[0]; }), { placeholder: base(path) });
  if (pick !== null && pick !== undefined) await actions[pick][1]();
}

// ---------------------------------------------------------------- finding files

async function listFiles() {
  if (!root) return [];
  if (files && Date.now() - filesAt < 30000) return files;
  var out = [], stack = [root];
  while (stack.length && out.length < 20000) {
    var dir = stack.pop(), entries;
    try { entries = await n4m.files.list(dir); } catch (e) { continue; }
    for (var i = 0; i < entries.length; i++) {
      var e = entries[i];
      if (excluded(e.name)) continue;
      if (e.isDir) stack.push(dir + '/' + e.name); else out.push({ path: dir + '/' + e.name, size: e.size });
    }
  }
  out.sort(function (a, b) { return a.path < b.path ? -1 : 1; });
  files = out; filesAt = Date.now();
  return out;
}

async function quickOpen() {
  if (!root) { toast('Open a folder first'); return openFolder(); }
  var list = await listFiles();
  var items = list.map(function (f) { var r = rel(f.path); return { label: base(f.path), detail: parent(r) === '/' || r === base(r) ? '' : parent(r) }; });
  var pick = await n4m.ui.quickPick(items, { placeholder: 'Go to file in ' + base(root) });
  if (pick !== null && pick !== undefined) n4m.documents.open(list[pick].path);
}

async function commandPalette() {
  var list = n4m.commands.list().filter(function (c) { return c.id !== ID + '.commandPalette'; });
  var items = list.map(function (c) { return { label: c.title, detail: c.id }; });
  var pick = await n4m.ui.quickPick(items, { placeholder: 'Type a command' });
  if (pick !== null && pick !== undefined) n4m.commands.execute(list[pick].id);
}

async function gotoLine() {
  var answer = await n4m.ui.prompt('Go to line', 'line number', '');
  var n = Math.floor(Number(answer));
  if (!(n >= 1)) return;
  goTo(n);
}

function goTo(line) {
  if (n4m.editor.goToLine(line)) return;
  var current = n4m.documents.current();        // past the end: the end (a large file does not hand out its text)
  if (current && !current.large) n4m.editor.setSelection(current.text.length, current.text.length);
}

// ---------------------------------------------------------------- find in files

var search = { query: '', regex: false, matchCase: false, results: [], status: '', token: 0 };

function searchView() {
  var rows = search.results.map(function (r) { return { id: r.id, title: r.title, subtitle: r.text }; });
  return { type: 'stack', axis: 'vertical', spacing: 4, children: [
    { type: 'input', id: 'query', placeholder: root ? 'Find in ' + base(root) : 'Open a folder first', text: search.query },
    { type: 'stack', axis: 'horizontal', spacing: 2, children: [
      { type: 'button', id: 'case', title: search.matchCase ? 'Aa: on' : 'Aa: off' },
      { type: 'button', id: 'regex', title: search.regex ? '.*: on' : '.*: off' },
      { type: 'button', id: 'go', title: 'Search' } ] },
    { type: 'text', text: search.status, style: 'dim' },
    { type: 'scroll', child: { type: 'list', id: 'results', rows: rows } } ] };
}

var searchPanel = n4m.ui.panel({
  id: 'search', region: 'activityBar', title: 'Search', icon: 'magnifyingglass', view: searchView(),
  onChange: function (node, text) { if (node === 'query') search.query = text; },
  onSubmit: function (node, text) { if (node === 'query') { search.query = text; runSearch(); } },
  onClick: function (node) {
    if (node === 'case') { search.matchCase = !search.matchCase; drawSearch(); }
    else if (node === 'regex') { search.regex = !search.regex; drawSearch(); }
    else if (node === 'go') runSearch();
  },
  onSelect: function (node) {
    var colon = node.lastIndexOf(':');
    if (colon < 0) return;
    var path = node.slice(0, colon), line = Number(node.slice(colon + 1));
    n4m.documents.open(path);
    goTo(line);
  }
});

function drawSearch() { searchPanel.update(searchView()); }

async function runSearch() {
  if (!root) { search.status = 'Open a folder first'; return drawSearch(); }
  if (!search.query) return;
  var mine = ++search.token;
  var pattern;
  try { pattern = new RegExp(search.regex ? search.query : search.query.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), search.matchCase ? '' : 'i'); }
  catch (e) { search.status = 'Not a valid pattern: ' + e.message; return drawSearch(); }
  search.results = []; search.status = 'Searching…'; drawSearch();
  var list = await listFiles(), hits = 0, scanned = 0, LIMIT = 1000;
  for (var i = 0; i < list.length && search.token === mine && hits < LIMIT; i += 8) {
    var batch = list.slice(i, i + 8).filter(function (f) { return f.size <= 1048576 && !NO_TEXT.test(f.path); });
    var texts = await Promise.all(batch.map(function (f) { return n4m.files.read(f.path).catch(function () { return null; }); }));
    for (var k = 0; k < batch.length && hits < LIMIT; k++) {
      var text = texts[k];
      if (text === null || text.indexOf('\u0000') >= 0) continue;
      scanned++;
      var lines = text.split('\n');
      for (var n = 0; n < lines.length && hits < LIMIT; n++) {
        if (pattern.test(lines[n])) {
          hits++;
          search.results.push({ id: batch[k].path + ':' + (n + 1), title: rel(batch[k].path) + ':' + (n + 1), text: lines[n].trim().slice(0, 160) });
        }
      }
    }
    if ((i / 8) % 10 === 9) { search.status = hits + ' results so far…'; drawSearch(); }
  }
  if (search.token !== mine) return;
  search.status = (hits >= LIMIT ? 'First ' + LIMIT + ' results' : hits + (hits === 1 ? ' result' : ' results')) + ' in ' + scanned + ' files';
  drawSearch();
}

function findInFiles() {
  n4m.window.showRegion('left', true);
  var current = n4m.documents.current(), selection = current && current.selection;       // a large file gives no text and no selection
  if (current && current.text && selection.end > selection.start && selection.end - selection.start < 200 && current.text.slice(selection.start, selection.end).indexOf('\n') < 0) {
    search.query = current.text.slice(selection.start, selection.end);
  }
  drawSearch();
  searchPanel.show();
}

// ---------------------------------------------------------------- run commands

var run = { line: '', output: '', running: false };

function runView() {
  var tasks = taskList().map(function (t) { return { id: 'task:' + t.name, title: t.name, subtitle: t.command }; });
  return { type: 'split', axis: 'horizontal', children: [
    { type: 'stack', axis: 'vertical', spacing: 4, children: [
      { type: 'stack', axis: 'horizontal', spacing: 4, children: [
        { type: 'input', id: 'line', placeholder: 'A command to run in ' + (root ? base(root) : 'your home folder'), text: run.line },
        { type: 'button', id: 'run', title: run.running ? 'Running…' : 'Run' } ] },
      { type: 'scroll', child: { type: 'list', id: 'tasks', rows: tasks } } ] },
    { type: 'scroll', child: { type: 'text', text: run.output || 'Output appears here.', style: 'mono' } } ] };
}

function taskList() {
  return String(setting('tasks') || '').split('\n').map(function (l) {
    var i = l.indexOf('='); return i > 0 ? { name: l.slice(0, i).trim(), command: l.slice(i + 1).trim() } : null;
  }).filter(function (t) { return t && t.name && t.command; });
}

var runPanel = n4m.ui.panel({
  id: 'run', region: 'bottom', title: 'Run', icon: 'terminal', view: runView(),
  onChange: function (node, text) { if (node === 'line') run.line = text; },
  onSubmit: function (node, text) { if (node === 'line') { run.line = text; runLine(text); } },
  onClick: function (node) { if (node === 'run') runLine(run.line); },
  onSelect: function (node) { if (node.indexOf('task:') === 0) { var t = taskList().filter(function (x) { return 'task:' + x.name === node; })[0]; if (t) runLine(t.command); } }
});

function drawRun() { runPanel.update(runView()); }

async function runLine(line) {
  line = String(line || '').trim();
  if (!line || run.running) return;
  run.running = true; run.output = '$ ' + line + '\n'; drawRun();
  n4m.window.showRegion('bottom', true); runPanel.show();
  var started = Date.now();
  try {
    var r = await n4m.process.run('/bin/zsh', ['-lc', line], { cwd: root || '~', timeout: 600 });
    var text = (r.stdout || '') + (r.stderr ? (r.stdout ? '\n' : '') + r.stderr : '');
    if (text.length > 200000) text = '…\n' + text.slice(text.length - 200000);
    run.output = '$ ' + line + '\n' + text + '\n' + (r.timedOut ? '[timed out after 10 minutes]' : '[exit ' + r.code + ', ' + ((Date.now() - started) / 1000).toFixed(1) + ' s]');
  } catch (e) { run.output += '\n' + (e && e.message ? e.message : e); }
  run.running = false; drawRun();
}

async function runTask() {
  var tasks = taskList();
  if (!tasks.length) { n4m.window.showRegion('bottom', true); return toast('Add tasks in NoteCode’s settings, one per line: Name = command'); }
  var pick = await n4m.ui.quickPick(tasks.map(function (t) { return { label: t.name, detail: t.command }; }), { placeholder: 'Run task' });
  if (pick !== null && pick !== undefined) runLine(tasks[pick].command);
}

async function runCommand() {
  var line = await n4m.ui.prompt('Run in ' + (root ? base(root) : 'your home folder'), 'command', run.line);
  if (line) { run.line = line; runLine(line); }
}

// ---------------------------------------------------------------- editing commands

var LINE_COMMENT = { js: '//', jsx: '//', ts: '//', tsx: '//', mjs: '//', swift: '//', c: '//', h: '//', cc: '//', cpp: '//', hpp: '//', m: '//', mm: '//',
  java: '//', go: '//', rs: '//', kt: '//', cs: '//', scala: '//', dart: '//', php: '//', py: '#', rb: '#', sh: '#', bash: '#', zsh: '#', yml: '#',
  yaml: '#', toml: '#', r: '#', pl: '#', ps1: '#', conf: '#', ini: ';', sql: '--', lua: '--', hs: '--', tex: '%' };
var BLOCK_COMMENT = { html: ['<!--', '-->'], htm: ['<!--', '-->'], xml: ['<!--', '-->'], svg: ['<!--', '-->'], md: ['<!--', '-->'], css: ['/*', '*/'], scss: ['/*', '*/'] };

/** The whole lines the selection touches: [s, e) without the last line break. */
function selectedLines() {
  var text = n4m.editor.getText(), sel = n4m.editor.selection();
  var s = sel.start === 0 ? 0 : text.lastIndexOf('\n', sel.start - 1) + 1;
  var endRef = sel.end > sel.start && text.charAt(sel.end - 1) === '\n' ? sel.end - 1 : sel.end;
  var e = text.indexOf('\n', endRef); if (e < 0) e = text.length;
  return { text: text, sel: sel, s: s, e: e, lines: text.slice(s, e).split('\n') };
}

/** Replaces the lines and keeps the caret where it was relative to its text, or selects them all when several were selected. */
function rewrite(L, replacement) {
  var old = L.text.slice(L.s, L.e);
  if (replacement === old) return;
  n4m.editor.replace(L.s, L.e, replacement);
  if (L.sel.start === L.sel.end) {
    var caret = Math.min(Math.max(L.sel.start + replacement.length - old.length, L.s), L.s + replacement.length);
    n4m.editor.setSelection(caret, caret);
  } else n4m.editor.setSelection(L.s, L.s + replacement.length);
}

function toggleComment() {
  var d = n4m.documents.current(); if (!d) return;
  var token = LINE_COMMENT[d.language], block = BLOCK_COMMENT[d.language];
  if (!token && !block) return toast('NoteCode does not know the comment style of .' + (d.language || 'this file'));
  var L = selectedLines();
  var filled = L.lines.filter(function (l) { return l.trim() !== ''; });
  if (!filled.length) return;
  var commented = filled.every(function (l) {
    var t = l.trim();
    return token ? t.indexOf(token) === 0 : t.indexOf(block[0]) === 0 && t.slice(-block[1].length) === block[1];
  });
  var out;
  if (commented) {
    var esc = function (s) { return s.replace(/[.*+?^${}()|[\]\\\/]/g, '\\$&'); };
    out = L.lines.map(function (l) {
      if (l.trim() === '') return l;
      if (token) return l.replace(new RegExp('^(\\s*)' + esc(token) + ' ?'), '$1');
      return l.replace(new RegExp('^(\\s*)' + esc(block[0]) + ' ?'), '$1').replace(new RegExp(' ?' + esc(block[1]) + '\\s*$'), '');
    });
  } else {
    var indent = Math.min.apply(null, filled.map(function (l) { return l.match(/^\s*/)[0].length; }));
    out = L.lines.map(function (l) {
      if (l.trim() === '') return l;
      var head = l.slice(0, indent), rest = l.slice(indent);
      return token ? head + token + ' ' + rest : head + block[0] + ' ' + rest + ' ' + block[1];
    });
  }
  rewrite(L, out.join('\n'));
}

function indentLines() {
  var L = selectedLines(), unit = indentUnit();
  var single = L.sel.start === L.sel.end && L.lines.length === 1;
  rewrite(L, L.lines.map(function (l) { return l.trim() === '' && !single ? l : unit + l; }).join('\n'));
}

function outdentLines() {
  var L = selectedLines(), size = tabSize();
  rewrite(L, L.lines.map(function (l) {
    if (l.charAt(0) === '\t') return l.slice(1);
    var n = 0; while (n < size && l.charAt(n) === ' ') n++;
    return l.slice(n);
  }).join('\n'));
}

function duplicateLine() {
  var L = selectedLines(), block = L.text.slice(L.s, L.e);
  n4m.editor.replace(L.e, L.e, '\n' + block);
  n4m.editor.setSelection(L.e + 1, L.e + 1 + block.length);
}

function moveLine(delta) {
  var L = selectedLines(), block = L.text.slice(L.s, L.e);
  if (delta < 0) {
    if (L.s === 0) return;
    var ps = L.s - 1 === 0 ? 0 : L.text.lastIndexOf('\n', L.s - 2) + 1, prev = L.text.slice(ps, L.s - 1);
    n4m.editor.replace(ps, L.e, block + '\n' + prev);
    n4m.editor.setSelection(L.sel.start - prev.length - 1, L.sel.end - prev.length - 1);
  } else {
    if (L.e >= L.text.length) return;
    var ne = L.text.indexOf('\n', L.e + 1); if (ne < 0) ne = L.text.length;
    var next = L.text.slice(L.e + 1, ne);
    n4m.editor.replace(L.s, ne, next + '\n' + block);
    n4m.editor.setSelection(L.sel.start + next.length + 1, L.sel.end + next.length + 1);
  }
}

// ---------------------------------------------------------------- status bar

function languageName(language) {
  var all = n4m.editor.languages();
  for (var i = 0; i < all.length; i++) if (all[i].extensions.indexOf(language) >= 0 || all[i].language === language) return all[i].name;
  return 'Plain Text';
}

function drawStatus() {
  var d = n4m.documents.current();
  n4m.ui.statusItem(ID + '.language', { text: d ? languageName(d.language) : '', tooltip: 'Change the language of this document', onClick: pickLanguage });
  n4m.ui.statusItem(ID + '.indent', { text: (setting('insertSpaces') === false ? 'Tabs: ' : 'Spaces: ') + tabSize(), tooltip: 'Change how NoteCode indents', onClick: pickIndent });
}

async function pickLanguage() {
  var all = n4m.editor.languages();
  var items = [{ label: 'Auto Detect', detail: 'by file extension' }].concat(all.map(function (l) { return { label: l.name, detail: l.language }; }));
  var pick = await n4m.ui.quickPick(items, { placeholder: 'Select a language' });
  if (pick === null || pick === undefined) return;
  n4m.editor.setLanguage(pick === 0 ? 'auto' : all[pick - 1].language);
}

async function pickIndent() {
  var choices = [['Spaces: 2', 2, true], ['Spaces: 4', 4, true], ['Spaces: 8', 8, true], ['Tabs (shown 4 wide)', 4, false]];
  var pick = await n4m.ui.quickPick(choices.map(function (c) { return c[0]; }), { placeholder: 'Indent using' });
  if (pick === null || pick === undefined) return;
  n4m.settings.set('tabSize', choices[pick][1]); n4m.settings.set('insertSpaces', choices[pick][2]);
  drawStatus();
}

// ---------------------------------------------------------------- applying settings and the editor look

function applyLook() {
  n4m.editor.setOption('syntaxHighlighting', true);
  n4m.editor.setOption('highlightCurrentLine', true);
  n4m.editor.setOption('matchBrackets', true);
  n4m.editor.setOption('autoIndent', true);
  n4m.editor.setOption('autoCloseBrackets', true);
  n4m.editor.lineNumbers(true);
  try { n4m.editor.setFont(String(setting('fontName') || 'Menlo'), Number(setting('fontSize')) || 13); } catch (e) { console.log('font: ' + e.message); }
  var theme = String(setting('theme') || 'dark-plus');
  n4m.ui.setTheme(theme === 'none' ? null : theme);
}

// ---------------------------------------------------------------- commands

var commands = {
  openFolder: openFolder, newFile: newFile, newFolder: newFolder, refresh: reloadAll,
  toggleSidebar: function () { sidebarShown = !sidebarShown; n4m.window.showRegion('left', sidebarShown); },
  togglePanel: function () { panelShown = !panelShown; n4m.window.showRegion('bottom', panelShown); },
  quickOpen: quickOpen, commandPalette: commandPalette, findInFiles: findInFiles, gotoLine: gotoLine,
  runTask: runTask, runCommand: runCommand,
  toggleComment: toggleComment, indent: indentLines, outdent: outdentLines,
  duplicateLine: duplicateLine, moveLineUp: function () { moveLine(-1); }, moveLineDown: function () { moveLine(1); },
  newTab: function () { n4m.window.newTab(); },
  closeTab: function () { var d = n4m.documents.current(); if (d) n4m.documents.close(d.id); },
  nextTab: function () { n4m.documents.next(); }, previousTab: function () { n4m.documents.previous(); },
  save: function () { n4m.documents.save(); }
};
var sidebarShown = true, panelShown = false;

Object.keys(commands).forEach(function (name) {
  n4m.commands.register(ID + '.' + name, function () {
    try {
      var r = commands[name]();
      if (r && r.catch) r.catch(fail(name));
    } catch (e) { fail(name)(e); }
  });
});

// For other plugins and scripts: execute('notecode.search', 'text') and execute('notecode.run', 'make test').
n4m.commands.register(ID + '.search', function (query) { search.query = String(query || ''); findInFiles(); return runSearch(); });
n4m.commands.register(ID + '.run', function (line) { return runLine(line); });

// ---------------------------------------------------------------- start

applyLook();
n4m.window.showRegion('bottom', false);

n4m.documents.on('activate', drawStatus);
n4m.documents.on('open', drawStatus);
n4m.documents.on('save', function (e) {
  if (root && e && e.path && e.path.indexOf(root + '/') === 0) {
    files = null;
    var dir = parent(e.path);
    if (kids[dir]) load(dir).then(drawExplorer).catch(function () {});
  }
});
n4m.settings.on('change', function (e) {
  if (e.key === 'excludeGlobs') reloadAll();
  if (e.key === 'tasks') drawRun();
  if (e.key === 'theme' || e.key === 'fontName' || e.key === 'fontSize') applyLook();
  drawStatus();
});
drawStatus();

(async function restore() {
  var saved = n4m.storage.get('root'), folders = n4m.workspace.folders();
  if (!(saved && folders.indexOf(saved) >= 0)) saved = folders[0];   // a folder the user opened for NoteCode before
  if (saved) await setRoot(saved);
  else { drawExplorer(); drawSearch(); }
})().catch(fail('Start-up'));
