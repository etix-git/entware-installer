/* Entware Installer: the app's screen, with Overview, Packages and Log tabs.
   Everything that touches the TV is scripts/entware-webos.sh, run as root through Homebrew
   Channel's exec. The script answers in key=value lines that start with "ew=1"; an answer without
   that line means the shell never ran it: no root, or no Homebrew Channel. */
(function () {
  'use strict';

  var HBCHANNEL_EXEC = 'luna://org.webosbrew.hbchannel.service/exec';
  var APP_DIR = decodeURIComponent(location.pathname.replace(/\/[^\/]*$/, ''));
  var SCRIPT = APP_DIR + '/scripts/entware-webos.sh';
  var POLL_MS = 1000;
  var CONFIRM_MS = 5000;
  var REFRESH_MIN_MS = 400;   // the "Refreshing…" state stays this long, so a press is always seen
  var LOG_LINES = 400;
  var LOG_STEP = 84;          // px per Up/Down in the log: three lines
  var APP_MANAGER_LAUNCH = 'luna://com.webos.applicationManager/launch';
  var BROWSER_ID = 'com.webos.app.browser';
  var TABS = ['overview', 'packages', 'log'];
  var SCROLLERS = { log: 'log', pkglist: 'pkglist' };   // focusable rows that scroll with Up/Down

  var T = {
    status: 'Status',
    tabOverview: 'Overview',
    tabLog: 'Log',
    tabPackages: 'Packages',
    root: 'Root',
    rootYes: 'yes, through Homebrew Channel',
    noRoot: 'No root',
    entware: 'Entware',
    opt: '/opt',
    boot: 'Start at boot',
    shell: 'Shell (~/.profile)',
    yes: 'yes', no: 'no', on: 'on', off: 'off', checking: 'checking…',
    notInstalled: 'not installed',
    installing: 'installing…',
    installFailedShort: 'install failed',
    installedIn: 'in {root} ({arch})',
    mounted: 'mounted', notMounted: 'not mounted', noOpt: 'missing on this TV',

    chipInstalled: 'Installed', chipNotInstalled: 'Not installed', chipInstalling: 'Installing…',
    chipFailed: 'Install failed',
    descInstall: 'Installs Entware\'s base system into /media/entware and mounts it on /opt at every boot. '
      + 'Then opkg installs packages from Entware over ssh.',
    descInstalled: 'Installed in {root} ({arch}). Install packages over ssh: opkg install mc htop nano',
    descRunning: 'Entware is being installed. Follow it on the Log tab.',
    descNoRoot: 'The app runs its script as root through Homebrew Channel. Root the TV and install '
      + 'Homebrew Channel, then press Refresh.',
    descChecking: 'Asking the TV…',
    noOpt: 'This TV has no /opt directory, so Entware cannot be mounted there.',

    roomChecking: 'Checking the room for Entware…',
    spaceLine: 'Needed ≈ {need} MB, recommended ≈ {want} MB, free {free} MB on {path}.',
    spaceLow: 'Less than 100 MB will be left for packages. You can still install.',
    spaceShort: 'Not enough room for Entware.',
    spaceUnknown: 'Could not read the Entware package list: is the TV online?',

    install: 'Install Entware',
    showLog: 'Show the log',
    sectionShell: 'Boot and shell',
    connected: 'Start at boot and in the shell',
    connectedSub: 'Mount /opt at every boot and add Entware to root\'s ~/.profile.',
    runNow: 'Mounted now',
    runNowSub: 'Entware is on /opt and its services are running.',
    replaceOpkg: 'Use Entware\'s opkg as opkg',
    replaceOpkgSub: 'Off: opkg is the system\'s, and Entware\'s stays available as epkg.',
    motd: 'Welcome screen at ssh login',
    motdSub: 'System and Entware information when you log in.',
    nextLogin: 'Shell options apply from the next ssh login.',
    sectionRemove: 'Remove',
    remove: 'Remove from this TV',
    removeSub: 'Stops Entware and removes the boot script and the shell block. Entware\'s files stay '
      + 'in /media/entware.',
    removeNote: 'Uninstalling the app keeps Entware installed and running. To remove Entware, use a '
      + 'button here first.',
    purge: 'Remove Entware completely',
    purgeSub: 'Also deletes /media/entware, with every package installed.',
    confirm: 'Press OK again to confirm',

    refresh: 'Refresh',
    refreshing: 'Refreshing…',
    working: 'Working…',
    updated: 'Updated {time}',
    noLog: 'Nothing here yet. Every action the app takes is written here: the install, removal, '
      + 'the switches, and what happened at boot.',
    removed: 'Removed from this TV; Entware\'s files are kept',
    purged: 'Entware is removed from this TV',
    doneOk: 'Done',

    // The Packages tab. Its first lines quote Entware's own description (github.com/Entware/Entware
    // and entware.net).
    pkChip: 'Ultimate repo for embedded devices',
    pkAbout: 'A software repository for network attached storages, routers and other embedded devices.',
    pkMerged: 'Entware-ng and Entware-ng-3x merged into Entware. Source: https://github.com/Entware/Entware',
    pkHow: 'Install over ssh: opkg update, then opkg install name. The build system is GPL-2.0; each '
      + 'package has its own licence.',
    pkLinks: 'Links',
    linkSite: 'entware.net',
    linkSiteSub: 'news and changelogs',
    linkList: 'Package list',
    linkListSub: 'every package for {arch}',
    linkWiki: 'Entware wiki',
    linkWikiSub: 'guides and answers',
    open: 'Open',
    opening: 'Opening {url} in the browser…',
    openFailed: 'Could not open the browser',
    pkOnTv: 'On this TV',
    pkInstalled: 'Installed',
    pkByYou: '{n} installed by you',
    pkAvailable: 'Available',
    pkListFrom: 'list from {time}',
    pkNoListShort: 'run opkg update',
    pkSize: 'Entware takes',
    pkFree: '{free} MB free',
    pkInstalledList: 'Installed packages',
    pkYou: 'you',
    pkLoading: 'Reading the package lists…',
    pkNotInstalled: 'Entware is not installed yet: install it on the Overview tab.',
    pkNotMounted: 'Entware is not mounted: turn on “Mounted now” on the Overview tab.',
    pkNoLists: 'No package lists yet, so no descriptions: run opkg update over ssh.',

    keySelect: 'Select', keyTabs: 'Tabs', keyOk: 'Apply', keyBack: 'Back / close',

    needRoot: 'Root privileges required (Homebrew Channel)',
    failed: 'Failed: {error}',
    installDone: 'Entware is installed',
    installFailed: 'The install failed: see the log',
    hintLegacyProfile: 'Your ~/.profile has the old PATH and alias lines: they are replaced by one block.',
    hintLegacyInit: 'The old init.d/00_entware is replaced (a script file is kept as 00_entware.bak).',
    hintLegacyOpkgConf: 'Entware\'s opkg.conf is bind-mounted over the system\'s (the old setup): this is undone.'
  };

  function t(key, vars) {
    return String(T[key] !== undefined ? T[key] : key).replace(/\{(\w+)\}/g, function (m, k) {
      return vars && vars[k] !== undefined ? vars[k] : m;
    });
  }

  function $(id) { return document.getElementById(id); }

  /* ------------------------------------------------------------------ the TV -- */

  var pending = [];   // a bridge must stay referenced until it answers

  function shellQuote(s) { return '\'' + String(s).replace(/'/g, '\'\\\'\'') + '\''; }

  function parse(out) {
    var map = {};
    String(out).split('\n').forEach(function (line) {
      var i = line.indexOf('=');
      if (i > 0) map[line.slice(0, i)] = line.slice(i + 1);
    });
    return map;
  }

  /* run(args, cb): cb(map, text) with map === null when the script did not run at all. */
  function run(args, cb) {
    if (typeof window.PalmServiceBridge === 'undefined') { cb(null, ''); return; }
    var bridge = new window.PalmServiceBridge();
    pending.push(bridge);
    bridge.onservicecallback = function (payload) {
      pending.splice(pending.indexOf(bridge), 1);
      var res = {};
      try { res = JSON.parse(payload); } catch (e) { /* no answer */ }
      var out = String(res.stdoutString || res.stdout || '');
      if (/^ew=1$/m.test(out)) {
        cb(parse(out), out.replace(/^ew=1\n?/, ''));
      } else {
        console.warn('[entware] exec: ' + (res.errorText || 'no answer') + ' ' + (res.stderrString || ''));
        cb(null, '');
      }
    };
    bridge.call(HBCHANNEL_EXEC, JSON.stringify({ command: 'sh ' + shellQuote(SCRIPT) + ' ' + args }));
  }

  /* luna(uri, params, cb): a plain Luna call as the app; cb(answer) or cb(null). */
  function luna(uri, params, cb) {
    if (typeof window.PalmServiceBridge === 'undefined') { cb(null); return; }
    var bridge = new window.PalmServiceBridge();
    pending.push(bridge);
    bridge.onservicecallback = function (payload) {
      pending.splice(pending.indexOf(bridge), 1);
      var res = null;
      try { res = JSON.parse(payload); } catch (e) { /* no answer */ }
      cb(res);
    };
    bridge.call(uri, JSON.stringify(params));
  }

  /* A page in the TV's browser: launched as the app, else through the script (as root). */
  function openUrl(url) {
    toast(t('opening', { url: url }));
    luna(APP_MANAGER_LAUNCH, { id: BROWSER_ID, params: { target: url } }, function (res) {
      if (res && res.returnValue) return;
      run('open ' + shellQuote(url), function (map) {
        if (!map || map.error) toast(t('openFailed'), true);
      });
    });
  }

  /* ----------------------------------------------------------------- state -- */

  var st = {
    root: null,         // null: not asked yet
    status: {},
    space: null,        // the space command's answer, or 'checking'
    log: '',
    pk: null,           // the packages command's answer, with .list; or 'loading'
    busy: false,        // an action is on its way
    refreshing: false,  // Refresh was pressed and has not finished
    updated: null,      // when the status was last read
    confirm: null,      // the action waiting for a second OK
    tab: 'overview',
    focus: null,        // the focused row: 'tabs', an item id, 'log' or 'refresh'
    moved: false,       // until the user moves, the first enabled item has the focus
    logToEnd: false     // scroll the log to its end at the next render
  };
  var pollTimer = null;
  var confirmTimer = null;

  function stamp() { st.updated = new Date(); }

  function refresh(cb) {
    run('status', function (map) {
      st.root = !!map;
      st.status = map || {};
      stamp();
      if (!map) { toast(t('needRoot'), true); render(); if (cb) cb(); return; }
      var s = st.status;
      if (s.installed === '0' && s.opt_dir === '1' && !st.space && s.job !== 'running') checkSpace();
      if (s.job === 'running') schedulePoll();
      if (st.tab === 'packages') {
        readPackages(cb);
      } else if (st.tab === 'log' || s.job === 'running' || s.job === 'failed') {
        readLog(cb);
      } else {
        render();
        if (cb) cb();
      }
    });
  }

  function checkSpace() {
    st.space = 'checking';
    run('space', function (map) {
      st.space = map || null;
      render();
    });
  }

  function readLog(cb) {
    run('log ' + LOG_LINES, function (map, text) {
      if (map) st.log = text;
      render();
      if (cb) cb();
    });
  }

  /* "pkg=" lines: name TAB version TAB 1 when the user asked for it TAB description. */
  function readPackages(cb) {
    if (!st.pk) st.pk = 'loading';
    run('packages', function (map, text) {
      if (map) {
        map.list = [];
        text.split('\n').forEach(function (line) {
          if (line.indexOf('pkg=') !== 0) return;
          var f = line.slice(4).split('\t');
          map.list.push({ name: f[0], version: f[1] || '', user: f[2] === '1', desc: f[3] || '' });
        });
        map.list.sort(function (a, b) {
          return a.user !== b.user ? (a.user ? -1 : 1) : a.name < b.name ? -1 : a.name > b.name ? 1 : 0;
        });
        st.pk = map;
      } else if (st.pk === 'loading') {
        st.pk = null;
      }
      render();
      if (cb) cb();
    });
  }

  function schedulePoll() {
    if (pollTimer) return;
    pollTimer = setTimeout(function () {
      pollTimer = null;
      var was = st.status.job;
      run('status', function (map) {
        if (!map) { refresh(); return; }
        st.status = map;
        stamp();
        readLog();
        if (map.job === 'running') schedulePoll();
        else if (was === 'running') toast(t(map.job === 'done' ? 'installDone' : 'installFailed'), map.job !== 'done');
        render();
      });
    }, POLL_MS);
  }

  /* Refresh, as pressed: it shows "Refreshing…" for at least REFRESH_MIN_MS. */
  function pressRefresh() {
    if (st.refreshing) return;
    st.refreshing = true;
    if (st.status.installed !== '1' && st.status.job !== 'running') st.space = null;   // ask the room again
    render();
    var started = Date.now();
    refresh(function () {
      setTimeout(function () {
        st.refreshing = false;
        render();
      }, Math.max(0, REFRESH_MIN_MS - (Date.now() - started)));
    });
  }

  /* An action: the script's answer either carries result=… or error=…. While it runs, an open
     Log tab follows the journal. */
  function act(args, showLog) {
    st.busy = true;
    if (showLog) setTab('log');
    render();
    var follow = setInterval(function () { if (st.tab === 'log') readLog(); }, POLL_MS);
    run(args, function (map) {
      clearInterval(follow);
      st.busy = false;
      if (args.indexOf('uninstall') === 0) st.space = null;   // the room is asked again
      if (!map) toast(t('needRoot'), true);
      else if (map.error) toast(t('failed', { error: map.error }), true);
      else if (args === 'uninstall --purge') toast(t('purged'));
      else if (args === 'uninstall') toast(t('removed'));
      else if (showLog) toast(t('doneOk'));
      refresh();
    });
  }

  /* ----------------------------------------------------------------- items -- */

  function mb(kb) { return Math.round(Number(kb) / 1024); }

  /* The Overview's items for the current state, in order:
     { id, section, type: 'button'|'toggle', kind, label, sub, on, disabled, confirm, run } */
  function items() {
    var s = st.status;
    var list = [];
    if (!st.root) return list;
    var running = s.job === 'running';
    if (running) {
      list.push({ id: 'showlog', section: 'entware', type: 'button', kind: 'secondary', label: t('showLog'),
        run: function () { setTab('log'); } });
    } else if (s.installed !== '1') {
      var sp = st.space && st.space.space;
      list.push({
        id: 'install', section: 'entware', type: 'button', kind: 'primary', label: t('install'),
        disabled: st.busy || s.opt_dir !== '1' || !(sp === 'ok' || sp === 'low'),
        run: function () { setTab('log'); act('install'); }
      });
    } else {
      var connected = s.boot === '1' && s.profile === '1';
      var mounted = s.mounted === '1';
      var opkg = s.opkg !== '0';
      var motd = s.motd === '1';
      list.push({ id: 'connected', section: 'shell', type: 'toggle', label: t('connected'), sub: t('connectedSub'),
        on: connected, run: function () { act(connected ? 'disable' : 'enable'); } });
      list.push({ id: 'mounted', section: 'shell', type: 'toggle', label: t('runNow'), sub: t('runNowSub'),
        on: mounted, run: function () { act(mounted ? 'stop' : 'start'); } });
      list.push({ id: 'opkg', section: 'shell', type: 'toggle', label: t('replaceOpkg'), sub: t('replaceOpkgSub'),
        on: opkg, run: function () { act('set opkg ' + (opkg ? 'off' : 'on')); } });
      list.push({ id: 'motd', section: 'shell', type: 'toggle', label: t('motd'), sub: t('motdSub'),
        on: motd, run: function () { act('set motd ' + (motd ? 'off' : 'on')); } });
    }
    if (s.installed === '1' || s.boot === '1' || s.profile === '1') {
      list.push({ id: 'remove', section: 'remove', type: 'button', kind: 'danger', label: t('remove'),
        sub: t('removeSub'), confirm: true, disabled: running, run: function () { act('uninstall', true); } });
    }
    if (s.installed === '1') {
      list.push({ id: 'purge', section: 'remove', type: 'button', kind: 'danger', label: t('purge'),
        sub: t('purgeSub'), confirm: true, disabled: running, run: function () { act('uninstall --purge', true); } });
    }
    list.forEach(function (b) { if (st.busy) b.disabled = true; });
    return list;
  }

  function press(b) {
    if (!b || b.disabled || st.busy) return;
    if (b.confirm && st.confirm !== b.id) {
      st.confirm = b.id;
      clearTimeout(confirmTimer);
      confirmTimer = setTimeout(function () { st.confirm = null; render(); }, CONFIRM_MS);
      render();
      return;
    }
    st.confirm = null;
    b.run();
  }

  function setTab(tab) {
    if (st.tab === tab) return;
    st.tab = tab;
    st.confirm = null;
    if (st.focus !== 'tabs') { st.focus = null; st.moved = false; }
    if (tab === 'log') { st.logToEnd = true; readLog(); }
    if (tab === 'packages') readPackages();
    render();
  }

  function stepTab(step) {
    var i = TABS.indexOf(st.tab) + step;
    if (i >= 0 && i < TABS.length) setTab(TABS[i]);
  }

  /* The Packages tab's links: { id, label, sub, url } */
  function links() {
    var arch = (st.pk && st.pk.arch) || st.status.arch || 'armv7sf-k3.2';
    return [
      { id: 'link-site', label: t('linkSite'), sub: t('linkSiteSub'), url: 'https://entware.net/' },
      { id: 'link-list', label: t('linkList'), sub: t('linkListSub', { arch: arch }),
        url: 'http://bin.entware.net/' + arch + '/Packages.html' },
      { id: 'link-wiki', label: t('linkWiki'), sub: t('linkWikiSub'), url: 'https://github.com/Entware/Entware/wiki' }
    ];
  }

  /* ---------------------------------------------------------------- render -- */

  var current = [];   // the Overview's items as last drawn
  var rows = [];      // the focus order: 'tabs', the tab's items, 'refresh'

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }

  function focusTo(id) {
    st.focus = id;
    st.moved = true;
    if (st.confirm && st.confirm !== id) st.confirm = null;
    render();
  }

  function renderTabs() {
    var nav = $('tabs');
    nav.innerHTML = '';
    [['overview', t('tabOverview')], ['packages', t('tabPackages')], ['log', t('tabLog')]].forEach(function (tab) {
      var node = el('div', 'tab' + (st.tab === tab[0] ? ' active' : '') +
        (st.tab === tab[0] && st.focus === 'tabs' ? ' focus' : ''), tab[1]);
      if (tab[0] === 'log' && st.status.job === 'running') node.appendChild(el('span', 'dot'));
      node.addEventListener('click', function () { setTab(tab[0]); });
      nav.appendChild(node);
    });
  }

  function renderFacts() {
    var s = st.status;
    $('statusTitle').textContent = t('status');
    var ul = $('facts');
    ul.innerHTML = '';
    function fact(label, value, state) {
      var li = el('li');
      li.appendChild(el('span', 'dot ' + (state || '')));
      var box = el('div');
      box.appendChild(el('div', 'label', label));
      box.appendChild(el('div', 'value ' + (state === 'off' ? '' : state || ''), value));
      li.appendChild(box);
      ul.appendChild(li);
    }
    if (st.root === null) { fact(t('root'), t('checking'), 'wait'); return; }
    fact(t('root'), t(st.root ? 'rootYes' : 'no'), st.root ? 'ok' : 'bad');
    if (!st.root) return;
    fact(t('opt'), s.opt_dir !== '1' ? t('noOpt') : t(s.mounted === '1' ? 'mounted' : 'notMounted'),
      s.opt_dir !== '1' ? 'bad' : (s.mounted === '1' ? 'ok' : 'off'));
    if (s.installed === '1') fact(t('entware'), t('installedIn', { root: s.root, arch: s.arch }), 'ok');
    else if (s.job === 'running') fact(t('entware'), t('installing'), 'wait');
    else if (s.job === 'failed') fact(t('entware'), t('installFailedShort'), 'bad');
    else fact(t('entware'), t('notInstalled'), 'off');
    fact(t('boot'), t(s.boot === '1' ? 'on' : 'off'), s.boot === '1' ? 'ok' : 'off');
    fact(t('shell'), t(s.profile === '1' ? 'on' : 'off'), s.profile === '1' ? 'ok' : 'off');
  }

  function renderKeys() {
    var ul = $('keys');
    if (ul.firstChild) return;
    [['↑ ↓', 'keySelect'], ['← →', 'keyTabs'], ['OK', 'keyOk'], ['Back', 'keyBack']].forEach(function (k) {
      var li = el('li');
      li.appendChild(el('kbd', '', k[0]));
      li.appendChild(document.createTextNode(t(k[1])));
      ul.appendChild(li);
    });
  }

  function itemNode(b) {
    var focused = st.focus === b.id;
    var node;
    if (b.type === 'toggle') {
      node = el('div', 'row' + (focused ? ' focus' : '') + (b.disabled ? ' disabled' : ''));
      var text = el('div', 'text');
      text.appendChild(el('div', 'label', b.label));
      text.appendChild(el('div', 'sub', b.sub));
      node.appendChild(text);
      node.appendChild(el('span', 'switch' + (b.on ? ' on' : '')));
      node.appendChild(el('span', 'state' + (b.on ? ' on' : ''), t(b.on ? 'on' : 'off').toUpperCase()));
    } else {
      var confirming = st.confirm === b.id;
      node = el('button', ['btn', b.kind || '', focused ? 'focus' : '', confirming ? 'confirm' : ''].join(' '),
        confirming ? t('confirm') : b.label);
      node.disabled = !!b.disabled;
    }
    node.addEventListener('mouseenter', function () { if (!b.disabled && st.focus !== b.id) focusTo(b.id); });
    node.addEventListener('click', function () { st.focus = b.id; st.moved = true; press(b); });
    return node;
  }

  function section(title, chip) {
    var sec = el('section', 'section');
    var h = el('h2', '', title);
    if (chip) h.appendChild(el('span', 'chip ' + chip[0], chip[1]));
    sec.appendChild(h);
    $('overview').appendChild(sec);
    return sec;
  }

  function renderOverview() {
    var s = st.status;
    var box = $('overview');
    box.innerHTML = '';
    if (st.root === null) { section(t('entware')).appendChild(el('p', 'desc', t('descChecking'))); return; }
    if (!st.root) {
      var nr = section(t('entware'), ['bad', t('noRoot')]);
      nr.appendChild(el('p', 'desc', t('descNoRoot')));
      return;
    }

    var running = s.job === 'running';
    var chip = s.installed === '1' ? ['ok', t('chipInstalled')] : running ? ['run', t('chipInstalling')]
      : s.job === 'failed' ? ['bad', t('chipFailed')] : ['', t('chipNotInstalled')];
    var main = section(t('entware'), chip);
    main.appendChild(el('p', 'desc', s.installed === '1' ? t('descInstalled', { root: s.root, arch: s.arch })
      : running ? t('descRunning') : t('descInstall')));
    if (s.opt_dir !== '1') main.appendChild(el('p', 'note error', t('noOpt')));

    if (s.installed !== '1' && !running && st.space && s.opt_dir === '1') {
      var note = el('p', 'note');
      if (st.space === 'checking') {
        note.className = 'note checking';
        note.textContent = t('roomChecking');
      } else {
        var sp = st.space.space || 'unknown';
        note.className = 'note ' + sp;
        var text = '';
        if (st.space.space_need_kb) {
          text = t('spaceLine', { need: mb(st.space.space_need_kb), want: mb(st.space.space_want_kb),
            free: mb(st.space.space_free_kb), path: st.space.space_path });
        }
        if (sp === 'low') text += ' ' + t('spaceLow');
        if (sp === 'short') text += ' ' + t('spaceShort');
        if (sp === 'unknown') text = t('spaceUnknown');
        note.textContent = text;
      }
      main.appendChild(note);
    }

    current.forEach(function (b) { if (b.section === 'entware') main.appendChild(itemNode(b)); });

    var hints = [];
    if (s.legacy_profile === '1') hints.push('hintLegacyProfile');
    if (s.legacy_initd === '1') hints.push('hintLegacyInit');
    if (s.legacy_opkg_conf === '1') hints.push('hintLegacyOpkgConf');
    if (hints.length) {
      var list = el('div');
      list.style.marginTop = '22px';
      hints.forEach(function (key) { list.appendChild(el('p', 'hint', t(key))); });
      main.appendChild(list);
    }

    var shell = current.filter(function (b) { return b.section === 'shell'; });
    if (shell.length) {
      var sec = section(t('sectionShell'));
      shell.forEach(function (b) { sec.appendChild(itemNode(b)); });
      sec.appendChild(el('p', 'foot', t('nextLogin')));
    }

    var removing = current.filter(function (b) { return b.section === 'remove'; });
    if (removing.length) {
      var rsec = section(t('sectionRemove'));
      removing.forEach(function (b) {
        var row = el('div', 'action');
        row.appendChild(itemNode(b));
        row.appendChild(el('p', 'desc', b.sub));
        rsec.appendChild(row);
      });
      rsec.appendChild(el('p', 'foot', t('removeNote')));
    }
  }

  function linkNode(l) {
    var node = el('div', 'row link' + (st.focus === l.id ? ' focus' : ''));
    var text = el('div', 'text');
    var label = el('div', 'label', l.label);
    label.appendChild(el('span', 'what', ' · ' + l.sub));
    text.appendChild(label);
    text.appendChild(el('div', 'url', l.url));
    node.appendChild(text);
    node.appendChild(el('span', 'open', t('open')));
    node.addEventListener('mouseenter', function () { if (st.focus !== l.id) focusTo(l.id); });
    node.addEventListener('click', function () { st.focus = l.id; st.moved = true; openUrl(l.url); });
    return node;
  }

  function stat(box, label, value, sub) {
    var tile = el('div', 'stat');
    tile.appendChild(el('div', 'label', label));
    tile.appendChild(el('div', 'value', value));
    if (sub) tile.appendChild(el('div', 'sub', sub));
    box.appendChild(tile);
  }

  var pkShown = null;

  function renderPackages() {
    var about = $('pkabout');
    about.innerHTML = '';
    var sec = el('section', 'section');
    var h = el('h2', '', t('entware'));
    h.appendChild(el('span', 'chip', t('pkChip')));
    sec.appendChild(h);
    sec.appendChild(el('p', 'lead', t('pkAbout')));
    sec.appendChild(el('p', 'desc', t('pkMerged')));
    sec.appendChild(el('p', 'desc', t('pkHow')));
    about.appendChild(sec);
    var lsec = el('section', 'section');
    lsec.appendChild(el('h2', '', t('pkLinks')));
    links().forEach(function (l) { lsec.appendChild(linkNode(l)); });
    about.appendChild(lsec);

    var head = $('pkhead');
    head.innerHTML = '';
    head.appendChild(el('h2', '', t('pkOnTv')));
    var pk = st.pk;
    var list = $('pkglist');
    var ok = pk && pk !== 'loading' && pk.pk_state === 'ok';
    list.hidden = !ok;
    $('pklisthead').hidden = !ok;
    if (!ok) {
      var msg = !st.root ? t('descNoRoot') : !pk || pk === 'loading' ? t('pkLoading')
        : pk.pk_state === 'not_installed' ? t('pkNotInstalled') : t('pkNotMounted');
      head.appendChild(el('p', 'desc', msg));
      pkShown = null;
      return;
    }
    var tiles = el('div', 'stats');
    stat(tiles, t('pkInstalled'), pk.pk_installed || '0', t('pkByYou', { n: pk.pk_user || '0' }));
    stat(tiles, t('pkAvailable'), pk.pk_available || '?',
      pk.pk_lists_time ? t('pkListFrom', { time: pk.pk_lists_time }) : t('pkNoListShort'));
    stat(tiles, t('pkSize'), mb(pk.pk_size_kb) + ' MB', pk.pk_free_kb ? t('pkFree', { free: mb(pk.pk_free_kb) }) : '');
    head.appendChild(tiles);
    if (!pk.pk_available) head.appendChild(el('p', 'hint', t('pkNoLists')));

    $('pklisthead').textContent = t('pkInstalledList') + ' (' + pk.list.length + ')';
    list.className = st.focus === 'pkglist' ? 'focus' : '';
    var key = JSON.stringify(pk.list);
    if (pkShown !== key) {
      list.innerHTML = '';
      pk.list.forEach(function (p) {
        var item = el('div', 'pkg');
        var top = el('div', 'top');
        top.appendChild(el('span', 'name', p.name));
        top.appendChild(el('span', 'ver', p.version));
        if (p.user) top.appendChild(el('span', 'chip ok', t('pkYou')));
        item.appendChild(top);
        if (p.desc) item.appendChild(el('div', 'sub', p.desc));
        list.appendChild(item);
      });
      pkShown = key;
    }
  }

  /* The journal's lines: "HH:MM:SS text". Headers (==), errors and warnings stand out; the output
     of the programs it ran (indented) is dimmed. */
  function logLines(text) {
    var frag = document.createDocumentFragment();
    text.replace(/\n$/, '').split('\n').forEach(function (line) {
      var m = /^(\d\d:\d\d:\d\d) (.*)$/.exec(line);
      var body = m ? m[2] : line;
      var cls = /^== /.test(body) ? 'h' : /^error: /.test(body) ? 'e' : /^warning: /.test(body) ? 'w'
        : /^ {3}/.test(body) ? 'o' : '';
      var row = el('div', 'l' + (cls ? ' ' + cls : ''));
      if (m) row.appendChild(el('span', 't', m[1] + ' '));
      row.appendChild(document.createTextNode(body));
      frag.appendChild(row);
    });
    return frag;
  }

  var logShown = null;

  function renderLog() {
    var pre = $('log');
    var text = st.log || '';
    pre.className = (st.log ? '' : 'empty') + (st.focus === 'log' ? ' focus' : '');
    if (logShown !== text) {
      var stick = pre.scrollHeight - pre.scrollTop - pre.clientHeight < 40;
      pre.innerHTML = '';
      if (text) pre.appendChild(logLines(text));
      else pre.textContent = t('noLog');
      logShown = text;
      if (stick) pre.scrollTop = pre.scrollHeight;
    }
    if (st.logToEnd) {
      pre.scrollTop = pre.scrollHeight;
      st.logToEnd = false;
    }
  }

  function renderFooter() {
    var btn = $('refresh');
    btn.innerHTML = '';
    if (st.refreshing) btn.appendChild(el('span', 'spin'));
    btn.appendChild(document.createTextNode(t(st.refreshing ? 'refreshing' : 'refresh')));
    btn.disabled = st.refreshing;
    btn.className = 'btn secondary' + (st.focus === 'refresh' ? ' focus' : '');
    var two = function (n) { return (n < 10 ? '0' : '') + n; };
    var u = st.updated;
    $('updated').textContent = st.busy ? t('working') : st.refreshing ? '' :
      u ? t('updated', { time: two(u.getHours()) + ':' + two(u.getMinutes()) + ':' + two(u.getSeconds()) }) : '';
  }

  function render() {
    var s = st.status;
    $('version').textContent = s.version ? 'v' + s.version : '';

    current = items();
    rows = ['tabs'];
    if (st.tab === 'overview') {
      current.forEach(function (b) { if (!b.disabled) rows.push(b.id); });
    } else if (st.tab === 'packages') {
      links().forEach(function (l) { rows.push(l.id); });
      if (st.pk && st.pk.pk_state === 'ok' && st.pk.list.length) rows.push('pkglist');
    } else {
      rows.push('log');
    }
    rows.push('refresh');
    if (rows.indexOf(st.focus) === -1 || !st.moved) {
      st.focus = rows.length > 2 ? rows[1] : 'refresh';
    }

    renderTabs();
    renderFacts();
    renderKeys();

    var onLog = st.tab === 'log';
    var onPk = st.tab === 'packages';
    $('overview').hidden = onLog || onPk;
    $('packages').hidden = !onPk;
    $('logpane').hidden = !onLog;
    $('content').className = onLog || onPk ? 'fixed-tab' : '';
    if (onLog) renderLog();
    else if (onPk) renderPackages();
    else renderOverview();
    renderFooter();

    if (st.tab !== 'log') {
      var f = document.querySelector(st.tab === 'overview' ? '#overview .focus' : '#pkabout .focus');
      if (f && f.scrollIntoView) f.scrollIntoView({ block: 'nearest' });
    }
  }

  /* ----------------------------------------------------------------- toast -- */

  var toastTimer = null;
  function toast(text, error) {
    var node = $('toast');
    node.textContent = text;
    node.className = error ? 'error' : '';
    node.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { node.hidden = true; }, 4000);
  }

  /* ------------------------------------------------------------------ keys -- */

  function move(step) {
    var i = rows.indexOf(st.focus);
    var next = rows[Math.max(0, Math.min(rows.length - 1, i + step))];
    if (next !== st.focus) focusTo(next);
  }

  /* Up/Down on a scrolling row (the log, the package list) scroll it; at its top or end they move
     the focus on. */
  function scrollKey(step) {
    var box = $(SCROLLERS[st.focus]);
    var atTop = box.scrollTop <= 0;
    var atEnd = box.scrollTop + box.clientHeight >= box.scrollHeight - 2;
    if ((step < 0 && atTop) || (step > 0 && atEnd)) { move(step); return; }
    box.scrollTop += step * LOG_STEP;
  }

  function pageKey(step) {
    var id = SCROLLERS[st.focus] || (st.tab === 'log' ? 'log' : st.tab === 'packages' ? 'pkglist' : null);
    if (!id) return;
    var box = $(id);
    box.scrollTop += step * Math.round(box.clientHeight * 0.9);
  }

  function ok() {
    if (st.focus === 'refresh') { pressRefresh(); return; }
    if (st.focus === 'tabs') { stepTab(st.tab === 'log' ? -2 : 1); return; }
    if (st.tab === 'packages') {
      links().forEach(function (l) { if (l.id === st.focus) openUrl(l.url); });
      return;
    }
    for (var i = 0; i < current.length; i++) {
      if (current[i].id === st.focus) { press(current[i]); return; }
    }
  }

  function back() {
    if (st.confirm) { st.confirm = null; render(); return; }
    if (st.tab !== 'overview') { setTab('overview'); return; }
    window.close();
  }

  document.addEventListener('keydown', function (e) {
    switch (e.keyCode) {
      case 38: if (SCROLLERS[st.focus]) scrollKey(-1); else move(-1); break;   // up
      case 40: if (SCROLLERS[st.focus]) scrollKey(1); else move(1); break;     // down
      case 37: stepTab(-1); break;                                             // left
      case 39: stepTab(1); break;                                              // right
      case 33: pageKey(-1); break;                                             // channel up / page up
      case 34: pageKey(1); break;                                              // channel down / page down
      case 13: ok(); break;                                                // OK
      case 461: case 27: case 8: back(); break;                            // Back, Esc, Backspace
      default: return;
    }
    e.preventDefault();
  });

  $('refresh').addEventListener('click', function () { st.focus = 'refresh'; st.moved = true; pressRefresh(); });
  $('refresh').addEventListener('mouseenter', function () { if (st.focus !== 'refresh') focusTo('refresh'); });
  $('log').addEventListener('mouseenter', function () { if (st.focus !== 'log') focusTo('log'); });
  $('pkglist').addEventListener('mouseenter', function () { if (st.focus !== 'pkglist') focusTo('pkglist'); });

  render();
  refresh();
})();
