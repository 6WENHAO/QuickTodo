import AppKit

final class ServerGuide: NSObject {
    private static var active: ServerGuide?
    private var window: NSPanel?

    static let script = #"""
#!/usr/bin/env python3
"""QuickTodo 同步服务（仅用 Python 标准库，按用户名分区）。
启动：python3 sync_server.py --port 8787
客户端「设置 → 同步」填同一个服务端地址与相同的用户名即可同步。
数据按用户名分别保存在 data/ 目录（每个用户名一个 JSON 文件），可用 --data 指定目录。
"""
import argparse, hashlib, html, json, os, re, secrets, threading, time, urllib.parse
from http.server import HTTPServer, BaseHTTPRequestHandler
try:
    from http.server import ThreadingHTTPServer
except ImportError:
    from socketserver import ThreadingMixIn
    class ThreadingHTTPServer(ThreadingMixIn, HTTPServer):
        daemon_threads = True
from pathlib import Path

PAGE = r'''
<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>QuickTodo · 在线备忘录</title>
<style>
:root { color-scheme: light; --bg:#f2f7f6; --card:#fff; --ink:#112529; --muted:#5d7074; --line:#dce8e4; --tint:#007469; }
* { box-sizing: border-box; }
body { margin:0; background:var(--bg); color:var(--ink); font:16px/1.55 -apple-system, BlinkMacSystemFont, "PingFang SC", "Microsoft YaHei", sans-serif; }
button,input,select { font:inherit; }
button { cursor:pointer; }
header { max-width:920px; margin:0 auto; padding:22px 20px 12px; display:flex; align-items:center; justify-content:space-between; gap:12px; }
.brand { font-weight:800; font-size:22px; display:flex; align-items:center; gap:10px; }
.logo { width:32px; height:32px; border-radius:50%; background:var(--tint); color:#fff; display:grid; place-items:center; font-size:18px; }
.who { color:var(--muted); font-size:14px; display:flex; align-items:center; gap:8px; }
.link { background:none; border:0; color:var(--tint); font-weight:600; padding:4px 6px; }
main { max-width:920px; margin:0 auto; padding:0 20px 60px; }
.login { max-width:470px; margin:55px auto; background:var(--card); border:1px solid var(--line); border-radius:20px; padding:32px; box-shadow:0 12px 40px rgba(20,60,55,.06); }
.login h1 { margin:0 0 6px; font-size:26px; }
.login p { color:var(--muted); margin:0 0 22px; }
.login form { display:flex; gap:10px; }
.login input { flex:1; min-width:0; border:1px solid #b9cfca; border-radius:10px; padding:10px 12px; background:#fff; color:var(--ink); }
.login button { border:0; border-radius:10px; background:var(--tint); color:#fff; font-weight:700; padding:10px 18px; }
.hint { margin-top:16px !important; font-size:13px; }
.error { color:#b3261e !important; min-height:22px; margin:10px 0 0 !important; }
.addform { display:flex; flex-wrap:wrap; gap:8px; background:#fff; border:1px solid var(--line); padding:12px; border-radius:14px; margin:6px 0 16px; }
.addform input[type=text] { flex:1 1 300px; min-width:200px; border:1px solid #b9cfca; border-radius:9px; padding:8px 10px; }
.addform select,.addform input[type=date] { border:1px solid #b9cfca; border-radius:9px; padding:7px 8px; background:#fff; color:var(--ink); }
.addform button { border:0; border-radius:9px; background:var(--tint); color:#fff; font-weight:700; padding:8px 15px; }
.toolbar { display:flex; align-items:center; flex-wrap:wrap; gap:8px; margin:15px 0 10px; }
.summary { color:var(--muted); font-size:14px; margin-right:auto; }
select.sort { border:1px solid #b9cfca; background:#fff; border-radius:8px; padding:5px 8px; color:var(--ink); font-size:13px; }
.tabs { display:flex; gap:4px; margin:0 0 14px; border-bottom:1px solid var(--line); flex-wrap:wrap; }
.tabs button { border:0; background:transparent; padding:9px 13px; color:var(--muted); font-weight:600; border-bottom:3px solid transparent; }
.tabs button[aria-selected="true"] { color:var(--tint); border-color:var(--tint); }
.btn { border:1px solid #b9cfca; background:#fff; border-radius:8px; color:var(--tint); padding:5px 10px; font-size:13px; }
.btn.plain { border:0; padding:2px 6px; background:transparent; }
.btn.warn { color:#a64612; }
.updated { color:var(--muted); font-size:12px; }
.list { display:flex; flex-direction:column; gap:10px; }
.task { display:flex; gap:12px; align-items:flex-start; background:var(--card); border:1px solid var(--line); border-radius:14px; padding:14px 16px; }
.task.archived { background:rgba(255,255,255,.50); }
.tick { flex:0 0 24px; width:24px; height:24px; border-radius:50%; border:2px solid #a6c0ba; background:#fff; color:#fff; margin-top:2px; font-size:14px; padding:0; line-height:20px; }
.task.done .tick { background:var(--tint); border-color:var(--tint); }
.body { min-width:0; flex:1; }
.title { font-size:17px; font-weight:650; overflow-wrap:anywhere; margin:0; }
.task.done .title { color:var(--muted); text-decoration:line-through; }
.meta { display:flex; flex-wrap:wrap; align-items:center; gap:8px; margin-top:7px; font-size:13px; color:var(--muted); }
.chip { display:inline-block; border-radius:6px; padding:1px 7px; font-size:12px; font-weight:600; }
.chip.high { background:#ffe3df; color:#9d2414; }
.chip.mid { background:#ffecd9; color:#9a5109; }
.chip.low { background:#e5efff; color:#20508c; }
.overdue { color:#c4261d; font-weight:600; }
.tag { color:var(--tint); }
.actions { display:flex; gap:2px; align-items:center; flex-wrap:wrap; justify-content:flex-end; }
.progress { margin-top:10px; }
.pbar { height:5px; border-radius:99px; background:#e0ece8; overflow:hidden; max-width:360px; }
.pbar i { display:block; height:100%; background:var(--tint); border-radius:99px; }
.ptext { font-size:12px; color:var(--muted); margin-top:4px; }
details { margin-top:8px; }
summary { cursor:pointer; color:var(--tint); font-size:13px; font-weight:600; }
.steps { margin:7px 0 0; padding:0; list-style:none; }
.steps li { display:flex; gap:6px; align-items:center; font-size:13px; color:var(--muted); margin:4px 0; }
.steps li.done .steplabel { text-decoration:line-through; }
.steps input[type=checkbox] { accent-color: var(--tint); }
.stepdel { border:0;background:transparent;color:#a44;font-size:16px;padding:0 4px; }
.stepform { display:flex; gap:6px; margin-top:7px; }
.stepform input { flex:1; min-width:0; border:1px solid #b9cfca; border-radius:8px; padding:5px 8px; font-size:13px; }
.stepform button { border:0; border-radius:8px; background:var(--tint); color:#fff; padding:5px 10px; font-size:13px; }
.editform { display:flex; flex-wrap:wrap; gap:7px; }
.editform input[type=text] { flex:1 1 260px; border:1px solid #b9cfca; border-radius:8px; padding:6px 8px; }
.editform select,.editform input[type=date] { border:1px solid #b9cfca; border-radius:8px; padding:5px 7px; background:#fff; }
.empty { text-align:center; color:var(--muted); padding:50px 10px; font-size:15px; }
[hidden] { display:none !important; }
@media(max-width:620px){ header{padding-top:14px}.login{margin-top:25px;padding:24px}.login form{flex-direction:column}.task{padding:12px 13px}.actions{flex-direction:column;align-items:flex-end} }
</style>
</head>
<body>
<header>
  <div class="brand"><span class="logo">✓</span><span>QuickTodo</span></div>
  <div class="who"><span id="whoLabel" hidden></span><button id="switchUser" class="link" hidden>切换用户</button></div>
</header>
<main>
  <section id="loginView" class="login">
    <h1>在线备忘录</h1>
    <p>输入在 QuickTodo「设置 → 同步」里使用的用户名，查看和更新已同步的待办。</p>
    <form id="loginForm">
      <input id="username" type="text" placeholder="输入用户名" autocomplete="username" maxlength="80" autofocus>
      <button type="submit">进入</button>
    </form>
    <p id="loginError" class="error" role="alert"></p>
    <p class="hint">用户名相同的数据显示在一起。这里的修改会同步回桌面版 QuickTodo。</p>
  </section>
  <section id="tasksView" hidden>
    <form id="addForm" class="addform">
      <input id="newTitle" type="text" placeholder="添加备忘：标题；可写 #标签" maxlength="500" required>
      <select id="newImportance" aria-label="重要程度"><option value="0">高</option><option value="1" selected>中</option><option value="2">低</option></select>
      <input id="newDeadline" type="date" aria-label="截止日期">
      <button type="submit">添加</button>
    </form>
    <div class="toolbar">
      <div id="summary" class="summary"></div>
      <select id="sortBy" class="sort" aria-label="排序"><option value="deadline">按截止时间</option><option value="importance">按重要程度</option><option value="created">按创建时间</option><option value="completed">按完成时间</option></select>
      <button id="archiveDone" class="btn warn" type="button">归档已完成</button>
      <button id="refresh" class="btn" type="button">刷新</button>
      <span id="updated" class="updated"></span>
    </div>
    <div class="tabs" role="tablist">
      <button role="tab" data-filter="pending" aria-selected="true">未完成</button>
      <button role="tab" data-filter="done" aria-selected="false">已完成</button>
      <button role="tab" data-filter="archived" aria-selected="false">已归档</button>
      <button role="tab" data-filter="all" aria-selected="false">全部</button>
    </div>
    <p id="editError" class="error" role="alert"></p>
    <div id="list" class="list"></div>
    <div id="empty" class="empty" hidden>这里还没有符合条件的备忘。</div>
  </section>
</main>
<script>
(function () {
  var APPLE = 978307200;
  var currentUser = '';
  var tasks = [];
  var filter = 'pending';
  var sortBy = 'deadline';
  var editingId = null;
  var openSteps = {};
  var busy = false;
  var refreshTimer = null;
  var $ = function (id) { return document.getElementById(id); };

  function fromDate(v) {
    if (v === null || v === undefined) return null;
    var d = new Date((Number(v) + APPLE) * 1000);
    return isNaN(d.getTime()) ? null : d;
  }
  function toApple(d) { return Math.floor(d.getTime() / 1000) - APPLE; }
  function nowApple() { return Date.now() / 1000 - APPLE; }
  function startOfDay(d) { var x = new Date(d.getTime()); x.setHours(0,0,0,0); return x; }
  function dayDiff(d) { return Math.round((startOfDay(d) - startOfDay(new Date())) / 86400000); }
  function pad(n) { return n < 10 ? '0' + n : '' + n; }
  function deadlineLabel(d) {
    var n = dayDiff(d);
    if (n === 0) return '今天截止';
    if (n === 1) return '明天截止';
    if (n === -1) return '昨天截止';
    if (n < 0) return '已逾期 ' + Math.abs(n) + ' 天';
    if (n < 7) return n + ' 天后截止';
    return (d.getMonth()+1) + '月' + d.getDate() + '日截止';
  }
  function elapsedLabel(d) {
    var n = dayDiff(d);
    if (n === 0) return '今天';
    if (n === -1) return '昨天';
    return (d.getMonth()+1) + '月' + d.getDate() + '日';
  }
  function dateInputValue(v) {
    var d = fromDate(v); if (!d) return '';
    return d.getFullYear() + '-' + pad(d.getMonth()+1) + '-' + pad(d.getDate());
  }
  function appleFromDateInput(v) {
    if (!v) return null;
    var p = v.split('-').map(Number);
    if (p.length !== 3) return null;
    return toApple(new Date(p[0], p[1]-1, p[2]));
  }
  function parseHashtags(raw) {
    var words = [], tags = [];
    raw.split(/\s+/).forEach(function(token) {
      if (!token) return;
      var parts = token.split('#');
      if (parts.length > 1) {
        if (parts[0]) words.push(parts[0]);
        parts.slice(1).forEach(function(p) {
          p = p.replace(/[,，。.;；!！?？]+$/g, '');
          if (p && tags.indexOf(p) < 0) tags.push(p);
        });
      } else { words.push(token); }
    });
    return {title: words.join(' '), tags: tags};
  }
  function titleWithTags(t) {
    return (Array.isArray(t.tags) && t.tags.length ? t.tags.map(function(x){return '#'+x;}).join(' ') + ' ' : '') + (t.title || '');
  }
  function el(tag, cls, text) {
    var n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text !== undefined) n.textContent = text;
    return n;
  }
  function uid() {
    if (window.crypto && crypto.randomUUID) return crypto.randomUUID();
    var b = []; for (var i=0;i<16;i++) b.push(Math.floor(Math.random()*256));
    b[6] = (b[6] & 15) | 64; b[8] = (b[8] & 63) | 128;
    return b.map(function(x){return ('0'+x.toString(16)).slice(-2);}).join('').replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5');
  }
  function setMessage(msg) { $('editError').textContent = msg || ''; }

  function applySort(arr) {
    return arr.sort(function(a, b) {
      if (!!a.archived !== !!b.archived) return a.archived ? 1 : -1;
      if (!!a.done !== !!b.done) return a.done ? 1 : -1;
      if (sortBy === 'importance') {
        if (a.importance !== b.importance) return a.importance - b.importance;
      }
      if (sortBy === 'created') return (Number(b.createdAt)||0) - (Number(a.createdAt)||0);
      if (sortBy === 'completed') return (Number(b.completedAt)||0) - (Number(a.completedAt)||0);
      var ad = fromDate(a.deadline), bd = fromDate(b.deadline);
      if (ad && bd) return ad - bd;
      if (ad) return -1;
      if (bd) return 1;
      return (Number(b.createdAt)||0) - (Number(a.createdAt)||0);
    });
  }
  function render() {
    var list = $('list'); list.textContent = '';
    var pending = tasks.filter(function(t) { return !t.done && !t.archived; }).length;
    var done = tasks.filter(function(t) { return t.done && !t.archived; }).length;
    var archived = tasks.filter(function(t) { return t.archived; }).length;
    $('summary').textContent = '共 ' + tasks.length + ' 条 · 未完成 ' + pending + ' · 已完成 ' + done + ' · 已归档 ' + archived;
    var labels = {pending:'未完成',done:'已完成',archived:'已归档',all:'全部'};
    Array.prototype.forEach.call(document.querySelectorAll('[data-filter]'), function(b) {
      var k = b.getAttribute('data-filter');
      b.textContent = labels[k] + (k === 'pending' ? ' ' + pending : k === 'done' ? ' ' + done : k === 'archived' ? ' ' + archived : ' ' + tasks.length);
    });
    var shown = tasks.filter(function(t) {
      if (filter === 'archived') return !!t.archived;
      if (filter === 'done') return !!t.done && !t.archived;
      if (filter === 'pending') return !t.done && !t.archived;
      return true;
    });
    applySort(shown);
    $('empty').hidden = shown.length > 0;
    shown.forEach(function(t) { list.appendChild(taskElement(t)); });
  }

  function taskElement(t) {
    var card = el('article', 'task' + (t.done ? ' done' : '') + (t.archived ? ' archived' : ''));
    var tick = el('button', 'tick', t.done ? '✓' : '○');
    tick.type = 'button'; tick.title = t.done ? '标记为未完成' : '标记为已完成';
    tick.setAttribute('aria-label', tick.title);
    tick.addEventListener('click', function() { toggleDone(t.id); });
    var body = el('div', 'body');
    if (editingId === t.id) { body.appendChild(editForm(t)); card.appendChild(tick); card.appendChild(body); return card; }

    var top = el('div', 'topline');
    top.style.display = 'flex'; top.style.gap = '8px'; top.style.alignItems = 'flex-start';
    var title = el('h2', 'title', t.title || '（无标题）'); title.style.flex = '1';
    top.appendChild(title);
    var actions = el('div', 'actions');
    var edit = el('button', 'btn plain', '编辑'); edit.type='button'; edit.addEventListener('click', function(){ editingId = t.id; setMessage(''); render(); });
    var arch = el('button', 'btn plain', t.archived ? '恢复' : '归档'); arch.type='button'; arch.addEventListener('click', function(){ toggleArchive(t.id); });
    actions.appendChild(edit); actions.appendChild(arch); top.appendChild(actions);
    body.appendChild(top);

    var meta = el('div', 'meta');
    var impLabel = ['高','中','低'][Number(t.importance)];
    if (impLabel) meta.appendChild(el('span', 'chip ' + ['high','mid','low'][Number(t.importance)], impLabel));
    var dl = fromDate(t.deadline);
    if (dl) {
      var over = !t.done && dayDiff(dl) < 0;
      meta.appendChild(el('span', over ? 'overdue' : '', deadlineLabel(dl)));
    }
    if (t.done) {
      var ct = fromDate(t.completedAt);
      if (ct) meta.appendChild(el('span', '', '完成于 ' + elapsedLabel(ct) + ' ' + pad(ct.getHours()) + ':' + pad(ct.getMinutes())));
    }
    if (t.archived) meta.appendChild(el('span', '', '已归档'));
    (Array.isArray(t.tags) ? t.tags : []).forEach(function(tag) { meta.appendChild(el('span', 'tag', '#' + tag)); });
    body.appendChild(meta);

    var steps = Array.isArray(t.progress) ? t.progress : [];
    if (steps.length || openSteps[t.id]) {
      var count = steps.filter(function(s){return s.done;}).length;
      if (steps.length) {
        var pct = Math.round(count * 100 / steps.length);
        var p = el('div', 'progress');
        var bar = el('div', 'pbar'); var fill = el('i'); fill.style.width = pct + '%'; bar.appendChild(fill); p.appendChild(bar);
        p.appendChild(el('div', 'ptext', '进度 ' + count + '/' + steps.length + ' · ' + pct + '%'));
        body.appendChild(p);
      }
    }
    var det = document.createElement('details');
    det.open = !!openSteps[t.id];
    det.addEventListener('toggle', function() { openSteps[t.id] = det.open; });
    det.appendChild(el('summary', '', steps.length ? '查看进度清单 (' + steps.filter(function(s){return s.done;}).length + '/' + steps.length + ')' : '添加进度清单'));
    var ul = el('ul', 'steps');
    steps.forEach(function(s) {
      var li = el('li', s.done ? 'done' : '');
      var cb = document.createElement('input'); cb.type = 'checkbox'; cb.checked = !!s.done;
      cb.addEventListener('change', function(){ toggleStep(t.id, s.id); });
      var lab = el('span', 'steplabel', s.title || ''); lab.style.flex = '1';
      var x = el('button', 'stepdel', '×'); x.type = 'button'; x.title = '删除进度项';
      x.addEventListener('click', function(){ deleteStep(t.id, s.id); });
      li.appendChild(cb); li.appendChild(lab); li.appendChild(x); ul.appendChild(li);
    });
    det.appendChild(ul);
    var sf = document.createElement('form'); sf.className = 'stepform';
    var si = document.createElement('input'); si.placeholder = '添加进度项，回车保存'; si.maxLength = 200;
    var sb = document.createElement('button'); sb.textContent = '添加'; sb.type = 'submit';
    sf.appendChild(si); sf.appendChild(sb);
    sf.addEventListener('submit', function(e) { e.preventDefault(); var v = si.value.trim(); if (!v) return; addStep(t.id, v); });
    det.appendChild(sf);
    body.appendChild(det);

    card.appendChild(tick); card.appendChild(body);
    return card;
  }

  function editForm(t) {
    var f = document.createElement('form'); f.className = 'editform';
    var ti = document.createElement('input'); ti.type='text'; ti.value = titleWithTags(t); ti.required = true; ti.maxLength=500; ti.placeholder='标题，可写 #标签';
    var im = document.createElement('select'); ['高','中','低'].forEach(function(lab, i) { var o=document.createElement('option'); o.value=i; o.textContent=lab; if(Number(t.importance)===i)o.selected=true; im.appendChild(o); });
    var dl = document.createElement('input'); dl.type='date'; dl.value = dateInputValue(t.deadline);
    var ok = document.createElement('button'); ok.className='btn'; ok.textContent='保存'; ok.type='submit';
    var cc = document.createElement('button'); cc.className='btn'; cc.textContent='取消'; cc.type='button'; cc.addEventListener('click', function(){ editingId=null; render(); });
    f.appendChild(ti); f.appendChild(im); f.appendChild(dl); f.appendChild(ok); f.appendChild(cc);
    f.addEventListener('submit', function(e) {
      e.preventDefault();
      var p = parseHashtags(ti.value.trim());
      if (!p.title) { ti.focus(); return; }
      commitChange(function(draft) {
        var x = draft.find(function(z){return z.id===t.id;}); if(!x) return;
        x.title=p.title; x.tags=p.tags; x.importance=Number(im.value); x.deadline=appleFromDateInput(dl.value); x.updatedAt=nowApple();
      });
      editingId=null; setMessage(''); render();
    });
    setTimeout(function(){ ti.focus(); }, 0);
    return f;
  }

  function commitChange(mutator) {
    if (busy) { setMessage('正在保存，请稍候…'); return; }
    busy = true; setMessage('正在保存…');
    var draft = JSON.parse(JSON.stringify(tasks));
    mutator(draft);
    tasks = draft; render();
    fetch('/api/sync', {method:'POST', headers:{'Content-Type':'application/json'}, body: JSON.stringify({user: currentUser, tasks: draft})})
      .then(function(r){ if(!r.ok) throw new Error('服务器返回 '+r.status); return r.json(); })
      .then(function(data){ tasks = Array.isArray(data.tasks) ? data.tasks : draft; render(); var d=new Date(); $('updated').textContent='已保存 '+pad(d.getHours())+':'+pad(d.getMinutes())+':'+pad(d.getSeconds()); setMessage(''); })
      .catch(function(err){ setMessage('保存失败：' + (err && err.message ? err.message : '无法连接服务器')); })
      .finally(function(){ busy=false; });
  }
  function findTask(id) { return tasks.find(function(t){return t.id===id;}); }
  function toggleDone(id) {
    commitChange(function(draft){ var t=draft.find(function(x){return x.id===id;}); if(!t)return; t.done=!t.done; t.completedAt=t.done?nowApple():null; t.updatedAt=nowApple(); });
  }
  function toggleArchive(id) {
    commitChange(function(draft){ var t=draft.find(function(x){return x.id===id;}); if(!t)return; t.archived=!t.archived; t.archivedAt=t.archived?nowApple():null; t.updatedAt=nowApple(); });
  }
  function toggleStep(tid, sid) {
    commitChange(function(draft){ var t=draft.find(function(x){return x.id===tid;}); if(!t)return; var s=(t.progress||[]).find(function(y){return y.id===sid;}); if(!s)return; s.done=!s.done; t.updatedAt=nowApple(); });
  }
  function deleteStep(tid, sid) {
    commitChange(function(draft){ var t=draft.find(function(x){return x.id===tid;}); if(!t)return; t.progress=(t.progress||[]).filter(function(y){return y.id!==sid;}); t.updatedAt=nowApple(); });
  }
  function addStep(tid, text) {
    openSteps[tid]=true;
    commitChange(function(draft){ var t=draft.find(function(x){return x.id===tid;}); if(!t)return; if(!Array.isArray(t.progress))t.progress=[]; t.progress.push({id:uid(),title:text,done:false}); t.updatedAt=nowApple(); });
  }
  function archiveDone() {
    commitChange(function(draft){ var now=nowApple(); draft.forEach(function(t){ if(t.done&&!t.archived){ t.archived=true; t.archivedAt=now; t.updatedAt=now; } }); });
  }

  function setLoginError(msg) { $('loginError').textContent = msg || ''; }
  function showLogin() {
    $('loginView').hidden = false; $('tasksView').hidden = true;
    $('whoLabel').hidden = true; $('switchUser').hidden = true;
    if (refreshTimer) { clearInterval(refreshTimer); refreshTimer = null; }
    $('username').focus();
  }
  function showTasks(user) {
    $('loginView').hidden = true; $('tasksView').hidden = false;
    $('whoLabel').hidden = false; $('switchUser').hidden = false;
    $('whoLabel').textContent = '当前用户：' + user;
    if (refreshTimer) clearInterval(refreshTimer);
    refreshTimer = setInterval(function() { if(!busy && editingId===null) load(user, true); }, 20000);
  }
  function load(user, silent) {
    if (busy) return;
    busy = true;
    if (!silent) $('updated').textContent = '加载中…';
    fetch('/api/tasks?user=' + encodeURIComponent(user), {cache:'no-store'})
      .then(function(r) { if (!r.ok) throw new Error('服务器返回 ' + r.status); return r.json(); })
      .then(function(data) {
        tasks = Array.isArray(data.tasks) ? data.tasks : [];
        currentUser = user;
        localStorage.setItem('quicktodo.username', user);
        setLoginError('');
        showTasks(user); render();
        var d=new Date(); $('updated').textContent='已更新 '+pad(d.getHours())+':'+pad(d.getMinutes())+':'+pad(d.getSeconds());
      })
      .catch(function(err) { setLoginError('加载失败：' + (err && err.message ? err.message : '无法连接服务器')); if(!silent) showLogin(); })
      .finally(function() { busy = false; });
  }

  $('loginForm').addEventListener('submit', function(e) {
    e.preventDefault(); var name=$('username').value.trim(); if(!name){setLoginError('请输入用户名');return;} load(name,false);
  });
  $('switchUser').addEventListener('click', function() {
    localStorage.removeItem('quicktodo.username'); tasks=[]; currentUser=''; editingId=null; openSteps={}; history.replaceState(null,'',location.pathname); showLogin();
  });
  $('refresh').addEventListener('click', function(){ if(currentUser) load(currentUser,true); });
  $('archiveDone').addEventListener('click', archiveDone);
  $('sortBy').addEventListener('change', function(){ sortBy=$('sortBy').value; render(); });
  $('addForm').addEventListener('submit', function(e) {
    e.preventDefault();
    var raw=$('newTitle').value.trim(); var p=parseHashtags(raw);
    if(!p.title){ $('newTitle').focus(); return; }
    var now=nowApple();
    var task={id:uid(),title:p.title,deadline:appleFromDateInput($('newDeadline').value),importance:Number($('newImportance').value),done:false,createdAt:now,tags:p.tags,completedAt:null,progress:[],archived:false,archivedAt:null,updatedAt:now};
    commitChange(function(draft){ draft.push(task); });
    $('newTitle').value=''; $('newDeadline').value='';
  });
  Array.prototype.forEach.call(document.querySelectorAll('[data-filter]'), function(btn) {
    btn.addEventListener('click', function(){ filter=btn.getAttribute('data-filter'); Array.prototype.forEach.call(document.querySelectorAll('[data-filter]'), function(b){ b.setAttribute('aria-selected', b===btn?'true':'false'); }); render(); });
  });
  var q = new URLSearchParams(location.search).get('user') || localStorage.getItem('quicktodo.username') || '';
  if (q) { $('username').value=q; load(q,false); }
})();
</script>
</body>
</html>
'''


def web_root():
    here = Path(__file__).resolve().parent
    for d in (here / "web", here.parent / "apps" / "web"):
        if d.is_dir(): return d
    return None


def web_file(name):
    root = web_root()
    if root is None: return None
    try:
        root = root.resolve()
        p = (root / name).resolve()
        p.relative_to(root)
        return p if p.is_file() else None
    except Exception:
        return None


def page_bytes():
    """网页版 /app：优先读取 apps/web/app.html；单文件部署时回退到内嵌 PAGE。"""
    p = web_file("app.html")
    if p:
        try: return p.read_bytes()
        except OSError: pass
    return PAGE.encode("utf-8")


def home_page_bytes():
    """产品首页 /：读取 apps/web/index.html；缺失时回退到在线网页版。"""
    p = web_file("index.html")
    if p:
        try: return p.read_bytes()
        except OSError: pass
    return page_bytes()

class State:
    def __init__(self, path):
        self.dir = Path(path)
        self.lock = threading.Lock()
        self.users = {}
        try:
            self.dir.mkdir(parents=True, exist_ok=True)
        except OSError as e:
            print("无法创建数据目录：", e)
        if self.dir.is_dir():
            for p in sorted(self.dir.glob("*.json")):
                try:
                    obj = json.loads(p.read_text(encoding="utf-8"))
                    if not isinstance(obj, dict) or not isinstance(obj.get("tasks"), list): continue
                    user = str(obj.get("user") or urllib.parse.unquote(p.stem))
                    self.users[user] = {"revision": int(obj.get("revision", 0)), "tasks": obj["tasks"], "tagRules": obj.get("tagRules", []) if isinstance(obj.get("tagRules"), list) else [], "tagRulesUpdatedAt": float(obj.get("tagRulesUpdatedAt", 0) or 0), "inbox": obj.get("inbox", []) if isinstance(obj.get("inbox"), list) else []}
                except Exception as e:
                    print("跳过无法读取的用户数据文件", p, e)
        legacy = self.dir.parent / "sync-server.json"
        if legacy.exists():
            self._migrate_legacy(legacy)

