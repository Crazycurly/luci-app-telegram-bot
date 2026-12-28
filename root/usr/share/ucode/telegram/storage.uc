'use strict';

const fs = require('fs');
const uci = require('uci');
const engine = require('telegram.engine');

const root = '/etc/telegram-bot';
const run = '/var/run/telegram-bot';
const locales = '/usr/share/telegram-bot/locales/';
const defaults = {
	enabled:'0', chat_id:'', name:'', notification_locale:'en', lan:'lan',
	check_interval:'30', ipv4_source:'interface', ipv4_interface:'wan',
	ipv6_source:'interface', ipv6_interface:'wan6', ip_interval:'300',
	threshold:'5', window_seconds:'300', daily_time:'08:00',
	boot:'1', ip:'1', login:'1', failures:'1', discovery:'1', tracking:'1', daily:'1'
};

function privateDir(path) {
	if (!fs.lstat(path)) fs.mkdir(path, 0700);
	let st = fs.lstat(path);
	if (!st || st.type != 'directory' || st.uid != 0 || !fs.chmod(path, 0700))
		die('Private storage unavailable');
}

function init() {
	privateDir(run);
	privateDir(root);
}

function read(path, fallback) {
	let raw = fs.readfile(path);
	if (!raw) return fallback;
	try { return json(raw); } catch (e) { return fallback; }
}

function atomic(path, content) {
	let tmp = path + '.new';
	fs.unlink(tmp);
	let fp = fs.open(tmp, 'w', 0600);
	if (!fp) die('Cannot open state file');
	let written = fp.write(content);
	let closed = fp.close();
	if (written != length(content) || !closed || !fs.chmod(tmp, 0600) || !fs.rename(tmp, path)) {
		fs.unlink(tmp);
		die('Cannot commit state file');
	}
}

function save(path, obj) {
	atomic(path, sprintf('%J', obj));
}

function locked(name, fn) {
	let fh = fs.open(run + '/' + name + '.lock', 'a', 0600);
	if (!fh || !fh.lock('x')) die('Cannot lock state');
	try {
		let result = fn();
		fh.close();
		return result;
	} catch (err) {
		fh.close();
		die('State operation failed');
	}
}

function logEvent(kind, result, detail, label) {
	locked('log', function() {
		let list = read(run + '/events', []);
		unshift(list, { time:time(), kind, result, label:label || '', detail:detail || '' });
		save(run + '/events', slice(list, 0, 100));
	});
}

function settings() {
	let cursor = uci.cursor(), options = cursor.get_all('telegram_bot','main') || {}, cfg = {};
	for (let k,v in defaults)
		cfg[k] = type(options[k]) == 'string' ? options[k] : v;
	cfg.devices = {};
	cursor.foreach('telegram_bot','device', function(device) {
		let id = engine.mac(device.mac);
		if (id) cfg.devices[id] = { alias:device.alias || '', track:(device.track ?? '1') == '1' };
	});
	return cfg;
}

function token() {
	return trim(fs.readfile(root + '/token') || '');
}

function languages() {
	let result = [];
	for (let lang in read(locales + 'index.json', []))
		if (match(lang.code, /^[a-zA-Z0-9-]+$/) && fs.access(locales + lang.code + '.json'))
			push(result, { code:lang.code, name:lang.name });
	return result;
}

function validToken(str) {
	return type(str) == 'string' && !match(str, /[[:cntrl:]]/) &&
	       !!match(str, /^[0-9]{5,16}:[A-Za-z0-9_-]{20,128}$/);
}

function validate(input, available, hasToken) {
	if (type(input) != 'object') return 'settings';
	for (let k in keys(defaults)) {
		let v = input[k];
		if (type(v) != 'string' || length(v)>128 || match(v, /[[:cntrl:]]/)) return k;
		switch (k) {
		case 'notification_locale':
			if (index(available, v) < 0) return k;
			break;
		case 'name':
			if (length(v)>80) return k;
			break;
		case 'chat_id':
			if ((length(v) || input.enabled=='1') && !match(v,/^-?[1-9][0-9]{0,18}$/)) return k;
			break;
		case 'lan': case 'ipv4_interface': case 'ipv6_interface':
			if (!match(v,/^[a-zA-Z0-9_]{1,32}$/)) return k;
			break;
		case 'ipv4_source': case 'ipv6_source':
			if (index(['off','interface','ipify','ifconfig'], v)<0) return k;
			break;
		case 'daily_time':
			if (!match(v,/^([01][0-9]|2[0-3]):[0-5][0-9]$/)) return k;
			break;
		case 'threshold': case 'window_seconds': case 'check_interval': case 'ip_interval':
			let limits = {threshold:[1,100], window_seconds:[10,86400], check_interval:[5,3600], ip_interval:[60,86400]};
			if (!match(v,/^[0-9]{1,5}$/) || int(v,10)<limits[k][0] || int(v,10)>limits[k][1]) return k;
			break;
		default:
			if (v != '0' && v != '1') return k;
		}
	}
	if (input.enabled=='1' && !hasToken) return 'token';
	return null;
}

function update(input, secret, clear) {
	return locked('settings', function() {
		if (secret && (!validToken(secret) || clear)) return { error:'token' };
		let old = token();
		let field = validate(input, map(languages(), l=>l.code), clear ? false : validToken(secret || old));
		if (field) return { error:field };
		let cursor = uci.cursor();
		for (let key in keys(defaults))
			if (!cursor.set('telegram_bot','main',key,input[key])) return { error:'write' };
		if (secret || clear) atomic(root + '/token', secret || '');
		if (!cursor.commit('telegram_bot')) {
			if (secret || clear) atomic(root + '/token', old);
			return { error:'write' };
		}
		return { ok:true };
	});
}

function setDevice(value, alias, track) {
	let id = engine.mac(value);
	if (!id || type(alias) != 'string' || length(alias)>80 || match(alias, /[[:cntrl:]]/))
		return { error:'device' };
	return locked('settings', function() {
		let cur = uci.cursor(), name='host_' + replace(id, /:/g, '');
		// Persist an opt-out even when the device has no alias. An alias-only
		// update retains the existing choice or inherits the new default.
		if (track == null) track = (cur.get('telegram_bot',name,'track') ?? '1') == '1';
		if (!cur.set('telegram_bot',name,'device') ||
		    !cur.set('telegram_bot',name,'mac',id) ||
		    !cur.set('telegram_bot',name,'alias',alias) ||
		    !cur.set('telegram_bot',name,'track',track?'1':'0'))
			return { error:'write' };
		return cur.commit('telegram_bot') ? { ok:true } : { error:'write' };
	});
}

return { root, run, locales, defaults, init, read, save, locked, logEvent, settings, token, languages,
	validToken, validate, update, setDevice };
