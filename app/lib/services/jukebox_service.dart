import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/track.dart';
import 'player_service.dart';
import 'youtube_service.dart';

class JukeboxService extends ChangeNotifier {
  JukeboxService({required this.youtube, required this.player});

  final YouTubeService youtube;
  final PlayerService player;

  HttpServer? _server;
  String? _hostIp;
  int _port = 0;
  final List<Map<String, Object?>> _requests = [];
  int _totalAdded = 0;

  bool get running => _server != null;
  String? get url => running && _hostIp != null ? 'http://$_hostIp:$_port' : null;
  List<Map<String, Object?>> get requests => List.unmodifiable(_requests.reversed);
  int get totalAdded => _totalAdded;

  Future<String> start() async {
    if (_server != null) return url!;
    _hostIp = await _localIp();
    _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _port = _server!.port;
    _server!.listen(_handle, onError: (_) {});
    notifyListeners();
    return url!;
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    _port = 0;
    _requests.clear();
    await server?.close(force: true);
    notifyListeners();
  }

  @override
  void dispose() {
    final server = _server;
    _server = null;
    _port = 0;
    server?.close(force: true);
    super.dispose();
  }

  Future<String> _localIp() async {
    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.')) continue;
          if (ip.startsWith('10.') || ip.startsWith('192.168.') || ip.startsWith('172.')) {
            return ip;
          }
        }
      }
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.address.startsWith('127.')) return addr.address;
        }
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (req.method == 'GET' && path == '/') {
        return _html(req);
      }
      if (req.method == 'GET' && path == '/search') {
        final q = (req.uri.queryParameters['q'] ?? '').trim();
        if (q.isEmpty) return _json(req, {'results': []});
        final results = await youtube.search(q, limit: 12);
        return _json(req, {
          'results': [
            for (final t in results)
              {
                'id': t.id,
                'title': t.title,
                'artist': t.artist,
                'duration': t.duration,
                'thumbnail': t.thumbnail,
              }
          ]
        });
      }
      if (req.method == 'GET' && path == '/now') {
        final t = player.current;
        return _json(req, {
          'title': t?.title ?? '',
          'artist': t?.artist ?? '',
          'thumbnail': t?.thumbnail ?? '',
          'playing': player.isPlaying,
        });
      }
      if (req.method == 'GET' && path == '/queue') {
        return _json(req, {
          'recent': _requests.take(20).toList(),
          'totalAdded': _totalAdded,
        });
      }
      if (req.method == 'POST' && path == '/add') {
        final body = await utf8.decoder.bind(req).join();
        final data = jsonDecode(body) as Map<String, dynamic>;
        final track = Track(
          id: '${data['id'] ?? ''}',
          title: '${data['title'] ?? 'Canción'}',
          artist: '${data['artist'] ?? 'YouTube'}',
          thumbnail: '${data['thumbnail'] ?? ''}',
          duration: (data['duration'] as num?)?.toInt() ?? 0,
        );
        if (track.id.isEmpty) return _json(req, {'ok': false, 'error': 'Sin id'}, status: 400);
        final name = '${data['by'] ?? 'Invitado'}'.trim();
        await player.addToQueue(track);
        _totalAdded++;
        _requests.add({
          'title': track.title,
          'artist': track.artist,
          'by': name.isEmpty ? 'Invitado' : name,
          'at': DateTime.now().millisecondsSinceEpoch,
        });
        if (_requests.length > 100) _requests.removeRange(0, _requests.length - 100);
        notifyListeners();
        return _json(req, {'ok': true});
      }
      req.response.statusCode = 404;
      await req.response.close();
    } catch (e) {
      try {
        _json(req, {'ok': false, 'error': '$e'}, status: 500);
      } catch (_) {
        try { await req.response.close(); } catch (_) {}
      }
    }
  }

  void _json(HttpRequest req, Object data, {int status = 200}) {
    req.response.statusCode = status;
    req.response.headers.contentType = ContentType.json;
    req.response.headers.set('Access-Control-Allow-Origin', '*');
    req.response.write(jsonEncode(data));
    req.response.close();
  }

  void _html(HttpRequest req) {
    req.response.statusCode = 200;
    req.response.headers.contentType = ContentType.html;
    req.response.write(_page);
    req.response.close();
  }

  static const _page = r'''<!doctype html>
<html lang="es"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>XSOUND Jukebox</title>
<style>
:root{--bg:#0b0b10;--card:#17171c;--soft:#23232b;--text:#f2f2f2;--dim:#a7a7b3;--accent:#7c6cff;--ok:#4ade80}
*{box-sizing:border-box}body{margin:0;font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:linear-gradient(180deg,#1a1630 0%,#0b0b10 35%);color:var(--text);min-height:100vh}
.wrap{max-width:760px;margin:0 auto;padding:20px 14px 40px}
.brand{display:flex;align-items:center;gap:10px;margin-bottom:6px}.logo{width:38px;height:38px;border-radius:12px;background:linear-gradient(135deg,#a78bfa,#6d5efc);display:grid;place-items:center;font-weight:900}
h1{margin:0;font-size:28px;letter-spacing:-.5px} p{color:var(--dim)}
.card{background:rgba(23,23,28,.88);border:1px solid rgba(255,255,255,.08);border-radius:20px;padding:16px;margin-top:14px;backdrop-filter:blur(10px)}
.row{display:flex;gap:10px}.row input{flex:1}
input{width:100%;padding:14px 14px;border-radius:14px;border:1px solid rgba(255,255,255,.1);background:#111116;color:var(--text);font-size:15px}
button{padding:12px 16px;border-radius:14px;border:0;background:var(--accent);color:white;font-weight:800;font-size:14px;cursor:pointer}
button.secondary{background:#2a2a33;color:var(--text)}
.item{display:flex;gap:12px;align-items:center;padding:10px 0;border-bottom:1px solid rgba(255,255,255,.06)}.item:last-child{border-bottom:0}
.thumb{width:58px;height:58px;border-radius:10px;object-fit:cover;background:#333;flex:0 0 auto}
.meta{flex:1;min-width:0}.title{font-weight:700;font-size:14px;line-height:1.3}.artist{font-size:12px;color:var(--dim);margin-top:3px}
.add{padding:10px 12px;font-size:12px}
.small{font-size:12px;color:var(--dim)}
.pill{display:inline-block;padding:6px 10px;border-radius:999px;background:rgba(124,108,255,.16);color:#cfc8ff;font-size:12px;font-weight:700}
#status{min-height:20px;margin-top:10px}.ok{color:var(--ok)}.err{color:#fb7185}
.now{display:flex;gap:12px;align-items:center}.now img{width:64px;height:64px;border-radius:12px;object-fit:cover;background:#333}
</style></head><body><div class="wrap">
  <div class="brand"><div class="logo">X</div><div><h1>XSOUND Jukebox</h1><div class="small">Agrega canciones a la cola del anfitrión</div></div></div>
  <div class="card"><div class="pill">Sesión en vivo</div>
    <div id="now" class="now" style="margin-top:12px"><div class="small">Cargando lo que suena...</div></div>
  </div>
  <div class="card">
    <div style="font-weight:800;margin-bottom:10px">Tu nombre (opcional)</div>
    <input id="name" placeholder="Ej: Ana" maxlength="30">
    <div style="font-weight:800;margin:14px 0 10px">Busca una canción</div>
    <div class="row"><input id="q" placeholder="Artista o canción..." onkeydown="if(event.key==='Enter')search()"><button onclick="search()">Buscar</button></div>
    <div id="status" class="small"></div>
    <div id="results"></div>
  </div>
  <div class="card"><div style="font-weight:800;margin-bottom:8px">Agregadas a la cola</div><div id="recent" class="small">Aún no hay canciones agregadas.</div></div>
</div>
<script>
const $=id=>document.getElementById(id);
function esc(s){return (s||'').replace(/[&<>"']/g,m=>({ '&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;' }[m]))}
async function search(){
  const q=$('q').value.trim(); if(!q) return;
  $('status').innerHTML='Buscando...'; $('results').innerHTML='';
  try{const r=await fetch('/search?q='+encodeURIComponent(q)); const d=await r.json();
    const items=d.results||[]; if(!items.length){$('status').innerHTML='Sin resultados.'; return;}
    $('status').innerHTML=items.length+' resultados';
    $('results').innerHTML=items.map(t=>`<div class="item">
      <img class="thumb" src="${esc(t.thumbnail)}" onerror="this.style.visibility='hidden'">
      <div class="meta"><div class="title">${esc(t.title)}</div><div class="artist">${esc(t.artist||'')}</div></div>
      <button class="add" onclick='add(${JSON.stringify(t).replace(/'/g,"&#39;")}, this)'>Agregar</button>
    </div>`).join('');
  }catch(e){$('status').innerHTML='<span class="err">No se pudo buscar.</span>'}
}
async function add(t, btn){
  btn.disabled=true; btn.textContent='...';
  try{const r=await fetch('/add',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({...t,by:$('name').value||'Invitado'})});
    const d=await r.json();
    if(d.ok){btn.textContent='Agregada'; btn.style.background='#1f7a45'; $('status').innerHTML='<span class="ok">✓ '+esc(t.title)+' agregada a la cola</span>'; loadRecent();}
    else{throw 0}
  }catch(e){btn.disabled=false; btn.textContent='Agregar'; $('status').innerHTML='<span class="err">No se pudo agregar.</span>'}
}
async function loadNow(){
  try{const d=await (await fetch('/now')).json();
    $('now').innerHTML = d.title ? `<img src="${esc(d.thumbnail)}" onerror="this.style.visibility='hidden'"><div class="meta"><div class="small">${d.playing?'Sonando ahora':'En pausa'}</div><div class="title">${esc(d.title)}</div><div class="artist">${esc(d.artist||'')}</div></div>`
    : '<div class="small">El anfitrión aún no reproduce nada.</div>';
  }catch(e){}
}
async function loadRecent(){
  try{const d=await (await fetch('/queue')).json(); const items=d.recent||[];
    $('recent').innerHTML = items.length ? items.map(x=>`<div class="item" style="padding:8px 0"><div class="meta"><div class="title">${esc(x.title)}</div><div class="artist">${esc(x.artist||'')} · agregado por ${esc(x.by||'Invitado')}</div></div></div>`).join('')
    : 'Aún no hay canciones agregadas.';
  }catch(e){}
}
loadNow(); loadRecent(); setInterval(loadNow,4000); setInterval(loadRecent,5000);
</script></body></html>''';
}