    def _user_path(self, user):
        quoted = urllib.parse.quote(user, safe="")
        if len(quoted) > 120: quoted = hashlib.sha256(user.encode("utf-8")).hexdigest()
        return self.dir / (quoted + ".json")

    def save_user(self, user):
        self.dir.mkdir(parents=True, exist_ok=True)
        slot = self.users.get(user, {"tasks": [], "revision": 0})
        p = self._user_path(user)
        tmp = p.with_name(p.name + ".tmp")
        payload = {"user": user, "revision": int(slot.get("revision", 0)), "tasks": slot.get("tasks", []), "tagRules": slot.get("tagRules", []), "tagRulesUpdatedAt": float(slot.get("tagRulesUpdatedAt", 0) or 0), "inbox": slot.get("inbox", []) if isinstance(slot.get("inbox"), list) else []}
        tmp.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
        os.replace(tmp, p)
        try: os.chmod(p, 0o600)
        except OSError: pass

    def _migrate_legacy(self, legacy):
        try:
            obj = json.loads(legacy.read_text(encoding="utf-8"))
            if isinstance(obj, dict) and isinstance(obj.get("users"), dict):
                old_users = obj["users"]
            elif isinstance(obj, dict) and isinstance(obj.get("tasks"), list):
                old_users = {"default": {"revision": int(obj.get("revision", 0)), "tasks": obj["tasks"]}}
            else:
                old_users = {}
            migrated = 0
            for user, slot in old_users.items():
                if not isinstance(slot, dict) or user in self.users: continue
                self.users[str(user)] = {"revision": int(slot.get("revision", 0)), "tasks": slot.get("tasks", []), "tagRules": slot.get("tagRules", []) if isinstance(slot.get("tagRules"), list) else [], "tagRulesUpdatedAt": float(slot.get("tagRulesUpdatedAt", 0) or 0), "inbox": slot.get("inbox", []) if isinstance(slot.get("inbox"), list) else []}
                self.save_user(str(user))
                migrated += 1
            dest = legacy.with_name("sync-server.json.migrated")
            if dest.exists(): dest = legacy.with_name("sync-server.json.migrated." + str(int(time.time())))
            legacy.rename(dest)
            print("legacy sync-server.json migrated: %d users -> %s (backup %s)" % (migrated, self.dir, dest.name), flush=True)
        except Exception as e:
            print("迁移旧 sync-server.json 失败（原文件保留）：", e, flush=True)

    def get(self, user):
        with self.lock:
            slot = self.users.get(user) or {}
            return list(slot.get("tasks", [])), int(slot.get("revision", 0))

    def merge(self, user, incoming):
        with self.lock:
            is_new = user not in self.users
            slot = self.users.setdefault(user, {"tasks": [], "revision": 0, "tagRules": [], "tagRulesUpdatedAt": 0.0})
            by_id = {str(t.get("id", "")): t for t in slot.get("tasks", []) if isinstance(t, dict)}
            changed = False
            for t in incoming:
                if not isinstance(t, dict) or not t.get("id"): continue
                k = str(t["id"]); old = by_id.get(k)
                if old is None or float(t.get("updatedAt", 0) or 0) >= float(old.get("updatedAt", 0) or 0):
                    if old != t: changed = True
                    by_id[k] = t
            slot["tasks"] = list(by_id.values())
            if changed:
                slot["revision"] = int(slot.get("revision", 0)) + 1
            if changed or is_new: self.save_user(user)
            return list(slot["tasks"]), int(slot.get("revision", 0))

    def get_tag_rules(self, user):
        with self.lock:
            slot = self.users.get(user) or {}
            return list(slot.get("tagRules", [])), float(slot.get("tagRulesUpdatedAt", 0) or 0)

    def set_tag_rules(self, user, rules, updated_at):
        with self.lock:
            slot = self.users.setdefault(user, {"tasks": [], "revision": 0, "tagRules": [], "tagRulesUpdatedAt": 0.0})
            current = float(slot.get("tagRulesUpdatedAt", 0) or 0)
            if float(updated_at or 0) >= current:
                if slot.get("tagRules", []) != rules or "tagRules" not in slot:
                    slot["tagRules"] = rules
                    slot["tagRulesUpdatedAt"] = float(updated_at or 0)
                    self.save_user(user)
            return list(slot.get("tagRules", [])), float(slot.get("tagRulesUpdatedAt", 0) or 0)

    def get_inbox(self, user):
        with self.lock:
            slot = self.users.get(user)
            if not slot: return []
            raw = slot.get("inbox", [])
            if not isinstance(raw, list): raw = []
            now = time.time()
            inbox = [x for x in raw if isinstance(x, dict) and float(x.get("expiresAt", 0) or 0) > now]
            if len(inbox) != len(raw):
                slot["inbox"] = inbox
                self.save_user(user)
            return list(inbox)

    def add_inbox(self, user, item):
        with self.lock:
            slot = self.users.setdefault(user, {"tasks": [], "revision": 0, "tagRules": [], "tagRulesUpdatedAt": 0.0})
            inbox = slot.setdefault("inbox", [])
            if not isinstance(inbox, list): inbox = []; slot["inbox"] = inbox
            now = time.time()
            inbox[:] = [x for x in inbox if isinstance(x, dict) and float(x.get("expiresAt", 0) or 0) > now]
            for old in inbox:
                if old.get("token") == item.get("token") and old.get("from") == item.get("from"):
                    return old, False
            inbox.append(item)
            if len(inbox) > 100: del inbox[:len(inbox) - 100]
            self.save_user(user)
            return item, True

    def dismiss_inbox(self, user, item_id):
        with self.lock:
            slot = self.users.get(user)
            if not slot: return False
            inbox = slot.get("inbox", [])
            if not isinstance(inbox, list): inbox = []
            kept = [x for x in inbox if not (isinstance(x, dict) and str(x.get("id", "")) == str(item_id))]
            removed = len(kept) != len(inbox)
            if removed:
                slot["inbox"] = kept
                self.save_user(user)
            return removed


def clean_tag_rules(raw):
    """校验并清理自动标签规则。字段：id, tag, terms[], fields[]（title / progress）。"""
    if not isinstance(raw, list): return []
    out = []; seen = set()
    for r in raw[:200]:
        if not isinstance(r, dict): continue
        tag = str(r.get("tag", "")).strip().lstrip("#").strip()
        if not tag: continue
        tag = tag[:60]
        terms_raw = r.get("terms")
        if not isinstance(terms_raw, list): continue
        terms = []
        for term in terms_raw[:50]:
            t = str(term).strip()
            if t and t not in terms: terms.append(t[:100])
        if not terms: continue
        fields = r.get("fields")
        if not isinstance(fields, list): fields = ["title", "progress"]
        fields = [f for f in fields if f in ("title", "progress")]
        if not fields: continue
        key = tag.casefold()
        if key in seen: continue
        seen.add(key)
        rid = str(r.get("id") or secrets.token_hex(8))[:80]
        out.append({"id": rid, "tag": tag, "terms": terms, "fields": fields})
    return out


def update_manifest():
    """读取 admin 放在 data 同级的 update.json。"""
    if update_file is None: return None
    try:
        obj = json.loads(update_file.read_text(encoding="utf-8"))
        if isinstance(obj, dict) and isinstance(obj.get("version"), str) and isinstance(obj.get("url"), str):
            return obj
    except Exception:
        pass
    return None


class ShareStore:
    def __init__(self, path):
        self.dir = Path(path)
        self.lock = threading.Lock()
        try:
            self.dir.mkdir(parents=True, exist_ok=True)
            with self.lock: self._cleanup_locked(time.time())
        except OSError as e:
            print("无法创建分享目录：", e)

    def _cleanup_locked(self, now):
        for p in self.dir.glob("*.json"):
            try:
                obj = json.loads(p.read_text(encoding="utf-8"))
                if float(obj.get("expiresAt", 0)) <= now: p.unlink()
            except Exception:
                pass

    def create(self, snapshot, days=7, kind="task"):
        days = max(1, min(int(days), 365))
        now = time.time()
        with self.lock:
            self._cleanup_locked(now)
            token = None
            for _ in range(5):
                candidate = secrets.token_urlsafe(18)
                if not (self.dir / (candidate + ".json")).exists():
                    token = candidate; break
            if token is None: raise RuntimeError("could not allocate share token")
            p = self.dir / (token + ".json")
            tmp = p.with_name(p.name + ".tmp")
            expires_at = int(now + days * 86400)
            if kind == "tag":
                record = {"token": token, "createdAt": now, "expiresAt": expires_at, "kind": "tag",
                          "tag": snapshot.get("tag", ""), "tasks": snapshot.get("tasks", [])}
            else:
                record = {"token": token, "createdAt": now, "expiresAt": expires_at, "kind": "task", "task": snapshot}
            tmp.write_text(json.dumps(record, ensure_ascii=False), encoding="utf-8")
            os.replace(tmp, p)
            try: os.chmod(p, 0o600)
            except OSError: pass
            return token, expires_at

    def get(self, token):
        if not isinstance(token, str) or not re.fullmatch(r"[A-Za-z0-9_-]{20,64}", token): return None
        p = self.dir / (token + ".json")
        with self.lock:
            try: obj = json.loads(p.read_text(encoding="utf-8"))
            except Exception: return None
            if float(obj.get("expiresAt", 0)) <= time.time():
                try: p.unlink()
                except OSError: pass
                return None
            return obj


def _share_page(title, body):
    return ('<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">'
            '<meta name="viewport" content="width=device-width,initial-scale=1">'
            '<meta name="robots" content="noindex,nofollow">'
            '<title>' + html.escape(title) + '</title>'
            '<style>'
            ':root{color-scheme:light;--bg:#f2f7f6;--card:#fff;--ink:#112529;--muted:#5d7074;--line:#dce8e4;--tint:#007469}'
            '*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.6 -apple-system,BlinkMacSystemFont,"PingFang SC","Microsoft YaHei",sans-serif}'
            'main{max-width:620px;margin:44px auto;padding:0 18px}'
            '.card{background:var(--card);border:1px solid var(--line);border-radius:18px;padding:28px 30px;box-shadow:0 12px 30px rgba(16,51,59,.07)}'
            '.eyebrow{color:var(--tint);font-size:12px;font-weight:700;letter-spacing:.06em}'
            'h1{font-size:26px;line-height:1.35;margin:12px 0 16px;overflow-wrap:anywhere}'
            '.pill{display:inline-block;padding:3px 10px;margin:0 6px 7px 0;border:1px solid var(--line);border-radius:999px;font-size:13px;background:#f8fbfa}'
            '.pill.important{color:var(--tint);border-color:#c3e1d8;background:#eef8f4}'
            '.pill.done{color:#3e665c;background:#e8f5ef}'
            'h2{font-size:14px;margin:24px 0 8px;color:var(--muted)}'
            'ul{margin:0;padding:0;list-style:none}li{padding:7px 0;border-bottom:1px solid var(--line);font-size:15px}'
            'li.done{color:var(--muted);text-decoration:line-through}'
            '.import{display:inline-block;margin:24px 0 4px;padding:10px 18px;border-radius:10px;background:var(--tint);color:#fff;text-decoration:none;font-weight:700}'
            '.note{color:var(--muted);font-size:12px;margin-top:6px}'
            '.install-help{margin-top:16px;padding:12px 14px;border:1px dashed var(--line);border-radius:10px;background:#f8fbfa;font-size:12.5px;line-height:1.65;color:var(--muted)}'
            '.install-help b{color:var(--ink)}'
            '.install-links{margin-top:7px;display:flex;flex-wrap:wrap;gap:12px}'
            '.install-links a{color:var(--tint);font-weight:700;text-decoration:none}'
            '.install-links a:hover{text-decoration:underline}'
            '.donebox{margin-top:18px;padding:12px 14px;border-radius:10px;background:#eef8f4;color:var(--tint);font-weight:600}'
            'footer{margin-top:24px;padding-top:14px;border-top:1px solid var(--line);color:var(--muted);font-size:12px}'
            '.missing{padding:56px 28px;text-align:center}h1{font-size:22px}'
            '@media(max-width:480px){main{margin:18px auto} .card{padding:22px 20px}h1{font-size:22px}}'
            '.share-summary{color:var(--muted);font-size:13px;margin:0 0 18px}'
            '.share-task{padding:16px 0;border-bottom:1px solid var(--line)}'
            '.share-task:last-of-type{border-bottom:0}'
            '.share-task h2{font-size:17px;line-height:1.45;margin:0 0 7px;color:var(--ink);font-weight:650}'
            '.share-task .pill{font-size:12px;margin:0 5px 5px 0}'
            '.share-steps{margin-top:8px}'
            '.share-steps summary{cursor:pointer;color:var(--tint);font-size:13px;font-weight:600}'
            '.share-steps ol{margin:6px 0 0;padding:0 0 0 18px;font-size:13px;color:var(--muted)}'
            '.share-steps li{padding:3px 0;border:0;font-size:13px}'
            '.share-steps li.done{text-decoration:line-through;color:var(--muted)}'
            '</style></head><body><main><div class="card">' + body + '</div></main></body></html>')


def _share_download_help():
    """分享页的下载指引：浏览器无法可靠检测是否已安装，所以常显下载入口。"""
    info = update_manifest() or {}
    def local(value):
        return value if isinstance(value, str) and value.startswith("/download/") and not any(c in value for c in '<>"') else ""
    links = []
    dmg = local(info.get("dmg"))
    win = local(info.get("windows"))
    if dmg: links.append('<a href="' + html.escape(dmg, quote=True) + '">下载 macOS 版</a>')
    if win: links.append('<a href="' + html.escape(win, quote=True) + '">下载 Windows 版</a>')
    links.append('<a href="https://github.com/6WENHAO/QuickTodo/blob/main/apps/harmony/README.md" target="_blank" rel="noopener">鸿蒙版安装说明</a>')
    links.append('<a href="/">全部平台</a>')
    return ('<div class="install-help"><b>还没有安装 QuickTodo？</b> '
            '点击上面的按钮会打开已安装的客户端；如果没反应，请先下载对应客户端并打开一次后再回来点「导入」。'
            '<div class="install-links">' + ' · '.join(links) + '</div></div>')


def render_share_page(record):
    if isinstance(record, dict) and record.get("kind") == "tag":
        return render_tag_share_page(record)
    t = record.get("task", {}) if isinstance(record, dict) else {}
    e = lambda v: html.escape(str(v), quote=True)
    bits = ['<div class="eyebrow">QUICKTODO · 只读分享</div>']
    bits.append('<h1>' + e(t.get("title", "")) + '</h1>')
    pills = []
    if t.get("importance"): pills.append('<span class="pill important">' + e(t.get("importance")) + '优先级</span>')
    if t.get("done"): pills.append('<span class="pill done">已完成</span>')
    if t.get("deadline"): pills.append('<span class="pill">' + ('已逾期 ' if t.get("deadlineOverdue") else '截止 ') + e(t.get("deadline")) + '</span>')
    if t.get("completedAt"): pills.append('<span class="pill">完成于 ' + e(t.get("completedAt")) + '</span>')
    for tag in (t.get("tags") or []):
        pills.append('<span class="pill">#' + e(tag) + '</span>')
    if pills: bits.append('<div>' + ''.join(pills) + '</div>')
    steps = t.get("progress") or []
    if isinstance(steps, list) and steps:
        done = sum(1 for s in steps if isinstance(s, dict) and s.get("done"))
        pct = round(done * 100 / len(steps)) if steps else 0
        bits.append('<h2>进度 ' + str(done) + '/' + str(len(steps)) + ' · ' + str(pct) + '%</h2><ul>')
        for step in steps:
            if not isinstance(step, dict): continue
            cl = ' class="done"' if step.get("done") else ''
            bits.append('<li' + cl + '>' + ('✓ ' if step.get('done') else '○ ') + e(step.get('title', '')) + '</li>')
        bits.append('</ul>')
    if t.get("done") and not t.get("completedAt"):
        bits.append('<div class="donebox">已完成</div>')
    bits.append('<a id="qt-import" class="import" href="#" data-action="并导入为一条新待办。">导入到 QuickTodo</a>')
    bits.append('<div id="qt-import-note" class="note">点击后会打开当前平台的 QuickTodo 客户端（支持 macOS、Windows 与鸿蒙），并导入为一条新待办。</div>')
    bits.append(_share_download_help())
    bits.append('<script>(function(){var a=document.getElementById("qt-import");if(!a)return;var note=document.getElementById("qt-import-note");var ua=(navigator.userAgent||"")+" "+(navigator.platform||"");var plat=/HarmonyOS|OpenHarmony|ArkWeb|HMSCore/i.test(ua)?"harmony":(/Windows/i.test(ua)?"windows":(/Macintosh|Mac OS X|MacIntel/i.test(ua)?"mac":"other"));var names={mac:" macOS ",windows:" Windows ",harmony:"鸿蒙"};var suffix=a.getAttribute("data-action")||"并导入待办。";a.href="quicktodo://import?link="+encodeURIComponent(location.origin+location.pathname);if(note){note.textContent=names[plat]?("点击后会打开"+names[plat]+"版 QuickTodo，"+suffix):("点击后会打开当前平台的 QuickTodo 客户端（支持 macOS、Windows 与鸿蒙），"+suffix);}})();</script>')
    bits.append('<footer>此页面为只读快照，不能修改。分享链接到期后自动失效；不含同步用户名。</footer>')
    return _share_page("QuickTodo · 分享的待办", ''.join(bits))


def render_tag_share_page(record):
    tag = str(record.get("tag", ""))
    tasks = record.get("tasks") or []
    if not isinstance(tasks, list): tasks = []
    e = lambda v: html.escape(str(v), quote=True)
    bits = ['<div class="eyebrow">QUICKTODO · 标签分享</div>']
    bits.append('<h1>#' + e(tag) + '</h1>')
    bits.append('<p class="share-summary">只读快照 · 共 ' + str(len(tasks)) + ' 条待办</p>')
    for t in tasks:
        if not isinstance(t, dict): continue
        bits.append('<article class="share-task">')
        bits.append('<h2>' + e(t.get("title", "")) + '</h2>')
        pills = []
        if t.get("importance"): pills.append('<span class="pill important">' + e(t.get("importance")) + '优先级</span>')
        if t.get("done"): pills.append('<span class="pill done">已完成</span>')
        if t.get("deadline"): pills.append('<span class="pill">' + ('已逾期 ' if t.get("deadlineOverdue") else '截止 ') + e(t.get("deadline")) + '</span>')
        if t.get("completedAt"): pills.append('<span class="pill">完成于 ' + e(t.get("completedAt")) + '</span>')
        for tg in (t.get("tags") or []):
            if str(tg) != tag: pills.append('<span class="pill">#' + e(tg) + '</span>')
        if pills: bits.append('<div>' + ''.join(pills) + '</div>')
        steps = t.get("progress") or []
        if isinstance(steps, list) and steps:
            done = sum(1 for s in steps if isinstance(s, dict) and s.get("done"))
            pct = round(done * 100 / len(steps)) if steps else 0
            bits.append('<details class="share-steps"><summary>进度 ' + str(done) + '/' + str(len(steps)) + ' · ' + str(pct) + '%</summary><ol>')
            for step in steps:
                if not isinstance(step, dict): continue
                cl = ' class="done"' if step.get("done") else ''
                bits.append('<li' + cl + '>' + ('✓ ' if step.get('done') else '○ ') + e(step.get('title', '')) + '</li>')
            bits.append('</ol></details>')
        bits.append('</article>')
    bits.append('<a id="qt-import" class="import" href="#" data-action="并导入这 ' + str(len(tasks)) + ' 条待办。">导入整个标签到 QuickTodo</a>')
    bits.append('<div id="qt-import-note" class="note">点击后会打开当前平台的 QuickTodo 客户端（支持 macOS、Windows 与鸿蒙），并导入这 ' + str(len(tasks)) + ' 条待办。</div>')
    bits.append(_share_download_help())
    bits.append('<script>(function(){var a=document.getElementById("qt-import");if(!a)return;var note=document.getElementById("qt-import-note");var ua=(navigator.userAgent||"")+" "+(navigator.platform||"");var plat=/HarmonyOS|OpenHarmony|ArkWeb|HMSCore/i.test(ua)?"harmony":(/Windows/i.test(ua)?"windows":(/Macintosh|Mac OS X|MacIntel/i.test(ua)?"mac":"other"));var names={mac:" macOS ",windows:" Windows ",harmony:"鸿蒙"};var suffix=a.getAttribute("data-action")||"并导入待办。";a.href="quicktodo://import?link="+encodeURIComponent(location.origin+location.pathname);if(note){note.textContent=names[plat]?("点击后会打开"+names[plat]+"版 QuickTodo，"+suffix):("点击后会打开当前平台的 QuickTodo 客户端（支持 macOS、Windows 与鸿蒙），"+suffix);}})();</script>')
    bits.append('<footer>此页面为只读快照，不能修改。分享链接到期后自动失效；不含同步用户名。</footer>')
    return _share_page("QuickTodo · #" + tag + " 的分享", ''.join(bits))


def _clean_share_task(task):
    if not isinstance(task, dict): return None
    title = task.get("title")
    if not isinstance(title, str) or not title.strip(): return None
    return {"title": title, "done": bool(task.get("done")),
            "importance": str(task.get("importance") or ""),
            "deadline": str(task["deadline"]) if isinstance(task.get("deadline"), str) else None,
            "deadlineOverdue": bool(task.get("deadlineOverdue")),
            "completedAt": str(task["completedAt"]) if isinstance(task.get("completedAt"), str) else None,
            "tags": [str(t) for t in (task.get("tags") or [])][:50],
            "progress": [{"title": str(p.get("title", "")), "done": bool(p.get("done"))}
                         for p in (task.get("progress") or []) if isinstance(p, dict)][:500]}


def render_missing_share_page():
    body = '<div class="missing"><h1>链接失效或不存在</h1><p>这个分享链接可能已过期，或已被删除。</p></div>'
    return _share_page("QuickTodo · 链接已失效", body)


state = None
shares = None
update_file = None
release_dir = None

class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        print("%s %s" % (self.log_date_time_string(), fmt % args), flush=True)
    def send_json(self, code, obj):
        data = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)
    def do_GET(self):
        url = urllib.parse.urlparse(self.path)
        if url.path in ("/", "/index.html", "/app", "/app/", "/app.html"):
            data = home_page_bytes() if url.path in ("/", "/index.html") else page_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-cache")
            self.end_headers()
            self.wfile.write(data)
            return
        if url.path.startswith("/assets/"):
            name = urllib.parse.unquote(url.path[len("/assets/"):])
            p = web_file("assets/" + name) if name and "/" not in name and ".." not in name else None
            if p is None: return self.send_json(404, {"error": "not found"})
            ctype = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".svg": "image/svg+xml"}.get(p.suffix.lower())
            if ctype is None: return self.send_json(404, {"error": "not found"})
            try: data = p.read_bytes()
            except OSError: return self.send_json(404, {"error": "not found"})
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "public, max-age=3600")
            self.end_headers()
            self.wfile.write(data)
            return
        if url.path == "/health":
            with state.lock:
                n = sum(len(v.get("tasks", [])) for v in state.users.values())
                users = len(state.users)
            return self.send_json(200, {"ok": True, "users": users, "tasks": n})
        if url.path == "/api/tasks":
            user = urllib.parse.parse_qs(url.query).get("user", [""])[0].strip()
            if not user: return self.send_json(400, {"error": "missing user"})
            tasks, rev = state.get(user)
            return self.send_json(200, {"tasks": tasks, "revision": rev})
        if url.path == "/api/settings":
            user = urllib.parse.parse_qs(url.query).get("user", [""])[0].strip()
            if not user: return self.send_json(400, {"error": "missing user"})
            rules, updated = state.get_tag_rules(user)
            return self.send_json(200, {"tagRules": rules, "updatedAt": updated})
        if url.path == "/api/inbox":
            user = urllib.parse.parse_qs(url.query).get("user", [""])[0].strip()
            if not user: return self.send_json(400, {"error": "missing user"})
            return self.send_json(200, {"inbox": state.get_inbox(user)})
        if url.path.startswith("/api/share/"):
            token = urllib.parse.unquote(url.path[len("/api/share/"):])
            record = shares.get(token) if shares is not None else None
            if record is None: return self.send_json(404, {"error": "share not found or expired"})
            if record.get("kind") == "tag":
                return self.send_json(200, {"ok": True, "kind": "tag", "tag": record.get("tag", ""),
                                            "tasks": record.get("tasks", []), "expiresAt": int(record.get("expiresAt", 0))})
            return self.send_json(200, {"ok": True, "kind": "task", "task": record.get("task", {}),
                                         "expiresAt": int(record.get("expiresAt", 0))})
        if url.path.startswith("/share/"):
            token = urllib.parse.unquote(url.path[len("/share/"):])
            record = shares.get(token) if shares is not None else None
            if record is None:
                data = render_missing_share_page().encode("utf-8")
                self.send_response(404)
            else:
                data = render_share_page(record).encode("utf-8")
                self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Robots-Tag", "noindex, nofollow")
            self.end_headers()
            self.wfile.write(data)
            return
        if url.path == "/api/update":
            info = update_manifest()
            if info is None: return self.send_json(404, {"error": "no update manifest"})
            return self.send_json(200, info)
        if url.path.startswith("/download/"):
            name = urllib.parse.unquote(url.path[len("/download/"):])
            if not name or "/" in name or name in (".", "..") or release_dir is None:
                return self.send_json(404, {"error": "not found"})
            p = release_dir / name
            try:
                if not p.is_file(): return self.send_json(404, {"error": "not found"})
                data = p.read_bytes()
            except OSError:
                return self.send_json(404, {"error": "not found"})
            self.send_response(200)
            ctype = "application/x-apple-diskimage" if p.suffix.lower() == ".dmg" else "application/zip"
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-cache")
            self.end_headers()
            self.wfile.write(data)
            return
        self.send_json(404, {"error": "not found"})
    def _read_json_body(self):
        n = int(self.headers.get("Content-Length", "0"))
        if n < 0 or n > 20_000_000: raise ValueError("请求过大")
        return json.loads(self.rfile.read(n).decode("utf-8"))

    def save_settings(self):
        try:
            body = self._read_json_body()
            if not isinstance(body, dict): return self.send_json(400, {"error": "bad request"})
            user = str(body.get("user", "")).strip()
            if not user: return self.send_json(400, {"error": "missing user"})
            incoming = body.get("tagRules")
            if not isinstance(incoming, list): return self.send_json(400, {"error": "tagRules must be an array"})
            updated = body.get("updatedAt", 0)
            if isinstance(updated, bool) or not isinstance(updated, (int, float)): updated = 0
            rules, at = state.set_tag_rules(user, clean_tag_rules(incoming), float(updated))
            return self.send_json(200, {"tagRules": rules, "updatedAt": at})
        except Exception as e:
            return self.send_json(400, {"error": "bad request: %s" % e})

    def create_share(self):
        try:
            body = self._read_json_body()
            if not isinstance(body, dict): return self.send_json(400, {"error": "bad request"})
            days = body.get("expiresInDays", 7)
            if isinstance(days, bool) or not isinstance(days, int): days = 7
            days = max(1, min(days, 365))
            if body.get("kind") == "tag":
                tag = str(body.get("tag") or "").strip().lstrip("#").strip()
                raw = body.get("tasks")
                if not tag or not isinstance(raw, list): return self.send_json(400, {"error": "tag and tasks are required"})
                tasks = []
                for t in raw[:500]:
                    c = _clean_share_task(t)
                    if c is not None: tasks.append(c)
                if not tasks: return self.send_json(400, {"error": "tasks must contain at least one valid task"})
                token, expires_at = shares.create({"tag": tag[:60], "tasks": tasks}, days, kind="tag")
                return self.send_json(200, {"ok": True, "kind": "tag", "token": token, "path": "/share/" + token,
                                             "expiresAt": expires_at, "expiresInDays": days, "count": len(tasks)})
            task = body.get("task")
            if not isinstance(task, dict): return self.send_json(400, {"error": "task must be an object"})
            clean = _clean_share_task(task)
            if clean is None: return self.send_json(400, {"error": "title is required"})
            token, expires_at = shares.create(clean, days, kind="task")
            self.send_json(200, {"ok": True, "kind": "task", "token": token, "path": "/share/" + token,
                                 "expiresAt": expires_at, "expiresInDays": days})
        except Exception as e:
            self.send_json(400, {"error": "bad request: %s" % e})

    def deliver_share(self):
        try:
            body = self._read_json_body()
            if not isinstance(body, dict): return self.send_json(400, {"error": "bad request"})
            to = str(body.get("to") or "").strip()[:120]
            sender = str(body.get("from") or "").strip()[:80]
            token = str(body.get("token") or "").strip()
            if not to: return self.send_json(400, {"error": "missing to"})
            if not token: return self.send_json(400, {"error": "missing token"})
            if sender and sender == to: return self.send_json(400, {"error": "cannot share with yourself"})
            record = shares.get(token) if shares is not None else None
            if record is None: return self.send_json(404, {"error": "share not found or expired"})
            kind = "tag" if record.get("kind") == "tag" else "task"
            if kind == "tag":
                title = ""; tag = str(record.get("tag", ""))[:60]; cnt = len(record.get("tasks", []))
            else:
                task = record.get("task") or {}; title = str(task.get("title", ""))[:200]; tag = ""; cnt = 1
            item = {"id": secrets.token_hex(8), "token": token, "from": sender, "kind": kind,
                    "title": title, "tag": tag, "count": cnt, "at": time.time(),
                    "expiresAt": int(record.get("expiresAt", 0))}
            saved, fresh = state.add_inbox(to, item)
            return self.send_json(200, {"ok": True, "id": saved.get("id"), "already": not fresh,
                                         "to": to, "expiresAt": int(saved.get("expiresAt", 0))})
        except Exception as e:
            return self.send_json(400, {"error": "bad request: %s" % e})

    def dismiss_inbox_item(self):
        try:
            body = self._read_json_body()
            if not isinstance(body, dict): return self.send_json(400, {"error": "bad request"})
            user = str(body.get("user") or "").strip()
            item_id = str(body.get("id") or "").strip()
            if not user or not item_id: return self.send_json(400, {"error": "missing user or id"})
            removed = state.dismiss_inbox(user, item_id)
            return self.send_json(200, {"ok": True, "removed": removed, "inbox": state.get_inbox(user)})
        except Exception as e:
            return self.send_json(400, {"error": "bad request: %s" % e})

    def do_POST(self):
        route = urllib.parse.urlparse(self.path).path
        if route == "/api/share/deliver": return self.deliver_share()
        if route == "/api/inbox/dismiss": return self.dismiss_inbox_item()
        if route == "/api/share": return self.create_share()
        if route == "/api/settings": return self.save_settings()
        if route != "/api/sync":
            return self.send_json(404, {"error": "not found"})
        try:
            body = self._read_json_body()
            user = str(body.get("user", "")).strip() if isinstance(body, dict) else ""
            incoming = body.get("tasks") if isinstance(body, dict) else None
            if not user: return self.send_json(400, {"error": "missing user"})
            if not isinstance(incoming, list): return self.send_json(400, {"error": "tasks must be an array"})
            tasks, rev = state.merge(user, incoming)
            self.send_json(200, {"tasks": tasks, "revision": rev})
        except Exception as e:
            self.send_json(400, {"error": "bad request: %s" % e})

def main():
    global state, shares, update_file, release_dir
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8787)
    ap.add_argument("--data", default=str(Path(__file__).with_name("data")), help="per-user JSON directory")
    args = ap.parse_args()
    state = State(args.data)
    shares = ShareStore(Path(args.data) / "shares")
    data_root = Path(args.data).resolve().parent
    update_file = data_root / "update.json"
    release_dir = data_root / "releases"
    print("QuickTodo sync server http://%s:%d (按用户名分区，无需令牌)" % (args.host, args.port), flush=True)
    print("data dir:", args.data, "(每个用户名一个 JSON 文件)", flush=True)
    ThreadingHTTPServer((args.host, args.port), Handler).serve_forever()

if __name__ == "__main__":
    main()
"""#

    static let guide = """
QuickTodo 同步服务部署指南

1. 准备一台能联网的机器（macOS / Linux 都可以），安装 Python 3。无需数据库或第三方依赖。
2. 点「保存脚本…」把 sync_server.py 保存起来。在脚本所在目录打开终端，运行：

       python3 sync_server.py --port 8787

   服务默认监听 0.0.0.0:8787；数据保存在脚本同目录的 data/ 目录，每个用户名一个 JSON 文件。
3. 让其他设备能访问这台机器：
   • 同一 Wi-Fi：服务端地址填 http://局域网IP:8787
   • 域名：给域名添加 A/AAAA 记录指向服务器 IP，放行 8787 端口后填 http://你的域名:8787
   • 公网建议用 HTTPS 反向代理：
       Caddy: todo.example.com { reverse_proxy 127.0.0.1:8787 }
       Nginx: location / { proxy_pass http://127.0.0.1:8787; }
     然后把 https://todo.example.com 填到「服务端地址」。
4. 在 QuickTodo「设置 → 同步」填服务端地址和一个自定义用户名。其他设备填相同的地址和用户名即可同步。
   支持 http:// 和 https://、IP 或域名；直接填主机地址即可，软件会自动访问 /api/sync。
5. 数据按用户名分区并分别保存在 data/ 目录下的独立 JSON 文件：同名用户共享同一份待办，不同用户名互不影响。用户名不是密码，不要在公网使用敏感口令。
6. 备份：复制服务端的 data/ 目录（里面每个用户名一个 JSON 文件；分享快照在 data/shares/）。客户端数据在 ~/Library/Application Support/QuickTodo/tasks.json。
7. 可选：在服务器防火墙/安全组放行端口；如路由器在 NAT 后，还需端口映射或反向代理。

打开 https://你的域名/app 可进入在线网页版：输入用户名后可新增、编辑、完成、更新进度、添加标签、归档/恢复和筛选排序，修改会同步回桌面版。根 https://你的域名/ 是产品首页。

Mac 客户端每条待办行有分享按钮，点击会生成 7 天有效的只读链接（https://你的域名/share/<token>），只包含任务快照、不含同步用户名，打开后无法修改。分享页点「导入到 QuickTodo」会通过 quicktodo:// 链接唤起 macOS 客户端，读取 /api/share/<token> 并新建一条本地待办。

标签视图的每个标签分组标题右侧还有「分享」按钮，可把该标签下全部未完成待办打包成同一种 7 天只读链接；分享页的「导入整个标签到 QuickTodo」会一次导入全部待办。POST /api/share 传 {"kind":"tag","tag":"工作","tasks":[...]}。

分享弹窗生成链接后还可以点「发送给好友…」，输入对方的 QuickTodo 用户名（已保存好友可从下拉选择），保存好友后下次直接选。对方下次同步后会在顶栏「收件箱」看到，可直接导入或忽略；好友名单存本机偏好（最多 30 个）。

端点和协议：
  GET  /health          健康检查
  GET  /api/tasks?user=用户名   读取该用户任务
  POST /api/sync        {"user":"用户名","tasks":[...]} → {"tasks":[...],"revision":N}
  POST /api/share       {"task":{...},"expiresInDays":7} → {"token","path":"/share/<token>","expiresAt":...}
                        或 {"kind":"tag","tag":"工作","tasks":[...],"expiresInDays":7}（标签分享，GET 返回 kind/tag/tasks）
  GET  /share/<token>   只读分享页（过期或 token 无效返回 404）
  GET  /api/share/<token> 分享快照 JSON，供 macOS 客户端导入
  POST /api/share/deliver {"from":"alice","to":"bob","token":"..."} → 把分享投递到对方收件箱
  GET  /api/inbox?user=NAME → {"inbox":[{id,token,from,kind,title,tag,count,at,expiresAt}]}
  POST /api/inbox/dismiss {"user":"bob","id":"..."} → 移除一条收件箱记录
  GET  /api/update       更新清单 JSON（脚本同目录 update.json）
  GET  /download/<name>  下载 releases/<name> 更新 zip
  每个任务带 updatedAt；同一任务以修改时间较新的版本为准，服务端合并所有设备任务。
  无需令牌。不同用户名的数据互相隔离；分享链接为随机 token，可匿名只读访问。

更新发布：把新的 QuickTodo.app 压缩成 QuickTodo-版本.zip 放进脚本同目录 releases/，在 update.json 写：
  {"version":"1.2.0","url":"/download/QuickTodo-1.2.0.zip","sha256":"shasum -a 256 的结果","notes":"更新说明"}
App 启动后和每 6 小时检查 /api/update；发现新版本会弹「发现新版本」通知，点「一键更新」下载、校验并自动重启。
"""

    static func show() {
        let c = ServerGuide(); active = c; c.present()
    }

    private func present() {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 620),
                        styleMask: [.titled, .closable], backing: .buffered, defer: false)
        p.title = "部署 QuickTodo 同步服务"
        p.isReleasedWhenClosed = false
        p.level = .floating
        let scroll = NSScrollView(frame: NSRect(x: 16, y: 56, width: 568, height: 548))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 552, height: 548))
        tv.isEditable = false; tv.isSelectable = true
        tv.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.string = Self.guide + "\n\n----------- sync_server.py -----------\n\n" + Self.script
        tv.textContainerInset = NSSize(width: 10, height: 10)
        scroll.documentView = tv
        p.contentView?.addSubview(scroll)
        let labels = [("复制脚本", #selector(copyScript)), ("复制命令", #selector(copyCommand)), ("保存脚本…", #selector(saveScript))]
        for (i, item) in labels.enumerated() {
            let b = NSButton(title: item.0, target: self, action: item.1)
            b.bezelStyle = .rounded
            b.frame = NSRect(x: 16 + i * 110, y: 16, width: 102, height: 30)
            p.contentView?.addSubview(b)
        }
        window = p
        p.center()
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }

    @objc private func copyScript() { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(Self.script, forType: .string) }
    @objc private func copyCommand() { NSPasteboard.general.clearContents(); NSPasteboard.general.setString("python3 sync_server.py --port 8787", forType: .string) }
    @objc private func saveScript() {
        let sp = NSSavePanel()
        sp.nameFieldStringValue = "sync_server.py"
        if sp.runModal() == .OK, let url = sp.url { try? Self.script.write(to: url, atomically: true, encoding: .utf8) }
    }
}

/// 嵌在主窗口里的部署指南（不再另开窗口）。
final class ServerGuideView: NSView {
    private let onClose: () -> Void
    override var isFlipped: Bool { true }

    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
        super.init(frame: NSRect(x: 0, y: 0, width: 420, height: 540))
        wantsLayer = true
        layer?.cornerRadius = 19
        layer?.masksToBounds = true
        let title = NSTextField(labelWithString: "部署 QuickTodo 同步服务")
        title.font = .systemFont(ofSize: 18, weight: .bold)
        title.frame = NSRect(x: 16, y: 14, width: 388, height: 24)
        addSubview(title)
        let scroll = NSScrollView(frame: NSRect(x: 16, y: 44, width: 388, height: 414))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 372, height: 414))
        tv.isEditable = false; tv.isSelectable = true
        tv.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        tv.string = ServerGuide.guide + "\n\n----------- sync_server.py -----------\n\n" + ServerGuide.script
        tv.textContainerInset = NSSize(width: 8, height: 8)
        scroll.documentView = tv
        addSubview(scroll)
        let items: [(String, Selector)] = [
            ("返回", #selector(closeTapped)),
            ("复制脚本", #selector(copyScript)),
            ("复制命令", #selector(copyCommand)),
            ("保存脚本…", #selector(saveScript))
        ]
        let widths: [CGFloat] = [62, 68, 68, 78]
        var x: CGFloat = 16
        for (i, item) in items.enumerated() {
            let b = NSButton(title: item.0, target: self, action: item.1)
            b.bezelStyle = .rounded
            b.controlSize = .small
            b.frame = NSRect(x: x, y: 472, width: widths[i], height: 30)
            addSubview(b)
            x += widths[i] + 6
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func closeTapped() { onClose() }
    @objc private func copyScript() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ServerGuide.script, forType: .string)
    }
    @objc private func copyCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("python3 sync_server.py --port 8787", forType: .string)
    }
    @objc private func saveScript() {
        let sp = NSSavePanel()
        sp.nameFieldStringValue = "sync_server.py"
        if sp.runModal() == .OK, let url = sp.url { try? ServerGuide.script.write(to: url, atomically: true, encoding: .utf8) }
    }
}